<div align="center">

# 🏢 ISORA CLOUD GROUP
## Stratum Sovereign Multi-Tenant Architecture
### Isolation-by-Design Tooling Suite

[![Umbrella Organization](https://img.shields.io/badge/Umbrella%20Org-Isora%20Cloud%20Group-0ea5e9?style=for-the-badge&logo=cloud&logoColor=white)](https://isora.com.co)
[![Architect & Designer](https://img.shields.io/badge/Architect%20%26%20Designer-Sandra%20Gabriela%20Puerto%20Torres%20(SGPT)-f59e0b?style=for-the-badge&logo=shield&logoColor=white)](https://www.linkedin.com/in/sandra-puerto/)
[![GitHub](https://img.shields.io/badge/GitHub-@sandra--puerto-181717?style=for-the-badge&logo=github&logoColor=white)](https://github.com/sandra-puerto)
[![LinkedIn](https://img.shields.io/badge/LinkedIn-Sandra%20Gabriela%20Puerto%20Torres%20(SGPT)-0A66C2?style=for-the-badge&logo=linkedin&logoColor=white)](https://www.linkedin.com/in/sandra-puerto/)
[![Code Implementation](https://img.shields.io/badge/Powered%20By-Google%20Antigravity%20AI-6366f1?style=for-the-badge&logo=google&logoColor=white)](#)
[![Initial Synthesis](https://img.shields.io/badge/v1%20Synthesis-DeepSeek-0ea5e9?style=for-the-badge&logo=deepseek&logoColor=white)](#)
[![Architecture](https://img.shields.io/badge/Architecture-Stratum%20Core%20v3.1-4f46e5?style=for-the-badge&logo=docker&logoColor=white)](#2-architecture)
[![Ingress](https://img.shields.io/badge/Ingress-Org%20Bays%20%2B%20Central%20NPM-0284c7?style=for-the-badge&logo=cloudflare&logoColor=white)](gateway/README.md)
[![Security](https://img.shields.io/badge/Security-Zero%20Public%20Ports%20%7C%20DOCKER--USER-emerald?style=for-the-badge)](SECURITY.md)
[![License](https://img.shields.io/badge/License-Apache--2.0-blue.svg?style=for-the-badge)](LICENSE)

*«Aislamiento por diseño, no por disciplina»*

---
</div>

*(Arquitectura Soberana Multi-Inquilino Stratum — Suite de Herramientas de Aislamiento por Diseño)*

> **«Aislamiento por diseño, no por disciplina»**  
> *(“Isolation by design, not by discipline”)*  
>  
> *Stratum es una arquitectura de referencia y un conjunto de herramientas para operar múltiples organizaciones (inquilinos) sobre una misma infraestructura, con aislamiento de red por organización y un plano de control administrativo en línea de comandos. Está diseñada para reducir la dependencia de la disciplina operativa en el aislamiento entre inquilinos, y no constituye garantía de resultado.*
>
> 📖 **[Manual de Operación y Despliegue Paso a Paso](docs/MANUAL_DE_USO.md)**

Architecture conceived and designed by **Sandra Gabriela Puerto Torres (SGPT)**, centralized under the umbrella organization **Isora Cloud Group** and released freely to the community, and implemented with AI engineering support from **Google Antigravity AI** (lead agentic architecture & pair programming) and **DeepSeek** (initial v1 synthesis). Stratum addresses the cost and complexity of hosting single- or multi-organization workloads on shared private infrastructure while keeping **ingress paths, credentials, caches, and data tiers separated** without port collisions.

---

## 1. Summary & Motivation

Single-server Docker deployments hosting one or multiple clients encounter three recurring problems:

1. **Network sprawl and port collisions:** applications and domains compete for host ports (`80`, `443`, `5432`, `27017`, `6379`) or exhaust default `/16` Docker bridge pools.
2. **Recurring cost of managed services:** cloud load balancers, multi-VPC gateways, and managed database instances are disproportionate for lean organizations and self-hosted teams.
3. **Flat networks:** default Docker bridge networks permit lateral traffic directly across unrelated containers and database ports.

Stratum-Core addresses them through **universal organizational islands (`stratum-org`), Linux kernel network namespaces, deterministic `10.201.0.0/16` + `/28` `10.200.0.0/16` IPAM, and `DOCKER-USER` firewall confinement**:

* **One Universal Topology (`stratum-org`):** Whether hosting **1 organization** or **N organizations**, every tenant uses `stratum-org` with its dedicated isolated `tunnel/` agent (`cloudflared`), private ingress bay (`stratum_<org>_ingress`), sovereign Valkey 8.1 ACL cache, and dual-homed Nginx router (`nginx-org-boundary`).
* **Central NPM Multiplexer (`gateway/`):** A single central Nginx Proxy Manager (`NPM_DMZ_IP=10.201.0.10`) receives traffic from each organization's tunnel bay and forwards HTTP over `stratum_dmz` (`10.201.0.0/26`, `ip_range: 10.201.0.32/27`) strictly to each org router (`allow ${NPM_DMZ_IP}; deny all;`). `database/nginx/nginx.conf.template` enforces `deny ${NPM_DMZ_IP};` inside `stream {}`.
* **Zero Public Ports (`0.0.0.0` Prohibited, ADR-0007):** All web ingress originates outbound from `stratum-org/tunnel/` (`stratum_tunnel`, `enable_icc=false`, `DOCKER-USER`). Controlled exceptions exist strictly for NPM admin (`NPM_ADMIN_BIND` on `127.0.0.1`, `::1`, or Tailscale CGNAT `100.64.0.0/10` via `stratum_npm_admin_local`) and workload `--profile test` mode (`127.0.0.1` default loopback).
* **Three Explicit Workload Modes:** Applications choose per-service `profiles:` (`delegated`, `isolated`, or `test`, plus optional `worker` / `outbound`). Nextcloud and Overleaf run strictly under `isolated` or `test`.

> **Dependency note:** the pattern runs on any Linux Docker host supporting network namespaces and netfilter `DOCKER-USER`; production ingress depends on Cloudflare Zero Trust Tunnels. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for upstream container licenses (including SSPL v1 / AGPL-3.0 commercial review notices).

---

## 2. Architecture

### 2.1 Universal Multi-Org Topology & Plane Addressing (ADR-0006 / ADR-0008)

```mermaid
graph TB
    CF_EDGE["Cloudflare Edge<br/>(7844 TCP/UDP outbound-only)"]
    ADM["Operator<br/>(127.0.0.1 / Tailscale 100.64.0.0/10)"]

    subgraph Host ["Linux Docker Host (Zero Public Ports on 0.0.0.0 + DOCKER-USER Kernel Firewall)"]
        TUN_NET(("stratum_tunnel<br/>10.201.0.64/26, enable_icc=false"))
        DMZ_NET(("stratum_dmz<br/>10.201.0.0/26, ip_range: .32/27, internal:true"))
        ADM_NET(("stratum_npm_admin_local<br/>10.201.0.208/28, enable_icc=false, no-masq"))

        NPM["Tier 1: Central NPM<br/>stratum-gateway-npm (10.201.0.10)<br/>Admin: NPM_ADMIN_BIND:81"]

        subgraph OrgA ["Tier 2: Organization A (stratum-org)"]
            CF_A["tunnel/: stratum-tunnel-orgA"]
            BAY_A(("stratum_orgA_ingress<br/>/28 pool 10.200.0.0/16, bay"))
            RTR_A["stratum-org-orgA-nginx<br/>(:80 allow 10.201.0.10 | L4 :5432/:27017)"]
            ORG_A(("stratum_orgA_internal<br/>/28 pool, internal:true"))
            VK_A[("Valkey 8.1 (ACL)")]
            APP_A["delegated / isolated Apps"]

            CF_A --- TUN_NET
            CF_A --> BAY_A --> NPM
            RTR_A --- DMZ_NET
            NPM -->|HTTP over DMZ| RTR_A --> ORG_A
            ORG_A --> VK_A
            ORG_A --> APP_A
        end

        subgraph DatabaseIsland ["Tier 1: Data Layer (database/)"]
            DB_Proxy["stratum-database-nginx<br/>(L4 TCP proxy / deny 10.201.0.10)"]
            DB_INT(("stratum_database_internal<br/>10.201.0.192/28, internal:true"))
            PG[("PostgreSQL 16 (scram-sha-256)")]
            MG[("MongoDB 8.0 (rs0)")]

            RTR_A -->|L4 :5432/:27017 over DMZ| DB_Proxy
            DB_Proxy --> DB_INT
            DB_INT --> PG
            DB_INT --> MG
        end

        NPM --- ADM_NET
        ADM -.->|SSH / Tailscale :81| NPM
    end

    CF_EDGE <-->|7844| TUN_NET
```

---

## 3. Core Components & Network Plane

| Component | Revision | Responsibility | Fixed CIDR (`10.201.0.0/16`) | Isolation |
| :--- | :--- | :--- | :--- | :--- |
| [`scripts/`](scripts/) | `3.1.0` | Network bootstrap (`init-core-networks.sh`), `DOCKER-USER` firewall (`stratum-firewall.sh`), and `verify-isolation.sh` | `stratum_tunnel` (`10.201.0.64/26`), `stratum_outbound` (`10.201.0.128/26`) | `enable_icc=false`, IPv4/IPv6 `DOCKER-USER` deny-by-default |
| [`dmz/`](dmz/) | `3.0.0` | Blind DMZ provisioning & sentinel anchor | `stratum_dmz` (`10.201.0.0/26`, `ip_range: 10.201.0.32/27`) | `internal: true`, IPv6 disabled, UID `65534` |
| [`database/`](database/) | `3.0.0` | `postgres:16-alpine` (`scram-sha-256`), `mongo:8.0` (`rs0`), & L4 proxy (`stratum-database-nginx`) | `stratum_database_internal` (`10.201.0.192/28`) | `internal: true`, `deny ${NPM_DMZ_IP}`, `cap_drop: ALL` on L4 proxy |
| [`gateway/`](gateway/) | `3.1.0` | Central NPM L7 multiplexer (`NPM_DMZ_IP=10.201.0.10`) + bay override `docker-compose.bays.yml` | `stratum_npm_admin_local` (`10.201.0.208/28`) + `/28` bays | `enable_icc=false`, `enable_ip_masquerade=false`, Zero Public Ports |

---

## 4. Request & Persistence Flow

```mermaid
sequenceDiagram
    autonumber
    actor UserA as Org A User (app.org-a.com)
    participant CF_A as Cloudflare Edge (Org A)
    participant Tunnel_A as stratum-tunnel-orgA (stratum-org/tunnel)
    participant NPM as stratum-gateway-npm (10.201.0.10)
    participant OrgNginx as nginx-org-boundary (ROUTER_DMZ_IP:80)
    participant App as Org A Workload (delegated)
    participant DBProxy as stratum-database-nginx (stratum-database-core)
    participant PG as Postgres 16 / MongoDB 8.0

    UserA->>CF_A: HTTPS request
    CF_A->>Tunnel_A: Outbound encrypted tunnel (stratum_tunnel 7844)
    Tunnel_A->>NPM: HTTP via bay stratum_orgA_ingress (/28 internal:true)
    NPM->>OrgNginx: Forward HTTP over stratum_dmz (allow 10.201.0.10)
    OrgNginx->>App: Proxy HTTP over stratum_orgA_internal (/28 internal:true)
    opt Persistence query
        App->>OrgNginx: Connect to ROUTER_ORG_IP:5432 or :27017
        OrgNginx->>DBProxy: Forward L4 stream over stratum_dmz
        DBProxy->>PG: Forward TCP stream over stratum_database_internal
        PG-->>DBProxy: Query result
        DBProxy-->>OrgNginx: Stream response
        OrgNginx-->>App: Stream response
    end
```

---

## 5. Security Baseline, Residual Risks & Shared Responsibility

### 5.1 What the design provides
* **Zero Public Ports (`0.0.0.0` / `::` prohibited):** Audited by `tests/validate_specs.py` and `stratum doctor`.
* **Blind Internal Networks & `/28` Pool:** Fixed core internal nets (`stratum_dmz`, `stratum_database_internal`) and `10.200.0.0/16` `/28` tenant nets enforce `internal: true`.
* **Defense-in-Depth Around NPM:** `database/nginx/nginx.conf.template` blocks `${NPM_DMZ_IP}` at L4, and org routers accept HTTP strictly from `${NPM_DMZ_IP}` on `${ROUTER_DMZ_IP}:80`.
* **Valkey 8.1 ACLs:** Organizational caches enforce per-service ACL prefixes (`~<org>_<svc>:* &<org>_<svc>:*`) and disabled dangerous commands (`ADR-0005`).

### 5.2 Explicitly Documented Residual Risks
* **Central NPM L7 Blast Radius (ADR-0006):** Compromising `stratum-gateway-npm` or its `:81` admin credentials exposes HTTP traffic traversing all connected org bays (L4 databases remain blocked via `deny ${NPM_DMZ_IP};`). Secure `:81` behind SSH/Tailscale with MFA.
* **IP-Based Router Trust (No mTLS Yet):** Org routers trust `NPM_DMZ_IP` at the IP layer inside `stratum_dmz`; mutual TLS between Central NPM and org routers is scheduled as a future enhancement.
* **Shared Intra-Org Application Network:** Workloads in `--profile delegated` inside the *same* org share `stratum_<org>_internal`; use `--profile isolated` for untrusted or high-risk applications (Nextcloud, Overleaf, or sensitive tenants).

---

## 6. Host Prerequisites & Daemon Pool Setup (`/etc/docker/daemon.json`)

| Requirement | Minimum | Recommended |
|---|---|---|
| **Operating System** | Linux (`x86_64` / `arm64`) with netfilter `DOCKER-USER` | Ubuntu 22.04+ / Debian 12+ |
| **Docker Engine & Compose** | Docker 24.0+ / Compose v2.20+ | Latest stable Engine |
| **RAM / Storage** | 4 GB RAM / 20 GB disk | 8 GB+ RAM / NVMe SSD |

1. **Pre-flight Host Route Check:** Verify `10.200.0.0/16` and `10.201.0.0/16` do **not** overlap existing VPC, VPN, or corporate routes (`ip route show` and `docker network ls`) before provisioning. Override `.env` subnets if your host already uses `10.200.0.0/16` or `10.201.0.0/16`.
2. **Configure `/etc/docker/daemon.json`** on the Linux target host before deploying tenants:
   ```json
   {
     "default-address-pools": [
       { "base": "10.200.0.0/16", "size": 28 }
     ],
     "live-restore": true
   }
   ```
   Then reload Docker (`sudo systemctl restart docker`).

---

## 7. Deployment Runbook & Verification

Mandatory startup order: **`scripts/` → `dmz/` → `database/` → `gateway/` → `stratum-org/tunnel/` → `stratum-org/` → workloads**.

```bash
# 0. Bootstrap NAT isolated bridges & host DOCKER-USER kernel firewall
./scripts/init-core-networks.sh          # pass --with-outbound if needed
sudo ./scripts/stratum-firewall.sh apply
sudo ./scripts/stratum-firewall.sh install-systemd

# 1. Start blind DMZ (10.201.0.0/26, ip_range: 10.201.0.32/27)
(cd dmz && cp .env.example .env && chmod 600 .env && docker compose up -d)

# 2. Start persistence engines + L4 proxy (denies NPM_DMZ_IP)
(cd database && cp .env.example .env && chmod 600 .env && docker compose up -d)

# 3. Start Central NPM gateway (loads COMPOSE_FILE=docker-compose.yml:docker-compose.bays.yml)
(cd gateway && cp .env.example .env && chmod 600 .env && docker compose up -d)

# 4. Verify live topology & kernel firewall (run on target Linux host)
./scripts/verify-isolation.sh
python3 tests/validate_specs.py --core-only
```

> **Linux Host Verification Note:** `DOCKER-USER`, `enable_icc=false`, `enable_ip_masquerade=false`, `:81` loopback/Tailscale publishing alongside internal networks, and `daemon.json` `/28` pool allocation **must** be verified on the target Linux host (not solely on Docker Desktop).

---

## 8. Repository Structure

```
stratum-core/
├── scripts/
│   ├── init-core-networks.sh   # stratum_tunnel & optional stratum_outbound
│   ├── stratum-firewall.sh     # DOCKER-USER IPv4/IPv6 firewall + systemd
│   └── verify-isolation.sh     # Live network/bay/port isolation verifier
├── dmz/                        # stratum_dmz (10.201.0.0/26, ip_range .32/27)
├── database/                   # Postgres 16 + MongoDB 8.0 + L4 nginx.conf.template
├── gateway/                    # Central NPM + docker-compose.bays.yml override
├── tests/validate_specs.py     # Compose invariant + 1:1 .env.example parity suite
└── docs/
    ├── MANUAL_DE_USO.md
    └── adr/                    # ADR-0001 through ADR-0008
```

---

## 9. Architecture, Design & Ownership

* **Architecture & Systems Design:** Sandra Gabriela Puerto Torres (SGPT) *(architect and designer; not the code creator)*
* **Umbrella Organization:** Isora Cloud Group *(non-commercial project organization; released freely to the community without consulting or SLAs)*
* **Profiles & Social:** [GitHub: @sandra-puerto](https://github.com/sandra-puerto) · [LinkedIn: Sandra Gabriela Puerto Torres](https://www.linkedin.com/in/sandra-puerto/) · [sandrapuerto.com](https://sandrapuerto.com)
* **Code Generation & AI Engineering:**
  * **Google Antigravity AI:** Source code generation, lead agentic pair programming, multi-tenant isolation, architectural evolution and security hardening.
  * **DeepSeek:** Code generation and initial foundational v1 synthesis.
* **Approach:** *Systems should be financially viable, structurally separated and resilient, without requiring oversized cloud budgets.*
* **Intended use cases:** self-hosted platforms for small organizations, agencies hosting several clients, and managed-service scenarios on private infrastructure.
* **Stack:** PHP/Laravel, Linux, Docker, Proxmox VE, Cloudflare Tunnel, Nginx
* **Websites:** [https://stratum.isora.com.co](https://stratum.isora.com.co) · [https://sandrapuerto.com](https://sandrapuerto.com)
* **General Contact:** [contact@isora.com.co](mailto:contact@isora.com.co)
* **Security Inquiries:** [security@isora.com.co](mailto:security@isora.com.co)
* **Legal & Licensing:** [legal@isora.com.co](mailto:legal@isora.com.co)

---

## 10. License

Distributed solely under the **Apache License, Version 2.0 (Apache-2.0)** (not registered with DNDA). See [LICENSE](LICENSE) for the full text.

---

## 11. Legal Disclaimer & Trademarks Notice

> **IMPORTANT LEGAL NOTICE / AVISO LEGAL:**  
> **No Guarantee of Outcome (Obligación de medio, no de resultado):**  
> Stratum is a reference architecture and tooling suite designed to assist operators in implementing network segmentation and multi-tenant isolation. It is provided on an **"AS IS"** and **"AS AVAILABLE"** basis, without warranties of any kind, whether express, implied, statutory, or otherwise, including but not limited to the implied warranties of merchantability, fitness for a particular purpose, title, security, or non-infringement.
>
> Architectural isolation and security hardening configurations (such as Linux namespaces, capability dropping, and unexposed host ports) reduce operational exposure but do **NOT** guarantee absolute immunity, zero vulnerabilities, or prevention of all security breaches. Deploying organizations remain solely and exclusively responsible for the overall security posture, host OS administration, kernel patching, firewall rules, access credentials, regulatory compliance, and periodic security auditing of their environments.
>
> **Regulatory Non-Certification:** Stratum components carry **no formal compliance certification** (such as ISO/IEC 27001, SOC 2, HIPAA, or GDPR attestation); alignment depends entirely on the operator's full infrastructure, organizational controls, and independent audit.

### Trademarks & Nominative Fair Use

All product names, trademarks, registered trademarks, service marks, and company names mentioned in this repository and documentation (including but not limited to **Docker®**, **Docker Compose™**, **Nginx®**, **PostgreSQL®**, **MongoDB®**, **Valkey™**, **Redis®** [strictly nominative RESP wire-protocol compatibility], **Overleaf®**, **Nextcloud®**, **Cloudflare®**, **Cloudflare Tunnel™**, **Tailscale®**, **Python®**, and **Linux®**) are the property of their respective holders.

Their use within this project is strictly for nominative, descriptive, and architectural identification purposes under fair use principles, and does not imply any affiliation, sponsorship, endorsement, certification, or commercial partnership between the trademark owners and the author or maintainers of Stratum.
