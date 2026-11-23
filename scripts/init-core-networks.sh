#!/usr/bin/env bash
# ============================================================================
# STRATUM-CORE — Idempotent Core Network Bootstrapper
# Repository: stratum-core
# Architect & Copyright: Sandra Gabriela Puerto Torres (SGPT) / Isora Cloud Group
# License: Apache License, Version 2.0 (Apache-2.0)
# Isolation by design, not by discipline.
# ============================================================================
# Provisions shared external NAT-isolated Docker bridge networks before stacks run:
#   - stratum_tunnel   (NAT, enable_icc=false, ONLY org cloudflared agents attach)
#   - stratum_outbound (optional, NAT, enable_icc=false, authorized web apps only)
# ============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DMZ_ENV="${REPO_ROOT}/dmz/.env"
DMZ_ENV_EXAMPLE="${REPO_ROOT}/dmz/.env.example"

# Preserve caller-provided overrides across optional sourcing of dmz/.env
_caller_tunnel_net="${STRATUM_TUNNEL_NETWORK:-}"
_caller_tunnel_sub="${STRATUM_TUNNEL_SUBNET:-}"
_caller_outbound_net="${STRATUM_OUTBOUND_NETWORK:-}"
_caller_outbound_sub="${STRATUM_OUTBOUND_SUBNET:-}"

if [ -f "$DMZ_ENV" ]; then
    set -a
    # shellcheck disable=SC1090
    source "$DMZ_ENV"
    set +a
elif [ -f "$DMZ_ENV_EXAMPLE" ]; then
    set -a
    # shellcheck disable=SC1090
    source "$DMZ_ENV_EXAMPLE"
    set +a
fi

STRATUM_TUNNEL_NETWORK="${_caller_tunnel_net:-${STRATUM_TUNNEL_NETWORK:-stratum_tunnel}}"
STRATUM_TUNNEL_SUBNET="${_caller_tunnel_sub:-${STRATUM_TUNNEL_SUBNET:-10.201.0.64/26}}"
STRATUM_OUTBOUND_NETWORK="${_caller_outbound_net:-${STRATUM_OUTBOUND_NETWORK:-stratum_outbound}}"
STRATUM_OUTBOUND_SUBNET="${_caller_outbound_sub:-${STRATUM_OUTBOUND_SUBNET:-10.201.0.128/26}}"

WITH_OUTBOUND=false
for arg in "$@"; do
    case "$arg" in
        --with-outbound)
            WITH_OUTBOUND=true
            ;;
        -h|--help)
            echo "Usage: $0 [--with-outbound]"
            exit 0
            ;;
        *)
            echo "[-] Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

warn_if_route_overlaps() {
    local subnet="$1"
    local prefix="${subnet%%/*}"
    local octets
    octets="$(echo "$prefix" | awk -F. '{print $1"."$2}')"
    if command -v ip >/dev/null 2>&1; then
        if ip route show 2>/dev/null | grep -qE "(^|[[:space:]])${octets}\."; then
            echo "[WARN] Existing kernel route detected under '${octets}.x'; verify no overlap with '${subnet}' before deployment." >&2
        fi
    fi
}

ensure_nat_isolated_network() {
    local net_name="$1"
    local subnet="$2"
    local bridge_if="$3"
    local role_label="$4"

    if docker network inspect "$net_name" >/dev/null 2>&1; then
        local current_internal current_icc current_subnet
        current_internal="$(docker network inspect "$net_name" --format '{{.Internal}}')"
        current_icc="$(docker network inspect "$net_name" --format '{{index .Options "com.docker.network.bridge.enable_icc"}}')"
        current_subnet="$(docker network inspect "$net_name" --format '{{range .IPAM.Config}}{{.Subnet}}{{end}}')"

        if [ "$current_internal" = "true" ]; then
            echo "[FAIL] Network '${net_name}' exists with Internal=true (expected NAT bridge)." >&2
            exit 1
        fi
        if [ "$current_icc" != "false" ]; then
            echo "[FAIL] Network '${net_name}' exists without enable_icc=false (got '${current_icc}')." >&2
            exit 1
        fi
        if [ -n "$subnet" ] && [ "$current_subnet" != "$subnet" ]; then
            echo "[WARN] Network '${net_name}' subnet is '${current_subnet}' (expected '${subnet}')." >&2
        fi
        echo "[OK] Network '${net_name}' already exists (subnet=${current_subnet}, enable_icc=${current_icc})."
        return 0
    fi

    warn_if_route_overlaps "$subnet"

    docker network create \
        --driver bridge \
        --subnet "$subnet" \
        --opt "com.docker.network.bridge.enable_icc=false" \
        --opt "com.docker.network.bridge.enable_ip_masquerade=true" \
        --opt "com.docker.network.bridge.name=${bridge_if}" \
        --label "com.stratum-core.managed-by=init-core-networks" \
        --label "stratum.org=core" \
        --label "stratum.role=${role_label}" \
        "$net_name" >/dev/null

    echo "[+] Created network '${net_name}' (subnet=${subnet}, enable_icc=false, bridge=${bridge_if})."
}

echo "[*] Bootstrapping Stratum core external kernel-filtered networks..."
ensure_nat_isolated_network "$STRATUM_TUNNEL_NETWORK" "$STRATUM_TUNNEL_SUBNET" "br-st-tunnel" "tunnel"

if [ "$WITH_OUTBOUND" = "true" ]; then
    ensure_nat_isolated_network "$STRATUM_OUTBOUND_NETWORK" "$STRATUM_OUTBOUND_SUBNET" "br-st-outbound" "outbound"
else
    echo "[INFO] Optional outbound network '${STRATUM_OUTBOUND_NETWORK}' skipped (pass --with-outbound to create)."
fi
