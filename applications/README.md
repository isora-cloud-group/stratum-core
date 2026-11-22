# Stratum-Core · `applications`

> *Isolation by design, not by discipline.*

**Repository:** `stratum-core`  
**Component:** `applications`  
**Revision:** `3.0.0`  
**Status:** Production  

---

## 1. Overview & Startup Order (`--profile unique-org` Only)

The `applications/` tier decouples the **mono-organization application network (`stratum_applications`) and dynamic gatekeeper (`stratum-apps-gatekeeper`)** from the external edge (`gateway/`). This allows operators to update, reconfigure, or restart `gateway/` (`cloudflared` and `NPM`) without tearing down `stratum_applications` or interrupting running Tier 3 workloads.

Mandatory startup order for `unique-org` / `unique-org-dedicated`:

```text
init-core-networks.sh  ->  dmz/  ->  database/  ->  gateway/ (--profile unique-org)  ->  applications/ (--profile unique-org)  ->  Tier 3 apps
```

> **Multi-Organization Note:** In `multi-org` / `multi-org-dedicated` deployments, `applications/` is **not** started. Each `stratum-org` owns its own `stratum_<org>_internal` network and boundary router.

---

## 2. Topology & Gatekeeper Security Rules

```mermaid
flowchart LR
    DMZ(("stratum_dmz<br/>internal:true")) --> GK["stratum-apps-gatekeeper<br/>:8080 (allow DMZ; deny all)"]
    GK -->|"X-Stratum-Upstream: ^app-[a-z0-9-]+$"| APPS(("stratum_applications<br/>internal:true"))
    APPS --> APP["Tier 3 Web App (alias: app-&lt;project&gt;)"]
    APP -->|":5432 / :27017 (L4)"| GK --> DMZ --> DB["stratum-database-core"]
```

* **Unidirectional HTTP Guard:** `allow ${STRATUM_DMZ_SUBNET}; deny all;` plus pre-rewrite `geo $stratum_from_dmz` on `:8080`. Calls originating from `stratum_applications` receive **HTTP `403 Forbidden`**.
* **Strict Upstream & Port Whitelist:** `X-Stratum-Upstream` must match `^app-([a-z0-9][a-z0-9-]{0,48})$`. `X-Stratum-Port` defaults to `80` and allows only `{80, 3000, 7867, 8000, 8080}`. Core names (`npm`, `cloudflared`, `stratum-*`, raw IPs) and disallowed ports return **HTTP `400 Bad Request`**.
* **L4 Persistence Forwarding:** Exposes `stratum-database-nginx` / `db-gateway` aliases inside `stratum_applications` forwarding TCP `:5432` and `:27017` to `stratum-database-core` in `stratum_dmz`.
* **Container Hardening:** Runs as UID `101:101`, `read_only: true` (rendering `/tmp/nginx.conf` via `envsubst`), `cap_drop: [ALL]`, `no-new-privileges: true`, zero host ports, zero internet egress.
* **Shared Responsibility Notice:** Applications inside `stratum_applications` share a common internal bridge segment; isolation between peer apps depends on per-service database roles (`<org>_<service>`) or isolated `unique-org-dedicated` deployments for sensitive workloads.

---

## 3. Usage

```bash
cd applications
cp .env.example .env && chmod 600 .env
docker compose --env-file .env --profile unique-org up -d
```

---

## 4. Document Control

| Field | Value |
|---|---|
| Repository | `stratum-core` |
| Component | `applications` |
| Architect / Author | Sandra Gabriela Puerto Torres |
| Revision | 3.0.0 |
| Status | Production |
| License | Apache-2.0 |
