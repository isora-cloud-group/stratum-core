# ADR-0008: Deterministic Fixed Infrastructure Subnets (`10.201.0.0/16`) & Automated `/28` Tenant Pool (`10.200.0.0/16`)

* **Status:** Accepted *(Supplements [ADR-0001](0001-topological-island-isolation.md) and [ADR-0006](0006-org-bays-and-central-npm.md))*
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-11
* **Technical Domain:** IPAM Governance, Anti-SPOOF Deterministic Addressing & Host Capacity Planning

---

## 1. Context and Problem Statement

Unstructured Docker Compose networking creates three failure modes at multi-tenant scale:
1. **Default `/16` Address Exhaustion:** Docker's default bridge pool (`172.17.0.0/12` / `/16` allocations) allocates ~65,534 IPs per network, exhausting RFC1918 address blocks after ~30 networks (bays + org internal + app internal).
2. **Dynamic IP Drift Breaking Nginx ACLs:** Using Docker-assigned dynamic IPs for Central NPM or org routers breaks deterministic L4/L7 access control (`allow ${NPM_DMZ_IP}; deny all;` on org routers and `deny ${NPM_DMZ_IP};` on L4 DB proxy), because container restarts can shift IPs unless pinned outside the dynamic allocation range.
3. **Corporate / Cloud Route Collisions:** Blindly hardcoding `10.x.x.x` CIDRs without pre-flight verification can collide with VPNs, Tailscale, Kubernetes clusters, or host LAN routes.

---

## 2. Decision Outcome

We partition IPv4 addressing across two complementary, operator-configurable planes:

### 2.1 Fixed Core Infrastructure Plane (`10.201.0.0/16`, configurable via `.env`)
Reserved exclusively for platform-wide Tier 1 / shared control networks:

| Network | Role | Default Subnet | Fixed IPs / Dynamic Pool | Isolation Flags |
|---|---|---|---|---|
| `stratum_dmz` | Central DMZ convergence | `10.201.0.0/26` | Dynamic pool (`ip_range`): `10.201.0.32/27`; fixed static IPs in `.2..30` (`NPM_DMZ_IP=10.201.0.10`, anchor `.2`, DB proxy / org routers configurable) | `internal: true`, `enable_ipv6: false` |
| `stratum_tunnel` | Outbound Cloudflare 7844 edge | `10.201.0.64/26` | Dynamic by Docker | `enable_icc: false`, `DOCKER-USER` `STRATUM-TUNNEL` |
| `stratum_outbound` | Optional web outbound (80/443) | `10.201.0.128/26` | Dynamic by Docker | `enable_icc: false`, `DOCKER-USER` `STRATUM-OUTBOUND` |
| `stratum_database_internal` | Blind DB engine island | `10.201.0.192/28` | Dynamic by Docker | `internal: true`, `enable_ipv6: false` |
| `stratum_npm_admin_local` | Minimal `:81` admin bridge | `10.201.0.208/28` | Dynamic by Docker | `enable_icc: false`, `enable_ip_masquerade=false`, `STRATUM-NPM-ADMIN` `DROP` |

* **Explicit DMZ `ip_range` Guard:** `dmz/docker-compose.yml` configures `ip_range: ${STRATUM_DMZ_IP_RANGE:-10.201.0.32/27}` inside `10.201.0.0/26`, guaranteeing Docker IPAM never assigns a dynamic container IP in `10.201.0.1–10.201.0.31`, permanently preventing collision with `${NPM_DMZ_IP:-10.201.0.10}` or statically addressed DMZ components.

### 2.2 Automated `/28` Pool for Tenants & Workloads (`10.200.0.0/16`)
Configured once at the host Docker daemon level in `/etc/docker/daemon.json` (plus `"live-restore": true`):
```json
{
  "default-address-pools": [
    { "base": "10.200.0.0/16", "size": 28 }
  ],
  "live-restore": true
}
```
* Provides **4,096 non-overlapping `/28` subnets** (14 usable host IPs each) assigned automatically without manual CIDR bookkeeping for:
  * Org ingress bays (`stratum_<org>_ingress`, max 2 members)
  * Org internal buses (`stratum_<org>_internal`)
  * Isolated app internal networks (`<app>_internal`)
  * Local test networks (`<app>_test_local`)
* Workloads requiring >14 containers on a single internal subnet are flagged as explicit scaling exceptions rather than bloating every tenant network to `/24`.

### 2.3 Mandatory Pre-Flight Host Route Check & Target-Kernel Verification
* **Pre-Flight Collision Check:** Operators and `stratum doctor` (plus `scripts/init-core-networks.sh` warning) inspect `ip route show` and existing Docker bridges **before** deployment to verify `10.200.0.0/16` and `10.201.0.0/16` do not overlap existing host LAN, VPC, or VPN routes. All fixed CIDRs remain overridable via `.env`.
* **Linux Host Verification Requirement:** Kernel-dependent mechanisms (`DOCKER-USER` iptables/ip6tables rules, `enable_icc=false`, `enable_ip_masquerade=false`, `:81` binding alongside internal networks, and `daemon.json` `/28` pool allocation) **must** be validated directly on the target Linux Docker Engine host — never on Docker Desktop for Windows/macOS.

---

## 3. Considered Options

* **Option A: Leave Docker default `/16`/`/20` pools across all tenant nets.** (Rejected: exhausts Docker address space at ~30 networks).
* **Option B: Manually manage static CIDRs per organization and per app in `.env`.** (Rejected: error-prone manual CIDR tracking).
* **Option C: Split `10.201.0.0/16` fixed core planes (`ip_range` separated) + `10.200.0.0/16` `/28` Docker daemon pool.** (Selected: deterministic DMZ security IPs + zero-touch tenant subnet automation).

---

## 4. Consequences and Trade-offs

* Installing Docker `default-address-pools` requires editing `/etc/docker/daemon.json` once during host provisioning and restarting `dockerd` (`stratum doctor` detects missing `/28` pool configuration).
* `10.200.0.0/16` and `10.201.0.0/16` assume those RFC1918 `/16` blocks are free on the host; when already in use by corporate routing, operators override them symmetrically in `/etc/docker/daemon.json` and `dmz/.env` / `database/.env` / `gateway/.env`.
