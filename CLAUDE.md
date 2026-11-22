# CLAUDE.md — Stratum-Core Guidelines & Architecture Directives

> **«Aislamiento por diseño, no por disciplina»** — *(“Isolation by design, not by discipline”)*

## Repository Overview
`stratum-core` is the Tier 1 platform and infrastructure-as-code foundation for the **Stratum Sovereign Multi-Tenant Architecture**. It enforces strict isolation between organizations sharing a single Docker host, eliminating port collisions and confining the data tier.

## Core Architectural Rules (Strict Invariants)
1. **Zero Public Ports:** No service in `stratum-core` may publish ports to `0.0.0.0`, `::`, or public interfaces. Controlled exceptions (audited by `stratum doctor`) exist strictly for `NPM_ADMIN_BIND` (`127.0.0.1`, `::1`, or Tailscale `100.64.0.0/10`, or eliminated via `gateway/docker-compose.tunnel-admin.yml`) under `--profile unique-org`.
2. **Kernel Network Namespaces & Firewall Isolation (`DOCKER-USER`):**
   - `stratum_dmz`, `stratum_database_internal` (`blind`), `stratum_gateway_internal`, and `stratum_applications` MUST enforce `internal: true` strictly in their owning compose definition (never alongside `external: true`).
   - `stratum_egress` (`cloudflared` only) and optional `stratum_outbound` (justified web workloads only) enforce `enable_icc: "false"` and `scripts/stratum-firewall.sh` (`DOCKER-USER`).
3. **Explicit Compose Profiles & Five Scenarios:** Every scenario-specific service declares `profiles:`. `gateway/` activates `cloudflared` and `npm` solely under `--profile unique-org`, and `applications/` activates `stratum-apps-gatekeeper` + `stratum_applications` under `--profile unique-org` (multi-org uses direct per-org tunnels in `stratum-org`).
4. **L4 Boundary Client:** Databases (`postgres:16-alpine` with `scram-sha-256`, `mongo:8.0`) are never attached to `stratum_dmz` or `stratum_applications`. Access is mediated solely by `stratum-database-nginx` (`stratum-database-core` alias in DMZ). Sovereign caches across the suite use `valkey/valkey:8.1-alpine` (BSD-3-Clause) with ACL hardening (ADR-0005).
5. **Container Hardening Baseline:**
   - `read_only: true` on root filesystem where supported (with volatile paths on `tmpfs`).
   - `cap_drop: - ALL`, `security_opt: - no-new-privileges:true`, cgroups v2 bounds, pinned image versions via env vars (no `:latest`).

## Subsystems
- **`scripts/`**: `init-core-networks.sh` (`stratum_egress` / `stratum_outbound`), `stratum-firewall.sh` (`DOCKER-USER` + systemd), and `verify-isolation.sh`.
- **`dmz/`**: Defines the blind perimeter bridge `stratum_dmz` (`internal: true`) and `stratum-dmz-anchor`.
- **`database/`**: Persistence engines (`postgres:16-alpine`, `mongo:8.0`) and Nginx L4 TCP stream reverse proxy (`stratum-database-nginx`).
- **`gateway/`**: `--profile unique-org` edge stack: `cloudflared` (`stratum_egress` + `gateway_internal`) and `npm` (`gateway_internal` + `stratum_dmz` + `npm_admin_bind`).
- **`applications/`**: `--profile unique-org` applications boundary: dynamic `stratum-apps-gatekeeper` (`stratum_dmz` + `stratum_applications`).

## Development & Validation Commands
```bash
# Validate Docker Compose syntax across all tiers & profiles
cd dmz && docker compose --env-file .env.example config --quiet
cd ../database && docker compose --env-file .env.example config --quiet
cd ../gateway && docker compose --env-file .env.example --profile unique-org config --quiet
cd ../applications && docker compose --env-file .env.example --profile unique-org config --quiet
```

## Attribution & Legal
- **Author & Copyright:** Sandra Gabriela Puerto Torres / Isora Cloud Group
- **License:** Apache License, Version 2.0 (Apache-2.0)
