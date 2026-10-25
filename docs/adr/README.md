# Architecture Decision Records (ADRs) — Stratum

This directory documents the key architectural and design decisions governing **Stratum Sovereign Multi-Tenant Architecture**.

Each record captures context, evaluated alternatives, decision rationale, and operational consequences using the standard Nygard/MADR format.

---

## 📑 Index of Architecture Decision Records

| ADR | Title | Status | Date | Decision Summary |
| :---: | :--- | :---: | :---: | :--- |
| **[ADR-0001](0001-topological-island-isolation.md)** | Topological Island Isolation instead of Shared Host Bridge | **Accepted** | 2026-10 | Enforce multi-tenancy boundaries via isolated Docker networks (`internal: true`) rather than ad-hoc ACLs. |
| **[ADR-0002](0002-layer4-tcp-stream-proxy.md)** | Layer 4 TCP Stream Proxy for Shared Persistence | **Accepted** | 2026-10 | Terminate database queries through a non-inspecting Layer 4 TCP proxy (`stream {}`), keeping engines unexposed. |
| **[ADR-0003](0003-sovereign-local-redis-bus.md)** | Sovereign Local Redis per Tenant instead of Centralized Redis | **Accepted** | 2026-10 | Deploy dedicated Redis containers per organization island to eliminate cross-tenant cache contamination and key leakage. |
| **[ADR-0004](0004-authenticated-tunnel-ingress.md)** | Authenticated Edge Tunnels with Zero Host Port Exposure | **Accepted** | 2026-10 | Route all ingress through outbound Cloudflare Zero Trust Tunnels, eliminating public host port bindings (`0.0.0.0`). |
