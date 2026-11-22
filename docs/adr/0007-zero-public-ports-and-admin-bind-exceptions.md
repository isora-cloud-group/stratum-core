# ADR-0007: Transition from "Zero Host Ports" to "Zero Public Ports" (`0.0.0.0` Prohibited)

* **Status:** Accepted *(Supersedes the absolute localhost ban in [ADR-0004](0004-authenticated-tunnel-ingress.md))*
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-11
* **Technical Domain:** Host Interface Exposure, Operational Access & Security Auditing

---

## 1. Context and Problem Statement

[ADR-0004](0004-authenticated-tunnel-ingress.md) originally summarized its operational goal as "Zero Host Ports" (zero ports on `0.0.0.0` or `127.0.0.1`). In real operations:
1. In `unique-org` mode, Nginx Proxy Manager (`NPM`) exposes its web administration UI on container port `81`, historically published on `127.0.0.1:81:81` in `gateway/docker-compose.yml`.
2. Operators managing `unique-org` legitimately access NPM via SSH port forwarding (`127.0.0.1`), Tailscale (`100.64.0.0/10` CGNAT private mesh), or through Cloudflare Access/WARP without any host port binding (`docker-compose.tunnel-admin.yml`).
3. Developers running the `standalone` profile without `stratum-core` require an ephemeral loopback test endpoint (`127.0.0.1`).

---

## 2. Decision Outcome

We replace the ambiguous phrase **"Zero Host Ports"** with **"Zero Public Ports"**:

* **Hard Prohibition (`0.0.0.0` / `::` / public interfaces):** No container in any Stratum repository or profile may publish a port on `0.0.0.0`, `::`, or any public NIC.
* **Strict Auditable Exceptions (Validated by `stratum doctor`):**
  1. **NPM Admin Panel (`unique-org` only):** Bound via `${NPM_ADMIN_BIND:-127.0.0.1}:${NPM_ADMIN_PORT:-81}:81`. Because Docker Engine ignores published host ports when a container attaches solely to `internal: true` networks, NPM additionally joins a dedicated isolated bridge (`stratum_npm_admin_local`, `enable_icc=false`, `enable_ip_masquerade=false`, firewalled via `STRATUM-NPM-ADMIN` `DROP` chain). `stratum doctor` enforces that `NPM_ADMIN_BIND` resolves strictly within `127.0.0.0/8`, `::1`, or Tailscale CGNAT `100.64.0.0/10` and audits `stratum_npm_admin_local`. Alternatively, operators may omit both host binding and `stratum_npm_admin_local` using `gateway/docker-compose.tunnel-admin.yml` behind Cloudflare Access/WARP.
  2. **`standalone` Development Profile:** May optionally bind `127.0.0.1:${APP_LOCAL_PORT}:${APP_PORT}` strictly on loopback.

---

## 3. Security Warning & Consequences

* **DMZ Reachability of NPM `:81`:** Inside `unique-org`, `NPM` shares `stratum_dmz` (`internal: true`) with `stratum-apps-gatekeeper` and `nginx-database`. Only hardened core boundary containers attach to `stratum_dmz`; application workloads live in `stratum_applications` and cannot initiate requests toward `NPM :81` (`allow ${STRATUM_DMZ_SUBNET}; deny all;` on gatekeeper `:8080`). Operators must still protect the NPM panel with strong credentials/MFA, because compromise of NPM exposes both `gateway_internal` and `stratum_dmz`.
