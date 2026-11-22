# Changelog — Stratum-Core

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [3.0.0] - 2026-11-22

### Added
- **Architectural Design & New ADRs:** Added [DISEÑO-UNIQUE-ORG.md](DISEÑO-UNIQUE-ORG.md), `ADR-0005` (Valkey BSD-3-Clause migration & ACL), `ADR-0006` (Five-scenario explicit Compose profiles & `unique-org` gatekeeper), `ADR-0007` (Zero Public Ports policy & controlled admin exceptions), and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
- **Mono-Organization (`unique-org`) Profile in `gateway/`:** Added `cloudflared`, configurable `NPM` (`NPM_ADMIN_BIND`/`NPM_ADMIN_PORT` + `docker-compose.tunnel-admin.yml`), `http_top.conf` header-injection guard, and dynamic `stratum-apps-gatekeeper` (`allow ${STRATUM_DMZ_SUBNET}; deny all;` + strict `^app-[a-z0-9-]+$` upstream whitelist + allowlisted `X-Stratum-Port` + L4 DB forwarding).
- **Kernel Firewall & Network Bootstrap (`scripts/`):** Added idempotent `scripts/init-core-networks.sh` (`stratum_egress` & optional `stratum_outbound` with `enable_icc=false`), `scripts/stratum-firewall.sh` (`DOCKER-USER` IPv4/IPv6 chains + `systemd` persistence), and `scripts/verify-isolation.sh`.
- **Supply Chain Automation:** Added `renovate.json` for image digest updates and `.gitattributes` LF normalization.

### Changed
- **Internal DMZ Enforcement:** Marked `stratum_dmz` with `internal: true` and `enable_ipv6: false`.
- **Explicit Gateway Profiling:** All `gateway/` services now require `--profile unique-org`; multi-org deployments route sovereign tunnels directly inside each `stratum-org` instance (`stratum_<org>_ingress`).
- **Pinned Image Versioning:** Replaced `:latest` defaults across `dmz/`, `gateway/`, and `database/` with pinned versions parameterized in `.env.example` (`alpine:3.21`, `nginx:1.28-alpine`, `postgres:16-alpine`, `mongo:8.0`, `cloudflare/cloudflared:2026.2.0`, `jc21/nginx-proxy-manager:2.12.3`).
- **CI Workflow Hardening:** Updated `.github/workflows/ci.yml` fixing actionlint YAML errors and adding `actionlint`, `gitleaks`, `trivy` image scans, and live `stratum-apps-gatekeeper` whitelist/403 smoke tests.

### Security
- Enforced `password_encryption=scram-sha-256` and SCRAM-SHA-256 `POSTGRES_INITDB_ARGS` in PostgreSQL.
- Transitioned security standard from "Zero Host Ports" to **"Zero Public Ports"** (`0.0.0.0` strictly prohibited; `NPM_ADMIN_BIND` restricted to loopback or Tailscale CGNAT `100.64.0.0/10`, or omitted via tunnel override).
- Added Shared Responsibility Disclaimer and clarified Linux kernel network namespace + `DOCKER-USER` isolation boundaries.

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
