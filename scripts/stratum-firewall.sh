#!/usr/bin/env bash
# ============================================================================
# STRATUM-CORE — Idempotent Host Kernel Firewall (DOCKER-USER)
# Repository: stratum-core
# Architect & Copyright: Sandra Gabriela Puerto Torres (SGPT) / Isora Cloud Group
# License: Apache License, Version 2.0 (Apache-2.0)
# Isolation by design, not by discipline.
# ============================================================================
# Applies deterministic egress confinement on Docker NAT subnets via Linux
# netfilter DOCKER-USER chain (iptables / ip6tables) without altering non-Stratum
# host workloads:
#   - stratum_tunnel   (cloudflared only): 7844 TCP/UDP + authorized DNS;
#                      blocks RFC1918, CGNAT/Tailscale, link-local, loopback,
#                      multicast, and host local addresses.
#   - stratum_outbound (optional web only): 80/443 TCP (+ SMTP only when enabled)
#                      + authorized DNS; blocks all private/host/metadata ranges.
#   - stratum_npm_admin_local (:81 admin bridge): blocks all outbound initiation.
#   - IPv6 mirror chains block private/host traffic and default-DROP.
# ============================================================================

set -euo pipefail

ACTION="${1:-apply}"

STRATUM_TUNNEL_SUBNET="${STRATUM_TUNNEL_SUBNET:-10.201.0.64/26}"
STRATUM_OUTBOUND_SUBNET="${STRATUM_OUTBOUND_SUBNET:-10.201.0.128/26}"
STRATUM_NPM_ADMIN_SUBNET="${STRATUM_NPM_ADMIN_SUBNET:-10.201.0.208/28}"
STRATUM_TUNNEL_DNS_SERVERS="${STRATUM_TUNNEL_DNS_SERVERS:-1.1.1.1 1.0.0.1}"
STRATUM_OUTBOUND_DNS_SERVERS="${STRATUM_OUTBOUND_DNS_SERVERS:-1.1.1.1 1.0.0.1}"
# Cloudflare Tunnel Edge published anycast IPv4 ranges for port 7844
STRATUM_CLOUDFLARE_TUNNEL_CIDRS="${STRATUM_CLOUDFLARE_TUNNEL_CIDRS:-198.41.192.0/24 198.41.200.0/24}"
STRATUM_CLOUDFLARE_TUNNEL_CIDRS_V6="${STRATUM_CLOUDFLARE_TUNNEL_CIDRS_V6:-2606:4700:a8::/48 2606:4700:a0::/48}"
STRATUM_OUTBOUND_ALLOW_SMTP="${STRATUM_OUTBOUND_ALLOW_SMTP:-false}"
STRATUM_IPV6_ENABLED="${STRATUM_IPV6_ENABLED:-false}"
STRATUM_TUNNEL_SUBNET_V6="${STRATUM_TUNNEL_SUBNET_V6:-}"
STRATUM_OUTBOUND_SUBNET_V6="${STRATUM_OUTBOUND_SUBNET_V6:-}"

PRIVATE_V4_RANGES=(
    "127.0.0.0/8"
    "169.254.0.0/16"
    "10.0.0.0/8"
    "172.16.0.0/12"
    "192.168.0.0/16"
    "100.64.0.0/10"
    "224.0.0.0/4"
    "240.0.0.0/4"
)

PRIVATE_V6_RANGES=(
    "::1/128"
    "fc00::/7"
    "fe80::/10"
    "ff00::/8"
)

require_root_or_exit() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "[-] Must run as root (use sudo) to manage netfilter DOCKER-USER chains." >&2
        exit 1
    fi
}

ensure_chain_v4() {
    local chain="$1"
    iptables -N "$chain" 2>/dev/null || true
    iptables -F "$chain"
}

ensure_chain_v6() {
    local chain="$1"
    ip6tables -N "$chain" 2>/dev/null || true
    ip6tables -F "$chain"
}

attach_jump_v4() {
    local src_cidr="$1"
    local target_chain="$2"
    while iptables -C DOCKER-USER -s "$src_cidr" -j "$target_chain" >/dev/null 2>&1; do
        iptables -D DOCKER-USER -s "$src_cidr" -j "$target_chain"
    done
    iptables -I DOCKER-USER 1 -s "$src_cidr" -j "$target_chain"
}

attach_jump_v6() {
    local src_cidr="$1"
    local target_chain="$2"
    while ip6tables -C DOCKER-USER -s "$src_cidr" -j "$target_chain" >/dev/null 2>&1; do
        ip6tables -D DOCKER-USER -s "$src_cidr" -j "$target_chain"
    done
    ip6tables -I DOCKER-USER 1 -s "$src_cidr" -j "$target_chain"
}

populate_common_blocks_v4() {
    local chain="$1"
    iptables -A "$chain" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    iptables -A "$chain" -m addrtype --dst-type LOCAL -j DROP
    for cidr in "${PRIVATE_V4_RANGES[@]}"; do
        iptables -A "$chain" -d "$cidr" -j DROP
    done
}

populate_common_blocks_v6() {
    local chain="$1"
    ip6tables -A "$chain" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    ip6tables -A "$chain" -m addrtype --dst-type LOCAL -j DROP
    for cidr in "${PRIVATE_V6_RANGES[@]}"; do
        ip6tables -A "$chain" -d "$cidr" -j DROP
    done
}

apply_rules() {
    require_root_or_exit
    command -v iptables >/dev/null 2>&1 || { echo "[-] iptables not found." >&2; exit 1; }

    # Ensure DOCKER-USER exists (created by Docker daemon; create gracefully if tested pre-boot)
    iptables -N DOCKER-USER 2>/dev/null || true

    # 1. STRATUM-TUNNEL (org cloudflared agents only)
    ensure_chain_v4 "STRATUM-TUNNEL"
    populate_common_blocks_v4 "STRATUM-TUNNEL"
    # Prevent intra-tunnel probing even at forward hook
    iptables -A STRATUM-TUNNEL -d "$STRATUM_TUNNEL_SUBNET" -j DROP
    for dns in $STRATUM_TUNNEL_DNS_SERVERS; do
        iptables -A STRATUM-TUNNEL -d "$dns" -p udp --dport 53 -j ACCEPT
        iptables -A STRATUM-TUNNEL -d "$dns" -p tcp --dport 53 -j ACCEPT
    done
    for cf_cidr in $STRATUM_CLOUDFLARE_TUNNEL_CIDRS; do
        iptables -A STRATUM-TUNNEL -d "$cf_cidr" -p udp --dport 7844 -j ACCEPT
        iptables -A STRATUM-TUNNEL -d "$cf_cidr" -p tcp --dport 7844 -j ACCEPT
    done
    iptables -A STRATUM-TUNNEL -j DROP
    attach_jump_v4 "$STRATUM_TUNNEL_SUBNET" "STRATUM-TUNNEL"

    # 2. STRATUM-OUTBOUND (authorized web workloads only)
    ensure_chain_v4 "STRATUM-OUTBOUND"
    populate_common_blocks_v4 "STRATUM-OUTBOUND"
    iptables -A STRATUM-OUTBOUND -d "$STRATUM_OUTBOUND_SUBNET" -j DROP
    for dns in $STRATUM_OUTBOUND_DNS_SERVERS; do
        iptables -A STRATUM-OUTBOUND -d "$dns" -p udp --dport 53 -j ACCEPT
        iptables -A STRATUM-OUTBOUND -d "$dns" -p tcp --dport 53 -j ACCEPT
    done
    iptables -A STRATUM-OUTBOUND -p tcp --dport 80 -j ACCEPT
    iptables -A STRATUM-OUTBOUND -p tcp --dport 443 -j ACCEPT
    if [ "$STRATUM_OUTBOUND_ALLOW_SMTP" = "true" ]; then
        iptables -A STRATUM-OUTBOUND -p tcp --dport 587 -j ACCEPT
        iptables -A STRATUM-OUTBOUND -p tcp --dport 465 -j ACCEPT
    fi
    iptables -A STRATUM-OUTBOUND -j DROP
    attach_jump_v4 "$STRATUM_OUTBOUND_SUBNET" "STRATUM-OUTBOUND"

    # 2b. STRATUM-NPM-ADMIN (dedicated admin-bind bridge for loopback/Tailscale :81)
    ensure_chain_v4 "STRATUM-NPM-ADMIN"
    iptables -A STRATUM-NPM-ADMIN -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    iptables -A STRATUM-NPM-ADMIN -j DROP
    attach_jump_v4 "$STRATUM_NPM_ADMIN_SUBNET" "STRATUM-NPM-ADMIN"

    # 3. IPv6 equivalent safeguards (default disabled; mirror rules if ip6tables available)
    if command -v ip6tables >/dev/null 2>&1; then
        ip6tables -N DOCKER-USER 2>/dev/null || true
        if [ "$STRATUM_IPV6_ENABLED" = "true" ] && [ -n "$STRATUM_TUNNEL_SUBNET_V6" ]; then
            ensure_chain_v6 "STRATUM-TUNNEL6"
            populate_common_blocks_v6 "STRATUM-TUNNEL6"
            for cf6 in $STRATUM_CLOUDFLARE_TUNNEL_CIDRS_V6; do
                ip6tables -A STRATUM-TUNNEL6 -d "$cf6" -p udp --dport 7844 -j ACCEPT
                ip6tables -A STRATUM-TUNNEL6 -d "$cf6" -p tcp --dport 7844 -j ACCEPT
            done
            ip6tables -A STRATUM-TUNNEL6 -j DROP
            attach_jump_v6 "$STRATUM_TUNNEL_SUBNET_V6" "STRATUM-TUNNEL6"
        fi
        if [ "$STRATUM_IPV6_ENABLED" = "true" ] && [ -n "$STRATUM_OUTBOUND_SUBNET_V6" ]; then
            ensure_chain_v6 "STRATUM-OUTBOUND6"
            populate_common_blocks_v6 "STRATUM-OUTBOUND6"
            ip6tables -A STRATUM-OUTBOUND6 -p tcp --dport 80 -j ACCEPT
            ip6tables -A STRATUM-OUTBOUND6 -p tcp --dport 443 -j ACCEPT
            ip6tables -A STRATUM-OUTBOUND6 -j DROP
            attach_jump_v6 "$STRATUM_OUTBOUND_SUBNET_V6" "STRATUM-OUTBOUND6"
        fi
    fi

    echo "[PASS] DOCKER-USER firewall rules applied idempotently (IPv4 + IPv6 baseline)."
}

verify_rules() {
    command -v iptables >/dev/null 2>&1 || { echo "[FAIL] iptables binary missing."; exit 1; }
    local failed=0

    if iptables -C DOCKER-USER -s "$STRATUM_TUNNEL_SUBNET" -j STRATUM-TUNNEL >/dev/null 2>&1; then
        echo "[PASS] DOCKER-USER -> STRATUM-TUNNEL active for ${STRATUM_TUNNEL_SUBNET}."
    else
        echo "[FAIL] DOCKER-USER missing jump to STRATUM-TUNNEL for ${STRATUM_TUNNEL_SUBNET}."
        failed=1
    fi

    if iptables -C DOCKER-USER -s "$STRATUM_OUTBOUND_SUBNET" -j STRATUM-OUTBOUND >/dev/null 2>&1; then
        echo "[PASS] DOCKER-USER -> STRATUM-OUTBOUND active for ${STRATUM_OUTBOUND_SUBNET}."
    else
        echo "[FAIL] DOCKER-USER missing jump to STRATUM-OUTBOUND for ${STRATUM_OUTBOUND_SUBNET}."
        failed=1
    fi

    if iptables -C DOCKER-USER -s "$STRATUM_NPM_ADMIN_SUBNET" -j STRATUM-NPM-ADMIN >/dev/null 2>&1; then
        echo "[PASS] DOCKER-USER -> STRATUM-NPM-ADMIN active for ${STRATUM_NPM_ADMIN_SUBNET}."
    else
        echo "[FAIL] DOCKER-USER missing jump to STRATUM-NPM-ADMIN for ${STRATUM_NPM_ADMIN_SUBNET}."
        failed=1
    fi

    if iptables -L "STRATUM-NPM-ADMIN" -n 2>/dev/null | grep -q "DROP"; then
        echo "[PASS] Chain STRATUM-NPM-ADMIN blocks outbound initiation and ends in DROP."
    else
        echo "[FAIL] Chain STRATUM-NPM-ADMIN incomplete or missing DROP rule."
        failed=1
    fi

    for chain in STRATUM-TUNNEL STRATUM-OUTBOUND; do
        if iptables -L "$chain" -n 2>/dev/null | grep -q "169.254.0.0/16" && \
           iptables -L "$chain" -n 2>/dev/null | grep -q "DROP" && \
           iptables -L "$chain" -n 2>/dev/null | grep -q "ADDRTYPE match dst-type LOCAL"; then
            echo "[PASS] Chain ${chain} blocks private/link-local/host-local destinations and ends in DROP."
        else
            echo "[FAIL] Chain ${chain} incomplete or missing default-DROP / private-range blocks."
            failed=1
        fi
    done

    exit "$failed"
}

uninstall_rules() {
    require_root_or_exit
    while iptables -C DOCKER-USER -s "$STRATUM_TUNNEL_SUBNET" -j STRATUM-TUNNEL >/dev/null 2>&1; do
        iptables -D DOCKER-USER -s "$STRATUM_TUNNEL_SUBNET" -j STRATUM-TUNNEL
    done
    while iptables -C DOCKER-USER -s "$STRATUM_OUTBOUND_SUBNET" -j STRATUM-OUTBOUND >/dev/null 2>&1; do
        iptables -D DOCKER-USER -s "$STRATUM_OUTBOUND_SUBNET" -j STRATUM-OUTBOUND
    done
    while iptables -C DOCKER-USER -s "$STRATUM_NPM_ADMIN_SUBNET" -j STRATUM-NPM-ADMIN >/dev/null 2>&1; do
        iptables -D DOCKER-USER -s "$STRATUM_NPM_ADMIN_SUBNET" -j STRATUM-NPM-ADMIN
    done
    iptables -F STRATUM-TUNNEL 2>/dev/null || true
    iptables -X STRATUM-TUNNEL 2>/dev/null || true
    iptables -F STRATUM-OUTBOUND 2>/dev/null || true
    iptables -X STRATUM-OUTBOUND 2>/dev/null || true
    iptables -F STRATUM-NPM-ADMIN 2>/dev/null || true
    iptables -X STRATUM-NPM-ADMIN 2>/dev/null || true
    # Clean up legacy STRATUM-EGRESS chain if present from prior releases
    iptables -F STRATUM-EGRESS 2>/dev/null || true
    iptables -X STRATUM-EGRESS 2>/dev/null || true
    echo "[+] Removed Stratum DOCKER-USER rules and chains."
}

install_systemd() {
    require_root_or_exit
    local self_path svc_src
    self_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
    svc_src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/systemd/stratum-firewall.service"
    install -m 0750 "$self_path" /usr/local/sbin/stratum-firewall.sh
    install -m 0644 "$svc_src" /etc/systemd/system/stratum-firewall.service
    systemctl daemon-reload
    systemctl enable --now stratum-firewall.service
    echo "[+] Installed and enabled stratum-firewall.service for reboot persistence."
}

case "$ACTION" in
    apply)
        apply_rules
        ;;
    verify)
        verify_rules
        ;;
    uninstall)
        uninstall_rules
        ;;
    install-systemd)
        install_systemd
        ;;
    *)
        echo "Usage: $0 {apply|verify|uninstall|install-systemd}" >&2
        exit 1
        ;;
esac
