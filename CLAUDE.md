# CLAUDE.md — Stratum-Core Guidelines & Architecture Directives

> **«Aislamiento por diseño, no por disciplina»** — *(“Isolation by design, not by discipline”)*

## Repository Overview
`stratum-core` is the Tier 1 platform and infrastructure-as-code foundation for the **Stratum Sovereign Multi-Tenant Architecture**. It enforces strict isolation between organizations sharing a single Docker host, eliminating port collisions and confining the data tier.

## Core Architectural Rules (Strict Invariants)
1. **Zero Host Ports:** No service in `stratum-core` may publish ports to physical host interfaces (`ports: - "80:80"` is strictly forbidden). All inbound ingress arrives via Cloudflare Tunnels.
2. **Blind Data Network:** The network `stratum_database_internal` must always retain `internal: true` (no external default route / zero egress).
3. **L4 Boundary Client:** Databases (PostgreSQL 16, MongoDB 7.0) are never directly attached to `stratum_dmz`. Tenant access is mediated solely by the L4 TCP stream proxy `stratum-database-nginx`.
4. **Container Hardening Baseline:**
   - `read_only: true` on root filesystem where feasible (with volatile directories mounted on `tmpfs`).
   - `cap_drop: - ALL` to strip unnecessary Linux capabilities.
   - `security_opt: - no-new-privileges:true` on all daemon containers.
   - Minimal UID execution (non-root wherever possible, e.g., UID 65534 for `stratum-dmz-anchor`).

## Subsystems
- **`dmz/`**: Defines the shared perimeter bridge `stratum_dmz` and the anchor container `stratum-dmz-anchor`.
- **`database/`**: Persistence engines and Nginx L4 TCP stream reverse proxy.
- **`gateway/`**: Ingress termination and Cloudflare Tunnel routing.

## Development & Validation Commands
```bash
# Validate Docker Compose syntax across all tiers
docker compose -f dmz/docker-compose.yml config
docker compose -f database/docker-compose.yml config
docker compose -f gateway/docker-compose.yml config

# Check data network blind isolation
docker network inspect stratum_database_internal --format '{{.Internal}}' # Must return true
```

## Attribution & Legal
- **Author & Copyright:** Sandra Gabriela Puerto Torres / Isora Cloud Group
- **License:** Apache License, Version 2.0 (Apache-2.0)
