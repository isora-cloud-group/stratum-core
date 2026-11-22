# ADR-0006: Five-Scenario Explicit Profiles, `unique-org` Gatekeeper, and Kernel Network Confinement

* **Status:** Accepted *(Extends [ADR-0001](0001-topological-island-isolation.md) and [ADR-0002](0002-layer4-tcp-stream-proxy.md))*
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-11
* **Technical Domain:** Multi-Scenario Topology, Compose Governance & Kernel Firewall (`DOCKER-USER`)

---

## 1. Context and Problem Statement

Stratum originally targeted hosting providers running multiple client organizations (`stratum-org` islands). Two structural gaps emerged:
1. Single-organization deployments (one company running multiple applications on one server) do not need per-tenant `stratum-org` islands, yet placing applications directly inside `stratum_dmz` would expose NPM's admin surface (`:81`), database proxies, and shared bridges to compromised apps.
2. Docker Compose profiles are **additive**, and any service without `profiles:` starts unconditionally. Leaving main Tier 3 web services or scenario infrastructure unprofiled risked starting wrong stacks together.
3. Egress to the internet from `cloudflared` and shared NAT bridges required deterministic kernel-level enforcement (`DOCKER-USER`) rather than flat default bridges.

---

## 2. Decision Outcome

We formalize **five explicit Compose deployment scenarios** across all Tier 3 workloads (zero scenario-specific services without `profiles:`):

1. **`multi-org`:** Multiple sovereign client organizations; per-organization `cloudflared` (`stratum_egress` → `stratum_${TENANT_ORG}_ingress`) connects directly to the organization's `nginx-org-boundary` (eliminating shared NPM in multi-org setups), routing to `stratum_${TENANT_ORG}_internal` (`internal: true`) and reaching shared central databases via L4 proxy (`stratum-database-core`).
2. **`multi-org-dedicated`:** Same organization perimeter ingress, except the application provisions its own private `<app>_internal` (`internal: true`) network holding dedicated PostgreSQL/MongoDB/Valkey engines; only the web (and `push`) service attaches dual-homed to `stratum_${TENANT_ORG}_internal`.
3. **`unique-org`:** Single-organization profile inside `stratum-core/gateway/` (`docker compose --profile unique-org up -d`). Spawns `cloudflared` (`stratum_egress` + `gateway_internal`), `NPM` (`gateway_internal` + `stratum_dmz`), and a dual-homed hardened Nginx gatekeeper (`stratum-apps-gatekeeper`, `stratum_dmz` + `stratum_applications`).
4. **`unique-org-dedicated`:** Same `unique-org` ingress + gatekeeper, except the critical app isolates its own databases/Valkey inside `<app>_internal` (`internal: true`), attaching only the web container to `stratum_applications`.
5. **`standalone`:** Local development/staging without `stratum-core` or `stratum-org`; confined to local `<app>_internal`, with optional localhost-only port binding (`127.0.0.1`).

### Gatekeeper & Kernel Isolation Controls
* **Strict Whitelist Header Routing:** `stratum-apps-gatekeeper` (:8080) applies `allow ${STRATUM_DMZ_SUBNET}; deny all;` (returning `403 Forbidden` from `stratum_applications`) and accepts `X-Stratum-Upstream` **only** if matching `^app-([a-z0-9][a-z0-9-]{0,48})$`, with `X-Stratum-Port` restricted to allowlisted app ports (`80` default). NPM strips and overwrites both headers per vhost.
* **L4 Database Chaining (`unique-org`):** `stratum-apps-gatekeeper` preserves dual aliases `stratum-database-nginx` and `db-gateway` inside `stratum_applications` so standard drivers and MongoDB `rs0` work transparently across `stratum_applications` → `stratum-apps-gatekeeper` (`5432`/`27017`) → `stratum_dmz` → `stratum-database-core` → `blind` (`stratum_database_internal`).
* **Network Namespace + `DOCKER-USER` Confinement:** Every internal bridge is created with `internal: true` solely by its owning Compose project (never combined with `external: true`). `stratum_egress` (`enable_icc=false`, `cloudflared` only) and optional `stratum_outbound` (`enable_icc=false`, web workloads only when `--profile outbound` is justified) are governed by the idempotent `stratum-firewall.sh` script in Linux `DOCKER-USER`.

---

## 3. Consequences and Trade-offs

* **Shared Responsibility within `stratum_applications` / `stratum_<org>_internal`:** Because applications in standard `multi-org` or `unique-org` profiles share an internal segment to avoid fragile manual IPAM allocation, data separation relies on per-service database roles (`<org>_<service>`) and container hardening, while high-risk workloads use `*-dedicated` profiles.
* **Terminology Accuracy:** Network separation is implemented via Linux kernel network namespaces and `DOCKER-USER` firewall chains — not physical hardware separation.
