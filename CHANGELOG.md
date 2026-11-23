# Changelog — Stratum-Core

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [3.1.0] - 2026-11-22

### Added
- **Deterministic Network Plane & `/28` Pool (`ADR-0008`):** Partitioned core infrastructure networks inside `10.201.0.0/16` (`stratum_dmz` `10.201.0.0/26` with `ip_range: 10.201.0.32/27`, `stratum_tunnel` `10.201.0.64/26`, `stratum_outbound` `10.201.0.128/26`, `stratum_database_internal` `10.201.0.192/28`, `stratum_npm_admin_local` `10.201.0.208/28`) and documented Docker daemon `default-address-pools` (`10.200.0.0/16` `/28`) for tenant networks and org bays.
- **Central NPM Bay Persistence (`ADR-0006`):** Added `gateway/docker-compose.bays.yml` loaded via `COMPOSE_FILE=docker-compose.yml:docker-compose.bays.yml` and tested via `-f docker-compose.yml -f docker-compose.bays.yml config` in CI.
- **L4 Proxy Defense against NPM (`database/nginx/nginx.conf.template`):** Converted database Nginx config to template rendered with `NPM_DMZ_IP`, explicitly denying `${NPM_DMZ_IP}` (`deny 10.201.0.10;`) inside `stream {}`.
- **CI Variable Parity Guard (`tests/validate_specs.py`):** Added permanent 1:1 parity enforcement between `.env.example` keys and `docker-compose*.yml` variables (with explicit `ENV_PARITY_ALLOWLIST`) plus retired-profile rejection and updated CI `shellcheck` + `docker-smoke-test`.

### Changed
- **Universal `stratum-org` + Central NPM Multiplexer (`gateway/`):** Removed `cloudflared`, `http_top.conf`, `docker-compose.tunnel-admin.yml`, and `--profile unique-org` from `gateway/`; `stratum-gateway-npm` now connects centrally over `stratum_dmz` (`10.201.0.10`) to per-org bays `stratum_<org>_ingress` while org `cloudflared` runs inside `stratum-org/tunnel/`.
- **Ingress & Firewall Scripts (`scripts/`):** Updated `init-core-networks.sh`, `stratum-firewall.sh` (`STRATUM-TUNNEL` chain replacing `STRATUM-EGRESS`), and `verify-isolation.sh` (removed `--mode unique-org|multi-org`, added `stratum.role=bay` membership audit).
- **ADRs & Policy Docs:** Added [ADR-0006](docs/adr/0006-org-bays-and-central-npm.md) and [ADR-0008](docs/adr/0008-deterministic-addressing-and-subnet-pool.md); added non-intrusive status pointers on [ADR-0003](docs/adr/0003-sovereign-local-redis-bus.md) and [ADR-0004](docs/adr/0004-authenticated-tunnel-ingress.md); updated `ADR-0005`, `ADR-0007`, `SECURITY.md` (documented NPM blast radius, IP-only router trust, shared org bridge risks), `README.md`, `CLAUDE.md`, `.cursorrules`, and `docs/MANUAL_DE_USO.md`.

### Removed *(Breaking)*
- Removed `applications/` (`stratum-apps-gatekeeper`), `stratum_applications`, `gateway_internal`, `http_top.conf`, `docker-compose.tunnel-admin.yml`, and `DISEÑO-UNIQUE-ORG.md`.
- Retired legacy workload/core profile names (`multi-org`, `multi-org-dedicated`, `unique-org`, `unique-org-dedicated`, `standalone`) in favor of explicit `delegated`, `isolated`, and `test` workload profiles.

---

## [3.0.0] - 2026-11-22

### Added
- **Architectural Design & New ADRs:** `ADR-0005` (Valkey BSD-3-Clause migration & ACL), `ADR-0007` (Zero Public Ports policy & controlled admin exceptions), and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
- **Kernel Firewall & Network Bootstrap (`scripts/`):** Added idempotent `scripts/init-core-networks.sh`, `scripts/stratum-firewall.sh` (`DOCKER-USER` IPv4/IPv6 chains + `systemd` persistence), and `scripts/verify-isolation.sh`.
- **Supply Chain Automation:** Added `renovate.json` for image digest updates and `.gitattributes` LF normalization.

### Changed
- **Internal DMZ Enforcement:** Marked `stratum_dmz` with `internal: true` and `enable_ipv6: false`.
- **Pinned Image Versioning:** Replaced `:latest` defaults across `dmz/`, `gateway/`, and `database/` with pinned versions parameterized in `.env.example` (`alpine:3.21`, `nginx:1.28-alpine`, `postgres:16-alpine`, `mongo:8.0`, `cloudflare/cloudflared:2026.2.0`, `jc21/nginx-proxy-manager:2.12.3`).

### Security
- Enforced `password_encryption=scram-sha-256` and SCRAM-SHA-256 `POSTGRES_INITDB_ARGS` in PostgreSQL.
- Transitioned security standard from "Zero Host Ports" to **"Zero Public Ports"** (`0.0.0.0` strictly prohibited).

---

## [1.2.0] - 2026-10-24

### Added
- Multi-engine persistence database tier supporting PostgreSQL 16 and MongoDB 7.0 with single-node ReplicaSet (`rs0`) automated initialization.
- Layer 4 TCP Stream Boundary Proxy (`stratum-database-nginx`) for isolated internal streaming.
- Architecture Decision Records (ADRs) in `docs/adr/`.
- Automated GitHub Actions workflow to validate Compose specifications.
- Apache-2.0 licensing.

### Changed
- Replaced direct DMZ attachments with isolated internal bridge networks (`internal: true`).
- Hardened container configurations with CIS Docker Benchmark mount options (`nosuid`, `nodev`, `noexec`).

### Security
- Enforced zero public host port publishing across all tiers.
- Dropped unnecessary Linux capabilities (`cap_drop: ALL`) across all daemon containers.
