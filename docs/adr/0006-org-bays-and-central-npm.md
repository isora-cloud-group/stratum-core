# ADR-0006: Universal `stratum-org` Organizational Unit, Per-Org Tunnel Bays & Central NPM Multiplexer

* **Status:** Accepted *(Amends ingress placement in [ADR-0004](0004-authenticated-tunnel-ingress.md))*
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-11
* **Technical Domain:** Ingress Topology, Multi-Organization Isolation & Workload Deployment Modes

---

## 1. Context and Problem Statement

Earlier platform revisions maintained two parallel topologies: `unique-org` (putting a central `cloudflared`, central NPM, and an intermediate `stratum-apps-gatekeeper` nginx tier on a shared `stratum_applications` network) alongside `multi-org` (`stratum-org` with embedded PostgreSQL/MongoDB options and `cloudflared` inside the org compose file). That split caused three architectural problems:
1. Duplicating a separate mono-organization topology (`applications/`, `gatekeeper`, `unique-org*`) created divergent code paths, dynamic `X-Stratum-Upstream` header surfaces, and unnecessary proxying overhead, when a single organization is simply an instance of `stratum-org` with one tenant.
2. Putting `cloudflared` in the same compose stack or bridge as `stratum_dmz` / routing components unnecessarily widened the attack surface if an edge tunnel process were compromised or restarted independently.
3. Embedding optional `postgres`/`mongodb` containers directly inside `stratum-org` duplicated Tier 1 `stratum-core/database/` persistence management.

How should Stratum unify single-organization and multi-organization hosting under one coherent architecture without sacrificing lateral isolation or operational simplicity?

---

## 2. Decision Outcome

We standardize on **one universal organizational unit (`stratum-org`)**, **isolated per-org tunnel bays**, **central NPM multiplexing**, and **three explicit workload deployment profiles**:

### 2.1 Universal Organization Unit & Per-Org Bays
* **Single Organization = One `stratum-org` Instance:** Retired concepts (`applications/`, `stratum-apps-gatekeeper`, `stratum_applications`, `gateway_internal`, `unique-org*`, `multi-org*`, `standalone`, `X-Stratum-Upstream`) are removed permanently.
* **Separate Tunnel Project (`stratum-org/tunnel/`):** Each organization deploys `stratum-tunnel-<org>` (`cloudflare/cloudflared:2026.2.0`, `UID 65532`, metrics disabled via `--metrics 127.0.0.1:0` and `TUNNEL_MANAGEMENT_DIAGNOSTICS=false`) in its own Compose project, attached **exclusively** to `stratum_tunnel` (`enable_icc=false`) and its dedicated **org bay** `stratum_<org>_ingress` (`internal: true`, `stratum.role=bay`, `stratum.org=<org>`, `/28` from `10.200.0.0/16`).
* **Central NPM Multiplexer (`stratum-core/gateway/`):** Runs **only** `jc21/nginx-proxy-manager:2.12.3` (`stratum-gateway-npm`), with fixed DMZ IP `${NPM_DMZ_IP:-10.201.0.10}` on `stratum_dmz`, admin bridge `stratum_npm_admin_local` (`enable_icc=false`, `enable_ip_masquerade=false`), and connections into each active org bay `stratum_<org>_ingress`.
* **Triple Bay-Persistence Mechanism (`(a)` + `(b)` + `(c)`):** Because Docker Compose `include:` cannot append networks onto a service defined in the main file, bay attachments persist across NPM container recreations through:
  * **(a)** Immediate `docker network connect stratum_<org>_ingress stratum-gateway-npm` when an org is created (`stratum org create`).
  * **(b)** Declarative override file `gateway/docker-compose.bays.yml` regenerated atomically by `stratum-cli` from `stratum.role=bay` Docker labels and loaded automatically via `COMPOSE_FILE=docker-compose.yml:docker-compose.bays.yml` (verified by CI with `-f docker-compose.yml -f docker-compose.bays.yml config`).
  * **(c)** Reconciliation check in `stratum doctor` (auto-repaired via `--reconcile`), verifying every bay holds **exactly two members** (`stratum-tunnel-<org>` and `stratum-gateway-npm`).
* **Traffic Flow:**
  * Inbound: `Cloudflare Edge -> cloudflared (<org>) -> bay stratum_<org>_ingress -> Central NPM -> stratum_dmz -> router (<org> at ${ROUTER_DMZ_IP}:80) -> stratum_<org>_internal -> app`
  * Data: `app -> router (<org> at ${ROUTER_ORG_IP}:5432|:27017) -> stratum_dmz -> stratum-database-nginx (alias stratum-database-core) -> stratum_database_internal -> Postgres / MongoDB` (or `app -> org-valkey:6379` inside `stratum_<org>_internal`).

### 2.2 Three Explicit Workload Profiles (+ Optional `outbound` & `worker`)
All Tier 3 workload services declare explicit `profiles:` (no unprofiled workload services):
1. **`delegated`** *(Laravel, Python, Node, Spring)*: App joins `stratum_<org>_internal` (plus optional `<app>_internal` for `worker`), consuming shared Tier 1 PostgreSQL/MongoDB via its org router and sovereign Valkey 8.1 via ACLs in `stratum-org`.
2. **`isolated`** *(All 6 workloads including Nextcloud & Overleaf)*: App deploys its own dedicated persistence engines (Postgres/MongoDB/Valkey 8.1) inside a private `<app>_internal` (`internal: true`) network alongside HTTP exposure through `stratum_<org>_internal`.
3. **`test`** *(All 6 workloads)*: Local/sandbox equivalent of `isolated` binding web port strictly to `127.0.0.1` (default) in `<app>_test_local`. No dependency on `stratum-core` or `stratum-org`.
* **`stratum-org` Router-Only & Valkey-Only:** `stratum-org` no longer deploys internal PostgreSQL/MongoDB containers (`postgres`/`mongodb` services removed cleanly as a breaking change; Tier 1 `stratum-core/database/` provides centralized multi-org persistence).

---

## 3. Considered Options

* **Option A: Maintain parallel `unique-org` (gatekeeper) and `multi-org` architectures.** (Rejected: high maintenance divergence, `X-Stratum-Upstream` spoofing risk if `http_top.conf` missed, duplicated persistence engines).
* **Option B: Deploy one dedicated NPM instance inside every `stratum-org`.** (Rejected: disproportionate RAM overhead per small tenant; centralized NPM gives one hardened L7 control UI).
* **Option C: Universal `stratum-org`, separate `tunnel/` bays, and central NPM multiplexed via DMZ.** (Selected: minimal overhead per org while keeping org backends off any shared app bridge).

---

## 4. Consequences, Defense-in-Depth & Residual Risks

### Defense-in-Depth Boundaries
* **Database L4 Deny Rule:** `database/nginx/nginx.conf.template` injects `deny ${NPM_DMZ_IP};` (`10.201.0.10`) followed by `allow all;` inside `stream {}`, ensuring Central NPM can never initiate L4 database connections even if compromised.
* **Org Router Strict IP Bind & Source Allowlist:** Every `stratum-org` Nginx router binds its HTTP listener exclusively to `${ROUTER_DMZ_IP}:80` with `allow ${NPM_DMZ_IP}; deny all;` (blocking lateral HTTP requests from peer org routers in DMZ) and binds its L4 database stream ports `:5432`/`:27017` exclusively to `${ROUTER_ORG_IP}` (not `0.0.0.0`).
* **Startup Order:** `init-core-networks.sh` → `dmz/` → `database/` → `gateway/` → `stratum-org/tunnel/` → `stratum-org/` → workloads.

### Explicitly Documented Residual Risks
1. **Central NPM Blast Radius (Critical Trust Boundary):** Central NPM terminates unencrypted HTTP routing inside every active org bay (`stratum_<org>_ingress`) and holds L7 access across all org routers in `stratum_dmz`. Operators **must** protect `:81` behind SSH port forwarding or Tailscale CGNAT (`100.64.0.0/10`) with strong unique credentials/MFA and rotate access diligently. Where strict zero shared-proxy blast radius is required (e.g., regulated tenants), alternative ingress topologies bypassing shared NPM (e.g., direct per-org Cloudflare routing to org routers or internal WireGuard/Tailscale termination) should be evaluated in future revisions, alongside future **mTLS** between central NPM and org routers.
2. **Router IP Enforcement without Cryptographic Auth:** HTTP routing on `${ROUTER_DMZ_IP}:80` trusts `${NPM_DMZ_IP}` at IP layer inside `internal: true` DMZ (subject to Docker bridge IP integrity); mTLS is planned for future hardening.
3. **Shared Intra-Org Network (`stratum_<org>_internal`):** Workloads running under `delegated` within the *same* organization share an internal bridge; isolation is cross-organization by design. Sensitive apps should run `isolated`.
4. **`NPM` Container Privileges:** Upstream `jc21/nginx-proxy-manager` requires writable `/data` and `/etc/letsencrypt` plus minimal capability adjustments; documented in `gateway/docker-compose.yml` and `SECURITY.md`.
