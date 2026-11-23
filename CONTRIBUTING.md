# Contributing to Stratum-Core

Contributions to **Stratum-Core** are welcomed. This repository defines the foundational topology, isolation boundaries, and security hardening baselines for the Stratum platform.

---

## 1. Architectural Invariants

Every contribution must maintain the following architectural principles established by **Sandra Gabriela Puerto Torres**:

1. **Isolation by Design:** Segmentation is enforced via Linux network namespaces (`internal: true` bridges, `enable_icc: "false"` egress bridges) and kernel `DOCKER-USER` firewall chains (`scripts/stratum-firewall.sh`).
2. **Single Responsibility per Component:**
   * `dmz/`: Provisions `stratum_dmz` (`10.201.0.0/26`, `ip_range: 10.201.0.32/27`, `internal: true`) via `stratum-dmz-anchor`. No business services.
   * `gateway/`: Runs the Central NPM L7 multiplexer (`stratum-gateway-npm` at `NPM_DMZ_IP=10.201.0.10`), connecting `stratum_dmz`, `stratum_npm_admin_local`, and per-org bays `stratum_<org>_ingress` (`docker-compose.bays.yml`). No `cloudflared` runs inside `stratum-core`.
   * `database/`: Manages `postgres:16-alpine` (`scram-sha-256`) and `mongo:8.0` (`rs0`) inside `stratum_database_internal` (`10.201.0.192/28`, `internal: true`) behind `nginx-database` (`deny ${NPM_DMZ_IP};`).
3. **Hardening Baseline:**
   * `read_only: true` on container root filesystems wherever technically feasible.
   * `cap_drop: [ALL]` with minimal, explicit capability additions (`cap_add`).
   * `no-new-privileges: true` on all services.
   * `tmpfs` mounts for temporary and volatile runtime storage.
   * **Zero Public Ports:** `0.0.0.0` / `::` bindings strictly prohibited (`NPM_ADMIN_BIND` restricted to loopback/Tailscale `100.64.0.0/10`; `--profile test` mode restricted to `127.0.0.1` only).
   * Pinned major image versions parameterized in `.env.example` (no `:latest`) with 1:1 `.env.example` <-> `docker-compose*.yml` variable parity enforced by `tests/validate_specs.py`. Cache tier uses **Valkey 8.1** (`valkey/valkey:8.1-alpine`, BSD-3-Clause).

---

## 2. Contribution Workflow

1. **Fork the Repository:** Create a fork on GitHub.
2. **Create a Topic Branch:**
   ```bash
   git checkout -b feat/component-improvement
   ```
3. **Validate Compose Specifications & Parity:**
   Ensure your Compose files and `.env.example` pass both Docker Compose and the Stratum invariant validator:
   ```bash
   python3 tests/validate_specs.py --core-only
   (cd gateway && docker compose --env-file .env.example -f docker-compose.yml -f docker-compose.bays.yml config --quiet)
   ```
4. **Documentation Sync:**
   If a change impacts network subnets, environment variables, or service behavior, update the corresponding `README.md`, `CLAUDE.md`, and Document Control table.
5. **Commit Conventions:** Use concise, imperative Conventional Commits:
   * `feat(gateway): update npm healthcheck start period`
   * `fix(database): pin mongo version to 7.0 series`
   * `docs(dmz): clarify anchor container lifecycle`
6. **Submit a Pull Request:** Submit your PR against `main` with detailed justification and validation steps.

---

## 3. Security Considerations

Do not submit pull requests that relax hardening baselines (`cap_drop`, `read_only`, `tmpfs`, `no-new-privileges`, or `deny ${NPM_DMZ_IP};`) without explicit technical justification and CVE mitigation analysis.

For security vulnerability disclosures, refer to [SECURITY.md](SECURITY.md).
