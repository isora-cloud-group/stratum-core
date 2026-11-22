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
| **[ADR-0004](0004-authenticated-tunnel-ingress.md)** | Authenticated Edge Tunnels with Zero Host Port Exposure | **Amended by ADR-0006/0007** | 2026-10 | Route inbound traffic through authenticated outbound Cloudflare Zero Trust Tunnels with zero public (`0.0.0.0`) ports. |
| **[ADR-0005](0005-valkey-in-memory-cache-acl.md)** | Migration from Redis to Sovereign Valkey (BSD-3-Clause) with ACL Hardening | **Accepted** | 2026-11 | Migrate all cache/queue containers to `valkey/valkey:8.1-alpine`, running as UID `999:1000` with `--aclfile` command restrictions. |
| **[ADR-0006](0006-five-scenarios-and-unique-org-gatekeeper.md)** | Five-Scenario Explicit Profiles, `unique-org` Gatekeeper, and Kernel Confinement | **Accepted** | 2026-11 | Standardize 5 explicit Compose profiles (`multi-org`, `multi-org-dedicated`, `unique-org`, `unique-org-dedicated`, `standalone`), dynamic gatekeeper, and `DOCKER-USER` firewalling. |
| **[ADR-0007](0007-zero-public-ports-and-admin-bind-exceptions.md)** | Transition from "Zero Host Ports" to "Zero Public Ports" (`0.0.0.0` Prohibited) | **Accepted** | 2026-11 | Codify Zero Public Ports (`0.0.0.0` forbidden) and auditable local/Tailscale/tunnel exceptions for NPM admin and `standalone`. |
