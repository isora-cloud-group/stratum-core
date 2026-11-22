#!/usr/bin/env bash
# ============================================================================
# STRATUM-CORE — Reproducible Topological & Kernel Firewall Isolation Verifier
# Repository: stratum-core
# Architect & Copyright: Sandra Gabriela Puerto Torres (SGPT) / Isora Cloud Group
# License: Apache License, Version 2.0 (Apache-2.0)
# ============================================================================
# Runs live PASS/FAIL checks against active Stratum Docker networks,
# containers, port bindings, gatekeeper header whitelists, and DOCKER-USER rules.
# Usage:
#   ./scripts/verify-isolation.sh [--mode unique-org|multi-org|auto] [--app-container <name>]
# ============================================================================

set -euo pipefail

MODE="auto"
APP_CONTAINER=""
FAIL_COUNT=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --mode)
            MODE="${2:-auto}"
            shift 2
            ;;
        --app-container)
            APP_CONTAINER="${2:-}"
            shift 2
            ;;
        -h|--help)
            echo "Usage: $0 [--mode unique-org|multi-org|auto] [--app-container <name>]"
            exit 0
            ;;
        *)
            echo "[-] Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

pass() { echo "[PASS] $1"; }
fail() { echo "[FAIL] $1"; FAIL_COUNT=$((FAIL_COUNT + 1)); }
info() { echo "[INFO] $1"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 1. Verify internal:true flags on core internal networks
for net in stratum_dmz stratum_database_internal stratum_gateway_internal stratum_applications; do
    if docker network inspect "$net" >/dev/null 2>&1; then
        is_int="$(docker network inspect "$net" --format '{{.Internal}}')"
        if [ "$is_int" = "true" ]; then
            pass "Network '${net}' is internal: true"
        else
            fail "Network '${net}' has Internal=${is_int} (expected true)"
        fi
    else
        info "Network '${net}' not present in current mode"
    fi
done

# 2. Verify egress & outbound enable_icc=false and membership
if docker network inspect stratum_egress >/dev/null 2>&1; then
    icc="$(docker network inspect stratum_egress --format '{{index .Options "com.docker.network.bridge.enable_icc"}}')"
    members="$(docker network inspect stratum_egress --format '{{range .Containers}}{{.Name}} {{end}}' | xargs || true)"
    count="$(echo "$members" | wc -w | tr -d ' ')"
    if [ "$icc" = "false" ]; then
        pass "stratum_egress has enable_icc=false"
    else
        fail "stratum_egress enable_icc=${icc} (expected false)"
    fi
    non_cf=0
    for m in $members; do
        case "$m" in
            *cloudflared*|*stratum-tunnel-*) ;;
            *) non_cf=1 ;;
        esac
    done
    if [ "$non_cf" -eq 0 ]; then
        pass "stratum_egress contains only cloudflared member(s): [${members:-none}]"
    else
        fail "stratum_egress contains non-cloudflared container(s): [${members}]"
    fi
    if [ "$MODE" = "unique-org" ]; then
        if [ "$count" -eq 1 ]; then
            pass "unique-org: stratum_egress has exact cardinality 1 (${members})"
        else
            fail "unique-org: stratum_egress has ${count} container(s), expected 1 (${members})"
        fi
    fi
else
    info "stratum_egress not active"
fi

if docker network inspect stratum_gateway_internal >/dev/null 2>&1; then
    gw_members="$(docker network inspect stratum_gateway_internal --format '{{range .Containers}}{{.Name}} {{end}}' | xargs || true)"
    gw_count="$(echo "$gw_members" | wc -w | tr -d ' ')"
    if [ "$gw_count" -le 2 ]; then
        pass "gateway_internal cardinality <= 2 (${gw_count}: ${gw_members})"
    else
        fail "gateway_internal has ${gw_count} members (${gw_members}), expected <= 2"
    fi
fi

if docker network inspect stratum_outbound >/dev/null 2>&1; then
    out_members="$(docker network inspect stratum_outbound --format '{{range .Containers}}{{.Name}} {{end}}' | xargs || true)"
    bad_out=0
    for m in $out_members; do
        case "$m" in
            *postgres*|*mongo*|*valkey*|*redis*|*cloudflared*|*tunnel*) bad_out=1 ;;
        esac
    done
    if [ "$bad_out" -eq 0 ]; then
        pass "stratum_outbound contains zero DB/cache engines and zero cloudflared"
    else
        fail "stratum_outbound contains forbidden engine or tunnel: ${out_members}"
    fi
fi

# 3. Verify Zero Public Ports (no 0.0.0.0 / ::) and NPM bind IP range
running_ids="$(docker ps -q)"
pub_bad=0
if [ -n "$running_ids" ]; then
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        cname="${line%%|*}"
        ports_str="${line#*|}"
        [ -z "$ports_str" ] && continue
        if echo "$ports_str" | grep -qE '(^|, )0\.0\.0\.0:|:::' ; then
            fail "Container '${cname}' exposes public interface (0.0.0.0 or ::): ${ports_str}"
            pub_bad=1
        elif echo "$cname" | grep -q "stratum-gateway-npm"; then
            # Allow 127.0.0.1 / ::1 / 100.64.0.0/10 (Tailscale CGNAT 100.64..127.x)
            bind_ip="$(echo "$ports_str" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+|\[::1\]' | head -n 1 || true)"
            if [ "$bind_ip" = "127.0.0.1" ] || [ "$bind_ip" = "[::1]" ]; then
                pass "NPM admin bound safely to loopback (${bind_ip})"
            elif echo "$bind_ip" | awk -F. '{if ($1==100 && $2>=64 && $2<=127) exit 0; exit 1}'; then
                pass "NPM admin bound safely to Tailscale CGNAT (${bind_ip})"
            else
                fail "NPM admin bind '${bind_ip}' is outside loopback and Tailscale 100.64.0.0/10"
            fi
        fi
    done < <(docker inspect --format '{{.Name}}|{{range $p, $conf := .NetworkSettings.Ports}}{{if $conf}}{{(index $conf 0).HostIp}}:{{(index $conf 0).HostPort}} {{end}}{{end}}' $running_ids)
fi
if [ "$pub_bad" -eq 0 ]; then
    pass "Zero containers publishing on 0.0.0.0 / ::"
fi

# 4. Verify persistence engines never attach to stratum_dmz or stratum_applications
for net in stratum_dmz stratum_applications; do
    if docker network inspect "$net" >/dev/null 2>&1; then
        bad_eng=0
        for m in $(docker network inspect "$net" --format '{{range .Containers}}{{.Name}} {{end}}'); do
            case "$m" in
                *postgres*|*mongodb*|*valkey*|*redis*)
                    # Note: mongodb container names contain 'mongodb'; nginx proxy does not
                    fail "Persistence engine '${m}' attached to '${net}'"
                    bad_eng=1
                    ;;
            esac
        done
        [ "$bad_eng" -eq 0 ] && pass "No persistence engines attached directly to '${net}'"
    fi
done

# 5. Live app isolation checks if --app-container provided
if [ -n "$APP_CONTAINER" ] && docker inspect "$APP_CONTAINER" >/dev/null 2>&1; then
    if docker exec "$APP_CONTAINER" sh -c 'getent hosts stratum-gateway-cloudflared >/dev/null 2>&1 || getent hosts cloudflared >/dev/null 2>&1'; then
        fail "App '${APP_CONTAINER}' can resolve cloudflared DNS"
    else
        pass "App '${APP_CONTAINER}' cannot resolve cloudflared DNS"
    fi

    if docker inspect "$APP_CONTAINER" --format '{{json .NetworkSettings.Networks}}' | grep -q "stratum_applications"; then
        if docker exec "$APP_CONTAINER" sh -c 'curl -s -o /dev/null -w "%{http_code}" --max-time 3 http://stratum-apps-gatekeeper:8080/ 2>/dev/null | grep -qE "^(403|000)$"'; then
            pass "App '${APP_CONTAINER}' blocked (403/denied) calling gatekeeper :8080 from stratum_applications"
        else
            fail "App '${APP_CONTAINER}' received non-403 HTTP response from gatekeeper :8080"
        fi
    fi
fi

# 6. Host DOCKER-USER check
if [ "$(uname -s)" = "Linux" ] && [ "$(id -u)" -eq 0 ]; then
    if "${SCRIPT_DIR}/stratum-firewall.sh" verify; then
        pass "DOCKER-USER kernel firewall rules verified"
    else
        fail "DOCKER-USER kernel firewall verification failed"
    fi
else
    info "DOCKER-USER iptables verify skipped (requires Linux root host; current OS=$(uname -s))"
fi

echo "----------------------------------------------------------------------------"
if [ "$FAIL_COUNT" -gt 0 ]; then
    echo "ISOLATION VERIFICATION RESULT: FAIL (${FAIL_COUNT} failed check(s))"
    exit 1
fi
echo "ISOLATION VERIFICATION RESULT: PASS"
