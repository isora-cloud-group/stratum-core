# Security Policy

**Repository:** `stratum-core`  
**Security Operations:** security@isora.com.co  
**General Contact:** contact@isora.com.co  
**Revision:** 3.1.0  
**Status:** Production  

---

## 1. Supported Versions

Security updates are provided for the following active revisions:

| Component | Supported Revision | Status |
|---|---|---|
| `dmz` | 3.0.x | :white_check_mark: Active / Supported |
| `gateway` (Central NPM Multiplexer) | 3.1.x | :white_check_mark: Active / Supported |
| `database` | 3.0.x | :white_check_mark: Active / Supported |
| Platform Baseline | 3.1.x | :white_check_mark: Supported |
| Older releases (`unique-org` / `applications/`) | < 3.1 | :x: Retired / Unsupported |

The current revision of each component is declared in the header and Document Control table of its respective `docker-compose.yml` and `README.md`. Consumers are expected to track the current revisions of the repository.

---

## 2. Reporting a Vulnerability

**Do not report security vulnerabilities through public GitHub issues, discussions, or any other public channel.**

To report a vulnerability, send an email to:

> **security@isora.com.co**

Include the following information in the report:

1. **Type of vulnerability:** A short classification (e.g., privilege escalation, lateral movement, information disclosure, container escape, misconfiguration).
2. **Affected component:** Specify `dmz`, `gateway`, `database`, `scripts`, or the repository as a whole.
3. **Affected revision:** The revision number declared in the component's header, or the commit hash if the report concerns the repository directly.
4. **Description:** A precise description of the issue and the conditions under which it manifests.
5. **Reproduction steps:** A minimal, reproducible sequence of actions demonstrating the vulnerability.
6. **Impact assessment:** An evaluation of the potential consequences if left unaddressed.
7. **Suggested remediation:** Optional. Any proposed patch or mitigation.

If the report contains sensitive information, encrypt the communication or arrange a secure channel via an initial unencrypted email containing no sensitive details.

---

## 3. Response Timeline

Stratum is released freely to the community without commercial support or binding SLAs. The following windows are voluntary, non-binding targets only:

| Stage | Target |
|---|---|
| Acknowledgment of receipt | Within 48 hours |
| Initial assessment and severity classification | Within 7 days |
| Remediation for critical issues | As soon as feasible |
| Remediation for high severity | Within 30 days |
| Remediation for medium severity | Within 90 days |
| Public disclosure | Coordinated with reporter post-release |

---

## 4. Disclosure Process

1. **Report received:** The reporter receives acknowledgment.
2. **Triage:** The issue is reproduced and classified.
3. **Remediation:** A fix is developed and validated in a staging environment.
4. **Release:** The fix is published as a new revision of the affected component.
5. **Advisory:** A public disclosure advisory is issued with credit to the reporter unless anonymity is requested.

---

## 5. Scope & Explicitly Documented Residual Risks

### 5.1 In scope

- Configuration errors in `docker-compose*.yml` files, profile enforcement (`delegated`, `isolated`, `test`, `outbound`, `worker`), or `.env.example` parity (`tests/validate_specs.py`).
- Multi-organization tenant isolation weaknesses, lateral movement vectors across Linux network namespaces, or `DOCKER-USER` kernel firewall bypasses (`scripts/stratum-firewall.sh`).
- Bypasses of Central NPM protection controls (`deny ${NPM_DMZ_IP};` in `database/nginx/nginx.conf.template` or org router `allow ${NPM_DMZ_IP}; deny all;` / `${ROUTER_DMZ_IP}:80` binding).
- Weaknesses in network topology allowing a container to reach a network or host interface it is not attached to (`0.0.0.0` / `::` exposure or `NPM_ADMIN_BIND` outside loopback/Tailscale `100.64.0.0/10`).
- Capability or permission configurations that exceed the minimum required by upstream images (`cap_drop`, `cap_add`, `no-new-privileges`).
- Hardcoded credentials or secrets in version-controlled configurations.
- Weaknesses in the Layer 4 boundary proxy under `database/nginx/`.

### 5.2 Out of scope & Explicitly Accepted Architectural Residual Risks

- Vulnerabilities in upstream container images (`postgres`, `mongo`, `valkey`, `nginx`, `alpine`, `cloudflared`, `jc21/nginx-proxy-manager`; note nominative compatibility references to Redis®). Report these upstream.
- Vulnerabilities in the Docker Engine or Docker Compose daemon.
- Vulnerabilities in Cloudflare infrastructure or edge protocols.
- **Residual Risk 1 — Central NPM L7 Blast Radius (ADR-0006):** By design, `stratum-gateway-npm` attaches to every active organization bay (`stratum_<org>_ingress`) and to `stratum_dmz`. A compromise of the NPM container or its `:81` admin credentials grants L7 HTTP visibility across connected organizations (though L4 access to `database/` is denied at `nginx-database` via `deny ${NPM_DMZ_IP};`). Mitigate with strong NPM authentication/MFA, loopback/Tailscale-only `:81` exposure, or separate per-host deployment where zero shared-proxy blast radius is mandated.
- **Residual Risk 2 — IP-Based Router Trust without Mutual TLS (ADR-0006):** Organization HTTP routers validate requests coming from `NPM_DMZ_IP` inside `internal: true` `stratum_dmz` using IP allowlisting (`allow ${NPM_DMZ_IP}; deny all;`). Compromise of `stratum_dmz` spoofing would bypass IP checks; **mTLS between Central NPM and `stratum-org` HTTP routers** is planned on the security roadmap.
- **Residual Risk 3 — Shared Intra-Org Application Network (`stratum_<org>_internal`):** Workloads deployed with `--profile delegated` inside the *same* organization share an internal bridge. Tenants running untrusted or high-risk code should deploy those workloads under `--profile isolated` (dedicated engines + private `<app>_internal`).
- Social engineering attacks, physical/root host compromise, or OS misconfigurations outside `scripts/stratum-firewall.sh`.

---

## 6. Safe Harbor

Security research conducted in good faith against a deployment of `stratum-core` is considered authorized. The maintainer will not pursue legal action against researchers who:

- Make a good-faith effort to avoid privacy violations, data destruction, and service interruption.
- Interact only with deployments they own, operate, or have explicit permission to test.
- Do not exploit a vulnerability beyond the minimum necessary to demonstrate its existence.
- Report the vulnerability promptly and privately in accordance with Section 2.
- Coordinate disclosure timelines prior to public release.

---

## 7. Security Best Practices for Operators

1. Restrict all `.env` and `users.acl` file permissions to `chmod 600`.
2. Never commit `.env` or credential files to version control (`.gitignore` enforced).
3. Configure `/etc/docker/daemon.json` with `10.200.0.0/16` (`size: 28`) and verify zero host route overlap with `10.200.0.0/16` / `10.201.0.0/16` prior to provisioning.
4. Protect Central NPM `:81` exclusively behind SSH loopback (`127.0.0.1`) or Tailscale CGNAT (`100.64.0.0/10`) with strong unique passwords and MFA.
5. Apply `scripts/stratum-firewall.sh apply` + `install-systemd`, and verify kernel isolation on the target Linux host (never exclusively on Docker Desktop).
6. Perform regular backups of stateful database volumes prior to pulling pinned image updates.
7. Rotate Cloudflare Tunnel tokens, PostgreSQL roles, MongoDB users, and Valkey ACL secrets periodically (`stratum db rotate-password`).

---

## 8. Document Control

| Field | Value |
|---|---|
| Repository | `stratum-core` |
| Contact | security@isora.com.co (General: contact@isora.com.co) |
| Revision | 3.1.0 |
| Status | Production |
| Classification | Public Security Policy |
