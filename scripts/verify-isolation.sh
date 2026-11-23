#!/usr/bin/env bash
# ============================================================================
# STRATUM-CORE — Reproducible Topological & Kernel Firewall Isolation Verifier
# Repository: stratum-core
# Architect & Copyright: Sandra Gabriela Puerto Torres (SGPT) / Isora Cloud Group
# License: Apache License, Version 2.0 (Apache-2.0)
# ============================================================================
# Runs live PASS/FAIL checks against active Stratum Docker networks,
# containers, Zero Public Ports invariants, org bays, L4 boundaries, and
# host DOCKER-USER kernel firewall rules.
# Usage:
#   ./scripts/verify-isolation.sh [--app-container <name>]
# ============================================================================

set -euo pipefail

APP_CONTAINER=""
FAIL_COUNT=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --app-container)
            APP_CONTAINER="${2:-}"
            shift 2
            ;;
        -h|--help)
            echo "Usage: $0 [--app-container <name>]"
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

# 1. Verify internal:true flag on fixed core internal networks & discovered org/app nets
for net in stratum_dmz stratum_database_internal; do
    if docker network inspect "$net" >/dev/null 2>&1; then
        is_int="$(docker network inspect "$net" --format '{{.Internal}}')"
        if [ "$is_int" = "true" ]; then
            pass "Network '${net}' is internal: true"
        else
            fail "Network '${net}' has Internal=${is_int} (expected true)"
        fi
    else
        info "Network '${net}' not present yet"
    fi
done

for role in bay org_internal app_internal; do
    while IFS= read -r net; do
        [ -z "$net" ] && continue
        is_int="$(docker network inspect "$net" --format '{{.Internal}}')"
        if [ "$is_int" = "true" ]; then
            pass "Labeled network '${net}' (${role}) is internal: true"
        else
            fail "Labeled network '${net}' (${role}) has Internal=${is_int} (expected true)"
        fi
    done < <(docker network ls --filter "label=stratum.role=${role}" --format '{{.Name}}')
done

# 2. Verify stratum_tunnel & stratum_outbound enable_icc=false and membership
if docker network inspect stratum_tunnel >/dev/null 2>&1; then
    icc="$(docker network inspect stratum_tunnel --format '{{index .Options "com.docker.network.bridge.enable_icc"}}')"
    members="$(docker network inspect stratum_tunnel --format '{{range .Containers}}{{.Name}} {{end}}' | xargs || true)"
    if [ "$icc" = "false" ]; then
        pass "stratum_tunnel has enable_icc=false"
    else
        fail "stratum_tunnel enable_icc=${icc} (expected false)"
    fi
    non_cf=0
    for m in $members; do
        case "$m" in
            *cloudflared*|*stratum-tunnel-*) ;;
            *) non_cf=1 ;;
        esac
    done
    if [ "$non_cf" -eq 0 ]; then
        pass "stratum_tunnel contains only cloudflared agent(s): [${members:-none}]"
    else
        fail "stratum_tunnel contains non-cloudflared container(s): [${members}]"
    fi
else
    info "stratum_tunnel not active"
fi

if docker network inspect stratum_outbound >/dev/null 2>&1; then
    icc_out="$(docker network inspect stratum_outbound --format '{{index .Options "com.docker.network.bridge.enable_icc"}}')"
    out_members="$(docker network inspect stratum_outbound --format '{{range .Containers}}{{.Name}} {{end}}' | xargs || true)"
    if [ "$icc_out" = "false" ]; then
        pass "stratum_outbound has enable_icc=false"
    else
        fail "stratum_outbound enable_icc=${icc_out} (expected false)"
    fi
    bad_out=0
    for m in $out_members; do
        case "$m" in
            *postgres*|*mongo*|*valkey*|*redis*|*cloudflared*|*tunnel*|*npm*) bad_out=1 ;;
        esac
    done
    if [ "$bad_out" -eq 0 ]; then
        pass "stratum_outbound contains zero DB/cache/tunnel/NPM containers"
    else
        fail "stratum_outbound contains forbidden container: ${out_members}"
    fi
fi

# 3. Verify per-org bay isolation (max 2 members: tunnel agent + central NPM)
while IFS= read -r bay; do
    [ -z "$bay" ] && continue
    bay_members="$(docker network inspect "$bay" --format '{{range .Containers}}{{.Name}} {{end}}' | xargs || true)"
    bay_count="$(echo "$bay_members" | wc -w | tr -d ' ')"
    has_npm=0
    unexpected=0
    for m in $bay_members; do
        case "$m" in
            stratum-gateway-npm) has_npm=1 ;;
            *cloudflared*|*stratum-tunnel-*) ;;
            *) unexpected=1 ;;
        esac
    done
    if [ "$unexpected" -eq 0 ] && [ "$bay_count" -eq 2 ] && [ "$has_npm" -eq 1 ]; then
        pass "Bay '${bay}' intact with 2 members (${bay_members})"
    elif [ "$unexpected" -ne 0 ]; then
        fail "Bay '${bay}' contains unexpected container(s): ${bay_members}"
    else
        fail "Bay '${bay}' membership incomplete (count=${bay_count}: ${bay_members}); run stratum doctor --reconcile"
    fi
done < <(docker network ls --filter "label=stratum.role=bay" --format '{{.Name}}')

# 4. Verify Zero Public Ports (no 0.0.0.0 / ::) and permitted bind IP exceptions
mapfile -t running_ids < <(docker ps -q)
pub_bad=0
if [ "${#running_ids[@]}" -gt 0 ]; then
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        cname="${line%%|*}"
        ports_str="${line#*|}"
        [ -z "$ports_str" ] && continue
        if echo "$ports_str" | grep -qE '(^|[[:space:]])(0\.0\.0\.0|\[::\]|:::)' ; then
            fail "Container '${cname}' exposes public interface (0.0.0.0 or ::): ${ports_str}"
            pub_bad=1
        elif echo "$cname" | grep -q "stratum-gateway-npm"; then
            bind_ip="$(echo "$ports_str" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+|\[::1\]' | head -n 1 || true)"
            if [ "$bind_ip" = "127.0.0.1" ] || [ "$bind_ip" = "[::1]" ]; then
                pass "NPM admin bound safely to loopback (${bind_ip})"
            elif echo "$bind_ip" | awk -F. '{if ($1==100 && $2>=64 && $2<=127) exit 0; exit 1}'; then
                pass "NPM admin bound safely to Tailscale CGNAT (${bind_ip})"
            else
                fail "NPM admin bind '${bind_ip}' is outside loopback and Tailscale 100.64.0.0/10"
            fi
        fi
    done < <(docker inspect --format '{{.Name}}|{{range $p, $conf := .NetworkSettings.Ports}}{{if $conf}}{{(index $conf 0).HostIp}}:{{(index $conf 0).HostPort}} {{end}}{{end}}' "${running_ids[@]}")
fi
if [ "$pub_bad" -eq 0 ]; then
    pass "Zero containers publishing on 0.0.0.0 / ::"
fi

# 5. Verify persistence engines never attach to DMZ, tunnel, outbound, admin, or bays
mapfile -t bay_nets < <(docker network ls --filter "label=stratum.role=bay" --format '{{.Name}}')
for net in stratum_dmz stratum_tunnel stratum_outbound stratum_npm_admin_local "${bay_nets[@]}"; do
    if docker network inspect "$net" >/dev/null 2>&1; then
        bad_eng=0
        for m in $(docker network inspect "$net" --format '{{range .Containers}}{{.Name}} {{end}}'); do
            case "$m" in
                *nginx*|*router*) ;;
                *postgres*|*mongodb*|*valkey*|*redis*)
                    fail "Persistence engine '${m}' attached directly to '${net}'"
                    bad_eng=1
                    ;;
            esac
        done
        [ "$bad_eng" -eq 0 ] && pass "No persistence engines attached directly to '${net}'"
    fi
done

# 6. Live app isolation probe if --app-container provided
if [ -n "$APP_CONTAINER" ] && docker inspect "$APP_CONTAINER" >/dev/null 2>&1; then
    if docker exec "$APP_CONTAINER" sh -c 'getent hosts cloudflared >/dev/null 2>&1 || getent hosts stratum-gateway-npm >/dev/null 2>&1'; then
        fail "App '${APP_CONTAINER}' can resolve tunnel or NPM DNS"
    else
        pass "App '${APP_CONTAINER}' cannot resolve cloudflared or NPM DNS"
    fi
fi

# 7. Host DOCKER-USER check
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
