# Architecture Decision Records (ADRs) — Stratum

This directory documents the key architectural and design decisions governing **Stratum Sovereign Multi-Tenant Architecture**.

Each record captures context, evaluated alternatives, decision rationale, and operational consequences using the standard Nygard/MADR format.

---

## Index of Architecture Decision Records

| ADR | Title | Status | Date | Decision Summary |
| :---: | :--- | :---: | :---: | :--- |
| **[ADR-0001](0001-topological-island-isolation.md)** | Topological Island Isolation instead of Shared Host Bridge | **Accepted** | 2026-10 | Enforce tenant network boundaries via isolated Docker networks (`internal: true`) and dual-homed boundary proxies rather than flat bridges. |
| **[ADR-0002](0002-layer4-tcp-stream-proxy.md)** | Layer 4 TCP Stream Proxy for Shared Persistence | **Accepted** | 2026-10 | Terminate database queries through a non-inspecting Layer 4 TCP proxy (`stream {}`), keeping persistence engines unexposed. |
| **[ADR-0003](0003-sovereign-local-redis-bus.md)** | Sovereign Local Redis per Tenant instead of Centralized Redis | **Superseded by ADR-0005** | 2026-10 | Original decision establishing dedicated per-tenant in-memory instances, memory ceilings, read-only rootfs, and disabled admin commands. |
| **[ADR-0004](0004-authenticated-tunnel-ingress.md)** | Authenticated Edge Tunnels with Zero Host Port Exposure | **Amended by ADR-0006/0007** | 2026-10 | Route inbound traffic through authenticated outbound Cloudflare Zero Trust Tunnels without public (`0.0.0.0`) ports. |
| **[ADR-0005](0005-valkey-in-memory-cache-acl.md)** | Migration from Redis to Sovereign Valkey 8.1 (BSD-3-Clause) with ACL Hardening | **Accepted** | 2026-11 | Migrate all cache/queue containers to `valkey/valkey:8.1-alpine`, running as UID `999:1000` with strict prefix `--aclfile` isolation and `-@all +ping` healthchecks. |
| **[ADR-0006](0006-org-bays-and-central-npm.md)** | Universal `stratum-org` Organizational Unit, Per-Org Tunnel Bays & Central NPM Multiplexer | **Accepted** | 2026-11 | Unify single-org and multi-org on `stratum-org`, separate `tunnel/` bays connected via Central NPM (`stratum-core/gateway/`), enforce `deny ${NPM_DMZ_IP}` on L4 proxy, and standardize 3 workload modes (`delegated`, `isolated`, `test`). |
| **[ADR-0007](0007-zero-public-ports-and-admin-bind-exceptions.md)** | Transition from "Zero Host Ports" to "Zero Public Ports" (`0.0.0.0` Prohibited) | **Accepted** | 2026-11 | Codify Zero Public Ports (`0.0.0.0` forbidden) and auditable local/Tailscale exception for Central NPM `:81` and loopback `--profile test`. |
| **[ADR-0008](0008-deterministic-addressing-and-subnet-pool.md)** | Deterministic Fixed Infrastructure Subnets (`10.201.0.0/16`) & Automated `/28` Pool (`10.200.0.0/16`) | **Accepted** | 2026-11 | Split `10.201.0.0/16` fixed core subnets (`ip_range` separated in DMZ) from `10.200.0.0/16` `/28` Docker `default-address-pools` with host route pre-flight verification. |
