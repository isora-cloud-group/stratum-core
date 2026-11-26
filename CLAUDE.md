# CLAUDE.md — Stratum-Core Guidelines & Architecture Directives

> **«Aislamiento por diseño, no por disciplina»** — *(“Isolation by design, not by discipline”)*

## Repository Overview
`stratum-core` is the Tier 1 platform and infrastructure-as-code foundation for the **Stratum Sovereign Multi-Tenant Architecture**. It provides the blind perimeter DMZ (`dmz/`), centralized L4-mediated persistence engines (`database/`), central HTTP/L7 multiplexer (`gateway/`), kernel `DOCKER-USER` confinement scripts (`scripts/`), and shared validation specs (`tests/validate_specs.py`) for the entire 10-repo Stratum suite.

All single-organization and multi-organization deployments converge on **one universal organizational unit (`stratum-org`)** paired with isolated per-org tunnel bays and Central NPM. Legacy constructs (`applications/`, `stratum-apps-gatekeeper`, `stratum_applications`, `gateway_internal`, `unique-org*`, `multi-org*`, `standalone`, `X-Stratum-Upstream`) are retired and prohibited.

## Core Architectural Rules (Strict Invariants)
1. **Zero Public Ports (`0.0.0.0` Prohibited):** No container in `stratum-core` or across the Stratum suite may publish ports to `0.0.0.0`, `::`, or public host interfaces. Only two auditable exceptions exist (ADR-0007):
   - Central NPM (`stratum-gateway-npm`) admin UI `:81` bound strictly via `${NPM_ADMIN_BIND:-127.0.0.1}` (`127.0.0.0/8`, `::1`, or Tailscale CGNAT `100.64.0.0/10`) through `stratum_npm_admin_local`.
   - Tier 3 workload `--profile test` mode binding loopback (`127.0.0.1`) only.
2. **Deterministic IPv4 Planes & Daemon `/28` Pool (ADR-0008):**
   - **Fixed `10.201.0.0/16` (configurable via `.env`):**
     - `stratum_dmz`: `10.201.0.0/26` with `ip_range: 10.201.0.32/27` (`internal: true`, `enable_ipv6: false`). Static IPs live in `.2..30` (e.g., `NPM_DMZ_IP=10.201.0.10`), isolated from Docker dynamic IPAM allocations.
     - `stratum_tunnel`: `10.201.0.64/26` (`enable_icc=false`, `DOCKER-USER` chain `STRATUM-TUNNEL` permitting Cloudflare 7844 + DNS only). Only `stratum-org/tunnel/` agents attach.
     - `stratum_outbound`: `10.201.0.128/26` (`enable_icc=false`, `DOCKER-USER` chain `STRATUM-OUTBOUND`, optional `--with-outbound` web apps only).
     - `stratum_database_internal` (`blind`): `10.201.0.192/28` (`internal: true`, `enable_ipv6: false`).
     - `stratum_npm_admin_local`: `10.201.0.208/28` (`enable_icc=false`, `enable_ip_masquerade=false`, `STRATUM-NPM-ADMIN` `DROP`).
   - **Dynamic `/28` Pool (`10.200.0.0/16`):** Configured in `/etc/docker/daemon.json` (`default-address-pools`, `size: 28`, `live-restore: true`) for org bays (`stratum_<org>_ingress`), org internal buses (`stratum_<org>_internal`), `<app>_internal`, and `*_test_local`.
   - Never combine `external: true` and `internal: true` on the same network definition.
3. **Central NPM Multiplexer, Per-Org Bays & L4 Defense (ADR-0006):**
   - Inbound flow: `Cloudflare Edge -> stratum-org/tunnel (cloudflared) -> bay stratum_<org>_ingress (internal:true, stratum.role=bay) -> stratum-gateway-npm (10.201.0.10) -> stratum_dmz -> stratum-org router -> stratum_<org>_internal -> app`.
   - Bay persistence combines **(a)** `docker network connect`, **(b)** `gateway/docker-compose.bays.yml` loaded via `COMPOSE_FILE=docker-compose.yml:docker-compose.bays.yml` (never `include:`, which cannot add networks to an existing service), and **(c)** `stratum doctor --reconcile`.
   - `database/nginx/nginx.conf.template` renders `deny ${NPM_DMZ_IP};` inside `stream {}` so compromised NPM cannot traverse L4 DB ports (`5432`/`27017`).
   - Startup order: `init-core-networks.sh` -> `dmz/` -> `database/` -> `gateway/` -> `stratum-org/tunnel/` -> `stratum-org/` -> Tier 3 apps.
4. **Sovereign Valkey 8.1 & Explicit Workload Profiles (ADR-0005 / ADR-0006):**
   - Caches across the suite run `valkey/valkey:8.1-alpine` (BSD-3-Clause) with `--aclfile` (`user default off`, `user healthcheck on ><pw> -@all +ping`, and per-app `~<org>_<svc>:* &<org>_<svc>:*` prefixes). Note left-to-right rule order: `-@all +ping` is mandatory.
   - Tier 3 workloads declare explicit `profiles:` (`delegated`, `isolated`, `test`, plus optional `outbound`/`worker`); Nextcloud and Overleaf support only `isolated` and `test`.
5. **Container Hardening & Strict `.env.example` Parity:**
   - Pin all images via `.env` variables (no `:latest`). Enforce `cap_drop: [ALL]`, `no-new-privileges: true`, and `read_only: true` + `tmpfs` where supported.
   - `tests/validate_specs.py` enforces 1:1 parity between `.env.example` keys and `${VAR}` compose usage (modulo explicit `ENV_PARITY_ALLOWLIST`).
6. **Kernel vs. Desktop Verification Scope (ADR-0008):**
   - `DOCKER-USER` iptables rules, `enable_icc=false`, `:81` publishing alongside internal networks, and `daemon.json` pools MUST be verified on a real Linux host running the target Docker Engine before production sign-off, never solely on Docker Desktop.

## Subsystems
- **`scripts/`**: `init-core-networks.sh` (`stratum_tunnel` / optional `stratum_outbound`), `stratum-firewall.sh` (`DOCKER-USER` + systemd), and `verify-isolation.sh`.
- **`dmz/`**: Blind convergence bridge `stratum_dmz` (`10.201.0.0/26`, `ip_range: 10.201.0.32/27`) and `stratum-dmz-anchor`.
- **`database/`**: `postgres:16-alpine` (`scram-sha-256`), `mongo:8.0` (`rs0`), and `nginx-database` (`stratum-database-core`, L4 stream proxy denying `${NPM_DMZ_IP}`).
- **`gateway/`**: Central NPM (`jc21/nginx-proxy-manager:2.12.3` at `NPM_DMZ_IP`) + `docker-compose.bays.yml` bay override.

## Validation Commands
```bash
python3 tests/validate_specs.py --core-only
(cd dmz && docker compose --env-file .env.example config --quiet)
(cd database && docker compose --env-file .env.example config --quiet)
(cd gateway && docker compose --env-file .env.example -f docker-compose.yml -f docker-compose.bays.yml config --quiet)
docker run --rm -v "$PWD:/work" -w /work koalaman/shellcheck:stable -S style scripts/*.sh
docker run --rm -v "$PWD:/repo:ro" -w /repo rhysd/actionlint:1.7.7
```

## Attribution & Legal
- **Architect, Designer & Project Owner:** Sandra Gabriela Puerto Torres (SGPT) / Isora Cloud Group *(architect and designer; not the code creator)*
- **Code Generation & AI Engineering:** Google Antigravity AI · DeepSeek *(initial v1 code generation)*
- **License:** Apache License, Version 2.0 (Apache-2.0)
