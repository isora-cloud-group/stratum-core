# ADR-0007: Transition from "Zero Host Ports" to "Zero Public Ports" (`0.0.0.0` Prohibited)

* **Status:** Accepted *(Supersedes the absolute localhost ban in [ADR-0004](0004-authenticated-tunnel-ingress.md))*
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-11
* **Technical Domain:** Host Interface Exposure, Operational Access & Security Auditing

---

## 1. Context and Problem Statement

[ADR-0004](0004-authenticated-tunnel-ingress.md) originally summarized its operational goal as "Zero Host Ports" (zero ports on `0.0.0.0` or `127.0.0.1`). In production operations under [ADR-0006](0006-org-bays-and-central-npm.md):
1. Central Nginx Proxy Manager (`stratum-gateway-npm`) exposes its web administration UI on container port `81` so operators can configure Cloudflare-backed proxy hosts toward organization routers.
2. Operators legitimately access `:81` via SSH loopback forwarding (`127.0.0.1`) or Tailscale private CGNAT mesh (`100.64.0.0/10`), never via public interfaces (`0.0.0.0`).
3. Developers testing Tier 3 workloads locally under `--profile test` require an ephemeral loopback HTTP endpoint on `127.0.0.1`.

---

## 2. Decision Outcome

We standardize documentation, CLI validation (`stratum doctor`), and CI policy on **"Zero Public Ports"** (prohibiting `0.0.0.0` / `::` / public host NICs):

* **Hard Prohibition (`0.0.0.0` / `::`):** No container in any Stratum repository or profile may bind host ports on `0.0.0.0`, `::`, or any public host interface.
* **Strict Auditable Exceptions (Enforced by `validate_specs.py` and `stratum doctor`):**
  1. **Central NPM Admin Panel (`stratum-core/gateway/`):** Bound via `${NPM_ADMIN_BIND:-127.0.0.1}:${NPM_ADMIN_PORT:-81}:81`. Because Docker Engine skips userland host port forwarding when a container is attached solely to `internal: true` networks, `stratum-gateway-npm` joins a dedicated minimal admin bridge (`stratum_npm_admin_local`, `10.201.0.208/28`, `enable_icc=false`, `enable_ip_masquerade=false`, guarded by `STRATUM-NPM-ADMIN` default-`DROP` iptables chain). `stratum doctor` enforces that `NPM_ADMIN_BIND` resolves strictly within loopback (`127.0.0.0/8` / `::1`) or Tailscale CGNAT (`100.64.0.0/10`) and fails immediately on any other address.
  2. **Workload `--profile test` Mode:** May publish application port(s) **strictly** on loopback (`127.0.0.1:${APP_TEST_PORT:-8080}:...`). If `APP_TEST_BIND` is overridden away from loopback, `stratum doctor` emits a security warning/error.

---

## 3. Security Warning & Consequences

* **DMZ Isolation of NPM Admin (`:81`):** Even though `stratum-gateway-npm` attaches to `stratum_dmz` and org bays `stratum_<org>_ingress`, organizational routers inside `stratum_dmz` only open ports `80`/`5432`/`27017` and workloads never attach to `stratum_dmz` or bays. Operators must still enforce strong unique admin credentials/MFA on NPM `:81`, because compromise of NPM grants L7 visibility into every connected organization's ingress path (ADR-0006).
* **Kernel Validation Requirement:** The interaction between host-published `:81` (`stratum_npm_admin_local`) and Docker Engine port-forwarding alongside multiple `internal: true` networks depends on the host Linux kernel/Docker Engine version and must be verified on the target Linux host prior to production cutover (ADR-0008). If unnecessary under the target Docker Engine release, `stratum_npm_admin_local` can be removed without affecting `stratum_dmz` or org bays.
