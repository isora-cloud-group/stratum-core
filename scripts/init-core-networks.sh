#!/usr/bin/env bash
# ============================================================================
# STRATUM-CORE — Idempotent Core Network Bootstrapper
# Repository: stratum-core
# Architect & Copyright: Sandra Gabriela Puerto Torres (SGPT) / Isora Cloud Group
# License: Apache License, Version 2.0 (Apache-2.0)
# Isolation by design, not by discipline.
# ============================================================================
# Provisions Docker bridge networks that must exist BEFORE Compose stacks run
# without attaching unnecessary dummy anchor containers to NAT egress networks:
#   - stratum_egress   (NAT, enable_icc=false, ONLY cloudflared attaches)
#   - stratum_outbound (optional, NAT, enable_icc=false, authorized web apps only)
# ============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DMZ_ENV="${REPO_ROOT}/dmz/.env"
DMZ_ENV_EXAMPLE="${REPO_ROOT}/dmz/.env.example"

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

STRATUM_EGRESS_NETWORK="${STRATUM_EGRESS_NETWORK:-stratum_egress}"
STRATUM_EGRESS_SUBNET="${STRATUM_EGRESS_SUBNET:-172.30.10.0/24}"
STRATUM_OUTBOUND_NETWORK="${STRATUM_OUTBOUND_NETWORK:-stratum_outbound}"
STRATUM_OUTBOUND_SUBNET="${STRATUM_OUTBOUND_SUBNET:-172.30.20.0/24}"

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

    docker network create \
        --driver bridge \
        --subnet "$subnet" \
        --opt "com.docker.network.bridge.enable_icc=false" \
        --opt "com.docker.network.bridge.enable_ip_masquerade=true" \
        --opt "com.docker.network.bridge.name=${bridge_if}" \
        --label "com.stratum-core.managed-by=init-core-networks" \
        --label "com.stratum-core.role=${role_label}" \
        "$net_name" >/dev/null

    echo "[+] Created network '${net_name}' (subnet=${subnet}, enable_icc=false, bridge=${bridge_if})."
}

echo "[*] Bootstrapping Stratum core external kernel-filtered networks..."
ensure_nat_isolated_network "$STRATUM_EGRESS_NETWORK" "$STRATUM_EGRESS_SUBNET" "br-st-egress" "cloudflare-egress"

if [ "$WITH_OUTBOUND" = "true" ]; then
    ensure_nat_isolated_network "$STRATUM_OUTBOUND_NETWORK" "$STRATUM_OUTBOUND_SUBNET" "br-st-outbound" "optional-web-outbound"
else
    echo "[INFO] Optional outbound network '${STRATUM_OUTBOUND_NETWORK}' skipped (pass --with-outbound to create)."
fi
