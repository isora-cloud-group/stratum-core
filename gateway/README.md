# Stratum-Core · `gateway`

> *Isolation by design, not by discipline.*

**Repository:** `stratum-core`  
**Component:** `gateway`  
**Revision:** 3.1.0  
**Status:** Production  

---

## 1. Overview (Central NPM Multiplexer)

Starting in **v3.1.0** (ADR-0006), `gateway` hosts **solely** the central HTTP/L7 multiplexer **`stratum-gateway-npm`** (`jc21/nginx-proxy-manager:2.12.3`), serving all organizations uniformly — whether you operate one organization (`stratum-org` single tenant) or many.

> **Relocated Tunnels (`stratum-org/tunnel/`):** `cloudflared` agents no longer reside in `gateway/`. Each organization deploys its own isolated tunnel container in `stratum-org/tunnel/` (attached only to `stratum_tunnel` and that org's private bay `stratum_<org>_ingress`).

`stratum-gateway-npm` connects to:
1. **`stratum_dmz` (`external: true`, fixed IP `${NPM_DMZ_IP:-10.201.0.10}`):** Static IP inside `10.201.0.0/26` (outside Docker's `ip_range: 10.201.0.32/27`) so every organization router strictly enforces `allow ${NPM_DMZ_IP}; deny all;` and `database/` enforces `deny ${NPM_DMZ_IP};`.
2. **`stratum_npm_admin_local` (`10.201.0.208/28`, `enable_icc=false`, `enable_ip_masquerade=false`):** Minimal admin bridge enabling Docker port binding `${NPM_ADMIN_BIND:-127.0.0.1}:${NPM_ADMIN_PORT:-81}:81`, locked down on the host by `STRATUM-NPM-ADMIN` `DROP` in `scripts/stratum-firewall.sh`. *(Must be verified on the target Linux host kernel/Docker Engine; see ADR-0007 / ADR-0008.)*
3. **Organization Ingress Bays (`stratum_<org>_ingress`, `external: true`):** Dynamic per-org bridges (`10.200.0.0/16` `/28` pool, labeled `stratum.role=bay`) declared in [`docker-compose.bays.yml`](docker-compose.bays.yml).

---

## 2. Triple Bay-Persistence Mechanism (`(a)` + `(b)` + `(c)`)

Because Docker Compose `include:` cannot attach additional networks onto a service declared in the main file, active bay memberships persist across `gateway` restarts or recreations via three complementary mechanisms (ADR-0006):

* **(a) Live Attachment:** `stratum org create <org>` attaches `stratum-gateway-npm` immediately to `stratum_<org>_ingress` (`docker network connect`).
* **(b) Declarative Override (`docker-compose.bays.yml`):** `gateway/.env.example` sets `COMPOSE_FILE=docker-compose.yml:docker-compose.bays.yml`. Whenever an org is created or removed, `stratum-cli` atomically regenerates `docker-compose.bays.yml` listing all active `stratum.role=bay` networks so `docker compose up -d --force-recreate` preserves every bay attachment.
* **(c) Reconciliation (`stratum doctor`):** Verifies every `stratum.role=bay` network has **exact cardinality 2** (`stratum-tunnel-<org>` and `stratum-gateway-npm`). Passing `--reconcile` repairs missing attachments and regenerates `docker-compose.bays.yml`.

```mermaid
flowchart LR
    T["stratum-tunnel-&lt;org&gt;<br/>(in stratum-org/tunnel/)"] --> BAY(("stratum_&lt;org&gt;_ingress<br/>(Bay /28, internal:true)"))
    BAY --> NPM["stratum-gateway-npm<br/>(DMZ IP: 10.201.0.10)"]
    ADM["Operator<br/>(127.0.0.1 | Tailscale 100.64.0.0/10)"] -.->|":81 via stratum_npm_admin_local"| NPM
    NPM --> DMZ(("stratum_dmz<br/>10.201.0.0/26, internal:true"))
    DMZ -->|"HTTP :80 (allow 10.201.0.10)"| RTR["nginx-org-&lt;org&gt; router"]
    DMZ -.->|"BLOCKED (deny 10.201.0.10)"| DB["stratum-database-nginx"]
```

---

## 3. Residual Security Warning & Zero Public Ports (ADR-0006 / ADR-0007)

* **Central NPM L7 Blast Radius:** `stratum-gateway-npm` sits on every organization bay and sees unencrypted internal HTTP traffic toward org routers. Protect admin `:81` strictly on `127.0.0.1` (SSH tunnel) or Tailscale CGNAT (`100.64.0.0/10`) with strong unique passwords and MFA (`0.0.0.0` is strictly forbidden). Note that `database/nginx/nginx.conf.template` blocks `${NPM_DMZ_IP}` at L4 (`deny 10.201.0.10;`).

---

## 4. Environment Variables & Deployment Commands

See [.env.example](.env.example) for fixed IP/network parameters and pinned `NPM_VERSION`.

```bash
# 0. Ensure kernel networks & DMZ exist first
../scripts/init-core-networks.sh
(cd ../dmz && docker compose up -d)

# 1. Start Central NPM gateway (Compose automatically reads COMPOSE_FILE from .env)
cp .env.example .env && chmod 600 .env
# Edit NPM_ADMIN_BIND if using Tailscale CGNAT (default: 127.0.0.1)
docker compose up -d

# 2. Validate merged base + bays override manually:
docker compose --env-file .env -f docker-compose.yml -f docker-compose.bays.yml config --quiet
```

---

## 5. Document Control

| Field | Value |
|---|---|
| Repository | `stratum-core` |
| Component | `gateway` |
| Architect / Author | Sandra Gabriela Puerto Torres |
| Revision | 3.1.0 |
| Status | Production |
| License | Apache-2.0 |
