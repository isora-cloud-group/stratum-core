# Stratum-Core · `gateway`

> *Isolation by design, not by discipline.*

**Repository:** `stratum-core`  
**Component:** `gateway`  
**Revision:** `3.0.0`  
**Status:** Production  

---

## 1. Overview & Scenario Scope (`--profile unique-org` Only)

Starting in **v3.0.0** (ADR-0006), `gateway` is dedicated exclusively to **Mono-Organization (`unique-org` / `unique-org-dedicated`) deployments** using explicit Compose profile `--profile unique-org`.

> **Multi-Organization Note:** In `multi-org` deployments, each `stratum-org` instance terminates its own sovereign `cloudflared` tunnel directly into its organization router (`stratum_${TENANT_ORG}_ingress`). Shared NPM is **not** required or started in `multi-org`.

When started with `docker compose --profile unique-org up -d`, this stack provisions three hardened containers:
1. **`cloudflared` (`stratum-gateway-cloudflared`):** Distroless UID `65532:65532`, `read_only: true`, attached **only** to `stratum_egress` (NAT `enable_icc=false` + `DOCKER-USER` restricted to Cloudflare 7844) and `stratum_gateway_internal` (`internal: true`). Zero direct route to DMZ or apps.
2. **`npm` (`stratum-gateway-npm`):** Connected to `stratum_gateway_internal` (`internal: true`), `stratum_dmz` (`internal: true`), and (unless overridden with `docker-compose.tunnel-admin.yml`) the dedicated non-masqueraded bridge `stratum_npm_admin_local` (`enable_icc=false`, `enable_ip_masquerade=false`) so Docker publishes admin port `:81` onto `${NPM_ADMIN_BIND:-127.0.0.1}` (never `0.0.0.0`). Mounts `./npm/custom/http_top.conf` `:ro` at `/etc/stratum/http_top.conf` and copies it into `/data/nginx/custom/http_top.conf` prior to `/init` so NPM's `prepare` ownership step never fails on a read-only bind mount while stripping client-supplied `X-Stratum-Upstream` / `X-Stratum-Port` headers globally before Proxy Host evaluation. Admin `:81` can also be removed completely with `docker-compose.tunnel-admin.yml`.
3. **`apps-gatekeeper` (`stratum-apps-gatekeeper`):** Non-root UID `101:101`, `read_only: true`, `cap_drop: [ALL]`, dual-homed between `stratum_dmz` (`internal: true`) and `stratum_applications` (`internal: true`).

---

## 2. Topology & Dynamic Whitelist Gatekeeper

```mermaid
flowchart LR
    CF_EDGE["Cloudflare Edge"] <-->|"7844 via stratum_egress (DOCKER-USER)"| CF["cloudflared (unique-org)"]
    CF --> GW(("gateway_internal<br/>internal:true (2 members)"))
    GW --> NPM["NPM (:80) / Admin (:81 loopback|Tailscale|WARP)"]
    NPM --> DMZ(("stratum_dmz<br/>internal:true"))
    DMZ --> GK["stratum-apps-gatekeeper<br/>:8080 (allow DMZ; deny all)"]
    GK -->|"X-Stratum-Upstream: ^app-[a-z0-9-]+$"| APPS(("stratum_applications<br/>internal:true"))
    APPS --> APP["Tier 3 Web App (alias: app-&lt;project&gt;)"]
    APP -->|":5432 / :27017 (L4)"| GK --> DMZ --> DB["stratum-database-core"]
```

### Gatekeeper Security Rules
- **Unidirectional HTTP Guard:** `allow ${STRATUM_DMZ_SUBNET}; deny all;` on port `:8080`. Requests originating from `stratum_applications` receive **HTTP `403 Forbidden`**.
- **Strict Upstream Whitelist:** `X-Stratum-Upstream` must match `^app-([a-z0-9][a-z0-9-]{0,48})$`. `X-Stratum-Port` defaults to `80` and accepts only allowlisted app ports (`80`, `3000`, `7867`, `8000`, `8080`). Core container names (`npm`, `cloudflared`, `stratum-*`, IPs) return **`400 Bad Request`**.
- **Anti-Spoofing in NPM:** Every Proxy Host pointing to `http://stratum-apps-gatekeeper:8080` **must** set in NPM Advanced Configuration:
  ```nginx
  proxy_set_header X-Stratum-Upstream "app-python";
  proxy_set_header X-Stratum-Port "8000";
  ```
- **NPM `:81` Warning & Zero Public Ports (ADR-0007):** NPM's admin port `:81` is reachable inside `stratum_dmz`; protect NPM with strong credentials/MFA because compromising NPM exposes both `gateway_internal` and `stratum_dmz`. On the host, `NPM_ADMIN_BIND` must ONLY be loopback (`127.0.0.1` / `::1`) or Tailscale CGNAT (`100.64.0.0/10`), verified by `stratum doctor`, or omitted using:
  ```bash
  docker compose -f docker-compose.yml -f docker-compose.tunnel-admin.yml --profile unique-org up -d
  ```
- **Shared Responsibility Notice:** Applications inside `stratum_applications` share a common bridge segment; data isolation between peer apps depends on per-service database credentials/roles (`<org>_<service>`) or isolated `unique-org-dedicated` deployments for high-risk apps.

---

## 3. Environment Variables & Deployment Commands

See [.env.example](.env.example) for separated Multi-Org vs `unique-org` network variables and pinned image versions (`CLOUDFLARED_VERSION`, `NPM_VERSION`, `NGINX_VERSION`).

```bash
# 0. Ensure kernel networks & DMZ exist first
../scripts/init-core-networks.sh
(cd ../dmz && docker compose up -d)

# 1. Configure & start unique-org gateway
cp .env.example .env && chmod 600 .env
# Edit CF_TUNNEL_TOKEN and optional NPM_ADMIN_BIND (127.0.0.1 or Tailscale IP)
docker compose --env-file .env --profile unique-org up -d
```

---

## 4. Document Control

| Field | Value |
|---|---|
| Repository | `stratum-core` |
| Component | `gateway` |
| Architect / Author | Sandra Gabriela Puerto Torres |
| Revision | 3.0.0 |
| Status | Production |
| License | Apache-2.0 |
