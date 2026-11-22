<div align="center">

# 🏢 ISORA CLOUD GROUP
## Stratum Sovereign Multi-Tenant Architecture
### Isolation-by-Design Tooling Suite

[![Commercial Brand & Distributor](https://img.shields.io/badge/Distributor-Isora%20Cloud%20Group-0ea5e9?style=for-the-badge&logo=cloud&logoColor=white)](https://isora.com.co)
[![Copyright & Architecture](https://img.shields.io/badge/Copyright%20%26%20Architect-Sandra%20Gabriela%20Puerto%20Torres%20(SGPT)-f59e0b?style=for-the-badge&logo=shield&logoColor=white)](https://www.linkedin.com/in/sandra-puerto/)
[![GitHub](https://img.shields.io/badge/GitHub-@sandra--puerto-181717?style=for-the-badge&logo=github&logoColor=white)](https://github.com/sandra-puerto)
[![LinkedIn](https://img.shields.io/badge/LinkedIn-Sandra%20Gabriela%20Puerto%20Torres%20(SGPT)-0A66C2?style=for-the-badge&logo=linkedin&logoColor=white)](https://www.linkedin.com/in/sandra-puerto/)
[![Code Implementation](https://img.shields.io/badge/Powered%20By-Google%20Antigravity%20AI-6366f1?style=for-the-badge&logo=google&logoColor=white)](#)
[![Initial Synthesis](https://img.shields.io/badge/v1%20Synthesis-DeepSeek-0ea5e9?style=for-the-badge&logo=deepseek&logoColor=white)](#)
[![Architecture](https://img.shields.io/badge/Architecture-Stratum%20Core%20v3.0-4f46e5?style=for-the-badge&logo=docker&logoColor=white)](#2-architecture)
[![Ingress](https://img.shields.io/badge/Ingress-5%20Scenarios%20%7C%20Unique--Org-0284c7?style=for-the-badge&logo=cloudflare&logoColor=white)](gateway/README.md)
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

Architecture conceived, designed, and copyrighted by **Sandra Gabriela Puerto Torres (SGPT)**, distributed under the commercial brand **Isora Cloud Group**, and implemented with AI engineering support from **Google Antigravity AI** (lead agentic architecture & pair programming) and **DeepSeek** (initial v1 synthesis). Stratum addresses the cost and complexity of hosting multiple organizations' applications on managed cloud services. It lets independent organizations share one host while keeping their **ingress paths, credentials and data tier separated**, and without port collisions.

---

## 1. Summary & Motivation

Single-server Docker deployments that host more than one client tend to run into three structural problems:

1. **Network sprawl and port collisions:** several applications and domains compete for host ports (`80`, `443`, `5432`, `27017`, `6379`), which leads to brittle port-mapping workarounds.
2. **Recurring cost of managed services:** load balancers, multi-VPC gateways and managed database instances can be disproportionate for small and medium workloads.
3. **Flat networks:** containers on default bridge networks can reach each other and the databases, with no defined boundary around the data tier.

Stratum-Core addresses them through **Linux kernel network namespaces, `DOCKER-USER` firewall confinement, and per-tenant or single-org tunnel isolation**:

* **Self-managed, lower recurring cost:** operate multi-organization hosting (`multi-org` / `multi-org-dedicated`), single-organization multi-app hosting (`unique-org` / `unique-org-dedicated`), or local development (`standalone`) from one unified architecture.
* **Zero Public Ports (`0.0.0.0` prohibited):** all external traffic arrives via authenticated outbound Cloudflare Tunnels (`stratum_egress` with `enable_icc=false` and `DOCKER-USER` filtering). Only two controlled, audited exceptions exist (ADR-0007): NPM admin (`NPM_ADMIN_BIND` restricted to loopback `127.0.0.1`/`::1`, Tailscale CGNAT `100.64.0.0/10`, or omitted via `gateway/docker-compose.tunnel-admin.yml`), and `standalone` dev mode on `127.0.0.1`.
* **No cross-org NPM blast radius:** in `multi-org` modes, each `stratum-org` deploys its own `cloudflared` inside `stratum_${TENANT_ORG}_ingress` directly in front of its org router. Shared NPM lives in `gateway/ --profile unique-org` and the dynamic `stratum-apps-gatekeeper` + `stratum_applications` network live in `applications/ --profile unique-org` (ADR-0006).
* **Boundary client pattern & Valkey:** PostgreSQL 16 (`scram-sha-256`) and MongoDB 8.0 reside inside `stratum_database_internal` (`internal: true`) mediated exclusively by the L4 TCP proxy `stratum-database-nginx` (`stratum-database-core`). Sovereign in-memory caches use **Valkey 8.1** (`valkey/valkey:8.1-alpine`, BSD-3-Clause, ADR-0005).

> **Dependency note:** the pattern runs on any Linux Docker host supporting network namespaces and netfilter `DOCKER-USER`; production ingress depends on Cloudflare Zero Trust Tunnels. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for upstream container licenses (including SSPL v1 / AGPL-3.0 commercial review notices).

---

## 2. Architecture

### 2.1 Five-Scenario Platform Topology (Multi-Org & Unique-Org)

```mermaid
graph TB
    CF_EDGE["Cloudflare Edge<br/>(7844 TCP/UDP outbound-only)"]
    ADM["Operator<br/>(127.0.0.1 / Tailscale 100.64.0.0/10 / WARP)"]

    subgraph Host ["Linux Docker Host (Zero Public Ports on 0.0.0.0 + DOCKER-USER Kernel Firewall)"]
        EGRESS(("stratum_egress<br/>bridge NAT, enable_icc=false<br/>172.30.10.0/24"))

        subgraph GatewayUnique ["Tier 1: gateway/ (--profile unique-org ONLY)"]
            CF_U["stratum-gateway-cloudflared"]
            GW_INT(("stratum_gateway_internal<br/>internal: true"))
            NPM["stratum-gateway-npm<br/>(Admin: NPM_ADMIN_BIND:81)"]
            DMZ_NET(("stratum_dmz<br/>internal: true<br/>172.16.0.0/24"))
            GK["stratum-apps-gatekeeper<br/>(:8080 allow DMZ | :5432,:27017)"]
            APPS_NET(("stratum_applications<br/>internal: true<br/>172.30.12.0/24"))
            U_APP["unique-org Apps<br/>(alias: app-&lt;project&gt;)"]
            U_DED["unique-org-dedicated Web<br/>+ &lt;app&gt;_internal (internal:true)"]

            CF_U --- EGRESS
            CF_U --> GW_INT --> NPM --> DMZ_NET --> GK --> APPS_NET
            APPS_NET --> U_APP
            APPS_NET --> U_DED
            ADM -.-> NPM
        end

        subgraph MultiOrg ["Tier 2: stratum-org (--profile multi-org)"]
            CF_A["stratum-tunnel-orgA"]
            ING_A(("stratum_orgA_ingress<br/>internal: true"))
            RTR_A["stratum-org-orgA-nginx"]
            ORG_A(("stratum_orgA_internal<br/>internal: true"))
            VK_A[("Valkey 8.1 (ACL)")]
            M_APP["multi-org / -dedicated Apps"]

            CF_A --- EGRESS
            CF_A --> ING_A --> RTR_A --> ORG_A
            ORG_A --> VK_A
            ORG_A --> M_APP
            RTR_A --- DMZ_NET
        end

        subgraph DatabaseIsland ["Tier 1: Data Layer (database/)"]
            DB_Proxy["stratum-database-nginx<br/>(L4 TCP proxy / DMZ alias: stratum-database-core)"]
            DB_Net(("stratum_database_internal<br/>internal: true"))
            Postgres[("PostgreSQL 16 (scram-sha-256)")]
            MongoDB[("MongoDB 8.0 (rs0)")]

            DMZ_NET --> DB_Proxy --> DB_Net
            DB_Net --> Postgres
            DB_Net --> MongoDB
        end
    end

    EGRESS <-->|"7844/udp+tcp (DOCKER-USER)"| CF_EDGE
    U_APP -->|":5432 / :27017"| GK
    RTR_A -.->|":5432 / :27017"| DB_Proxy
```

---

## 3. Components

Stratum-Core splits into kernel network automation, DMZ anchor, mono-org gateway edge, mono-org applications boundary, and isolated database persistence:

| Component | Revision | Responsibility | Network(s) | Isolation |
| :--- | :--- | :--- | :--- | :--- |
| [`scripts/`](scripts/) | `3.0.0` | Network bootstrap (`init-core-networks.sh`), `DOCKER-USER` firewall (`stratum-firewall.sh` + systemd), and `verify-isolation.sh` | `stratum_egress`, `stratum_outbound` (opt.) | `enable_icc=false`, IPv4/IPv6 `DOCKER-USER` deny-by-default |
| [`dmz/`](dmz/) | `2.0.0` | Blind DMZ provisioning & sentinel anchor | `stratum_dmz` | `internal: true`, IPv6 disabled, UID `65534` |
| [`gateway/`](gateway/) | `3.0.0` | **Mono-org (`--profile unique-org`) edge:** `cloudflared`, `NPM`, `http_top.conf` | `stratum_egress`, `stratum_gateway_internal`, `stratum_dmz`, `stratum_npm_admin_local` | `gateway_internal` `internal: true` (2 members), Zero Public Ports |
| [`applications/`](applications/) | `3.0.0` | **Mono-org (`--profile unique-org`) apps boundary:** `stratum-apps-gatekeeper` & `stratum_applications` | `stratum_dmz`, `stratum_applications` | Strict whitelist `^app-[a-z0-9-]+$`, `allow DMZ` (:8080), `internal: true` |
| [`database/`](database/) | `2.1.0` | `postgres:16-alpine` (`scram-sha-256`), `mongo:8.0` (`rs0`), & L4 proxy (`stratum-database-nginx`) | `stratum_database_internal` + `stratum_dmz` | `internal: true`, IPv6 disabled, `cap_drop: ALL` on L4 proxy |

---

## 4. Request Flow

```mermaid
sequenceDiagram
    autonumber
    actor UserA as Org A User (app.org-a.com)
    participant CF_A as Cloudflare Edge (Org A)
    participant Tunnel_A as stratum-tunnel-orgA (cloudflared in egress+ingress)
    participant OrgNginx as stratum-org-orgA-nginx (Org Boundary)
    participant App as Org A Workload (Internal)
    participant DBProxy as stratum-database-nginx (DMZ: stratum-database-core)
    participant MongoDB as MongoDB 8.0 (blind network)

    UserA->>CF_A: HTTPS request (app.org-a.com)
    CF_A->>Tunnel_A: Encrypted stream (outbound 7844 via stratum_egress)
    Tunnel_A->>OrgNginx: Forward HTTP via stratum_orgA_ingress (internal:true)
    OrgNginx->>App: Proxy to Workload via stratum_orgA_internal (internal:true)
    opt Persistence query
        App->>OrgNginx: Connect to stratum-database-nginx:27017 (Split-Horizon L4 Egress)
        OrgNginx->>DBProxy: Forward stream over stratum_dmz to stratum-database-core:27017
        DBProxy->>MongoDB: Forward TCP stream over stratum_database_internal
        MongoDB-->>DBProxy: Query result
        DBProxy-->>OrgNginx: Stream response over stratum_dmz
        OrgNginx-->>App: Stream response over stratum_orgA_internal
    end
    App-->>OrgNginx: HTTP response
    OrgNginx-->>Tunnel_A: Forward response via stratum_orgA_ingress
    Tunnel_A-->>CF_A: Encrypted response
    CF_A-->>UserA: Rendered response
```

---

## 5. Security Baseline & Shared Responsibility

The hardening specification below is applied to the containers in each tier **where the image supports it**. Some images (for example Nginx Proxy Manager or the database engines) require writable paths, handled through volumes or capped `tmpfs`. All isolation is enforced through **Linux kernel network namespaces (`internal: true`, `enable_icc: "false"`) and netfilter `DOCKER-USER` firewall chains**, not physical hardware separation.

### 5.1 What the design provides

* **Zero Public Ports (`0.0.0.0` prohibited):** inbound web ingress uses outbound-initiated Cloudflare Tunnels. Allowed local exceptions (`NPM_ADMIN_BIND` on loopback/Tailscale `100.64.0.0/10` or tunnel override in `unique-org`, and `127.0.0.1` in `standalone` dev) are checked by `stratum doctor`.
* **Blind DMZ & Persistence Tier:** `stratum_dmz`, `stratum_gateway_internal`, `stratum_applications`, `stratum_<org>_ingress`, `stratum_<org>_internal`, and `stratum_database_internal` all enforce `internal: true` (zero direct internet route).
* **Dedicated DB Roles & Valkey Hardening:** `stratum-cli` provisions least-privilege `<org>_<service>` roles with `REVOKE ALL FROM PUBLIC` and `scram-sha-256`; caches run Valkey 8.1 (`valkey/valkey:8.1-alpine`, BSD-3-Clause) with `--aclfile` disabling `CONFIG`/`MODULE`/`DEBUG`/`SHUTDOWN`.

### 5.2 Shared Responsibility & Residual Risks

* **Intra-network lateral risk (Shared Responsibility):** Within shared application segments (`stratum_${TENANT_ORG}_internal` in standard `multi-org` or `stratum_applications` in standard `unique-org`), peer apps share an internal bridge. Stratum enforces isolation *between* organizations, kernel firewall confinement on egress, and base hardening; **the deploying organization/operator assumes residual risk inside shared application networks** (especially when running custom/third-party code) and should use **`*-dedicated` profiles** for high-risk workloads (e.g., Overleaf, Nextcloud).
* **NPM Admin Panel Warning (`unique-org`):** Because `NPM` attaches to both `gateway_internal` and `stratum_dmz`, port `:81` is reachable from `stratum_dmz` containers and any compromise of NPM exposes both sides. Apps live strictly in `stratum_applications` (blocked from `:8080` and DMZ), and operators are advised to secure NPM behind strong passwords, MFA, Tailscale, or `docker-compose.tunnel-admin.yml` (Cloudflare Access).

---

## 6. Prerequisites

Before deploying the Stratum platform core, verify that the host environment satisfies the following system requirements:

| Requirement | Minimum | Recommended | Notes |
|---|---|---|---|
| **Operating System** | Linux (x86_64 or arm64) | Ubuntu 22.04 LTS / Debian 12 | Kernel with overlay2 and tmpfs support |
| **Docker Engine** | 24.0 or later | Latest stable | Must support Compose V2 specification |
| **Docker Compose** | v2.20 or later | Latest stable | Compose plugin (`docker compose`) |
| **Host Memory (RAM)** | 4 GB | 8 GB+ | For database engines (`postgres`, `mongodb`), NPM, and system cache |
| **Host Disk Space** | 20 GB free | 50 GB+ NVMe SSD | Dedicated to database persistent volumes |
| **Cloudflare Account** | Free tier | Standard account | Required for Cloudflare Zero-Trust Tunnels (`gateway/`) |

---

## 7. Deployment Runbook

The kernel networks and components must be started in order:

```mermaid
graph LR
    Step0["0. scripts/init-core-networks.sh<br/>(+ stratum-firewall.sh apply)"] --> Step1["1. dmz/<br/>(stratum_dmz internal:true)"]
    Step1 --> Step2["2. database/<br/>(engines + L4 proxy)"]
    Step2 --> Step3U["3a. gateway/ --profile unique-org<br/>(Mono-Org)"]
    Step2 --> Step3M["3b. stratum-org --profile multi-org<br/>(Multi-Org)"]
```

### 7.1 Commands

```bash
# 0. Bootstrap NAT egress network (enable_icc=false) & apply kernel DOCKER-USER firewall
./scripts/init-core-networks.sh
sudo ./scripts/stratum-firewall.sh apply
# Optional persistence across reboots: sudo ./scripts/stratum-firewall.sh install-systemd

# 1. Provision the blind DMZ network (internal: true)
cd dmz/
cp .env.example .env && chmod 600 .env
docker compose up -d

# 2. Deploy the data tier and L4 boundary proxy
cd ../database/
cp .env.example .env && chmod 600 .env
docker compose up -d

# 3a. ONLY for Mono-Organization (`unique-org`) deployments:
cd ../gateway/
cp .env.example .env && chmod 600 .env
docker compose --profile unique-org up -d
# (Multi-Org deployments skip gateway/ and deploy each stratum-org directly!)
```

### 7.2 Verification

```bash
./scripts/verify-isolation.sh --mode unique-org
docker network ls | grep stratum
```

Expected networks:
* `stratum_egress` (bridge NAT, `enable_icc: false`, `DOCKER-USER` restricted)
* `stratum_dmz` (bridge, `internal: true`)
* `stratum_database_internal` (bridge, `internal: true`)
* `stratum_gateway_internal` & `stratum_applications` (bridge, `internal: true`, provisioned by `gateway/ --profile unique-org`)

---

## 8. Repository Structure

```
stratum-core/
├── LICENSE                 # Apache-2.0 license
├── README.md               # Architecture and technical specification
├── SECURITY.md             # Vulnerability disclosure protocol
├── CONTRIBUTING.md         # Contribution guidelines
├── .gitignore              # Exclusion rules
├── dmz/                    # Shared DMZ network
│   ├── docker-compose.yml
│   ├── .env.example
│   └── README.md
├── gateway/                # Per-organization tunnels + reverse proxy
│   ├── docker-compose.yml
│   ├── .env.example
│   └── README.md
└── database/               # Data tier and boundary proxy
    ├── docker-compose.yml
    ├── .env.example
    ├── README.md
    └── nginx/
        └── nginx.conf      # Layer 4 TCP stream configuration
```

### 8.1 Multi-Tier Ecosystem & Upward-Only Cross-Reference Rule

Stratum strictly adheres to the **Upward-Only Dependency Model (Clean Inverted Architecture)**:

```
[Tier 3: Workloads]          (stratum-overleaf, stratum-laravel)
       │ (depends upward on)
       ▼
[Tier 2: Org Islands]        (stratum-org)
       │ (depends upward on)
       ▼
[Tier 1: Foundation]         (stratum-core) ◄── [stratum-cli] (Control Plane)
```

1. **Tier 1 (Foundation — `stratum-core`):** Defines generic infrastructure contracts (Layer 4 stream proxy, DMZ bridge network, database engines, socket proxy). It contains **zero downward dependencies** on specific tenant organizations or workloads.
2. **Tier 2 (Organization Boundary — `stratum-org`):** References UPWARD to Tier 1 (`stratum-core`) to attach to `stratum_dmz` and forward database traffic to `stratum-database-core`. It exposes an abstract tenant network (`stratum_${TENANT_ORG}_internal`) without coupling downward to specific applications.
3. **Tier 3 (Consumer Workloads — `stratum-overleaf`, `stratum-laravel`):** References UPWARD to Tier 2 (`stratum-org`) for tenant network isolation and boundary proxying, and UPWARD to Tier 1 (`stratum-core`) for database wire protocol specifications.
4. **Control Plane (`stratum-cli`):** Orchestrator enforcing this hierarchical order during lifecycle and automated provisioning.

```
develop/SGPT/
├── stratum-core/           # Tier 1: Platform Foundation (dmz, gateway, database)
├── stratum-org/            # Tier 2: Organization Islands (L7 boundary client & sovereign internal network)
├── stratum-cli/            # Autonomous Platform Orchestrator CLI
└── [workloads]/            # Tier 3: Pure Consumer Workloads (OverLeaf, Laravel, custom APIs)
```

---

## 9. Author & Ownership

* **Architecture & Systems Design:** Sandra Gabriela Puerto Torres (SGPT)
* **Commercial Brand & Distributor:** Isora Cloud Group
* **Profiles & Social:** [GitHub: @sandra-puerto](https://github.com/sandra-puerto) · [LinkedIn: Sandra Gabriela Puerto Torres](https://www.linkedin.com/in/sandra-puerto/) · [sandrapuerto.com](https://sandrapuerto.com)
* **AI Implementation & Engineering:**
  * **Google Antigravity AI:** Lead agentic pair programming, multi-tenant isolation, architectural evolution and security hardening.
  * **DeepSeek:** Initial foundational synthesis and v1 prototype engineering.
* **Approach:** *Systems should be financially viable, structurally separated and resilient, without requiring oversized cloud budgets.*
* **Intended use cases:** self-hosted platforms for small organizations, agencies hosting several clients, and managed-service scenarios on private infrastructure.
* **Stack:** PHP/Laravel, Linux, Docker, Proxmox VE, Cloudflare Tunnel, Nginx
* **Websites:** [https://stratum.isora.com.co](https://stratum.isora.com.co) · [https://sandrapuerto.com](https://sandrapuerto.com)
* **General Contact:** [contact@isora.com.co](mailto:contact@isora.com.co)
* **Security Inquiries:** [security@isora.com.co](mailto:security@isora.com.co)
* **Legal & Licensing:** [legal@isora.com.co](mailto:legal@isora.com.co)

---

## 10. License

Distributed under the **Apache License, Version 2.0 (Apache-2.0)**. See [LICENSE](LICENSE) for the full text.

---

## 11. Legal Disclaimer & Trademarks Notice

> **IMPORTANT LEGAL NOTICE / AVISO LEGAL:**  
> **No Guarantee of Outcome (Obligación de medio, no de resultado):**  
> Stratum is a reference architecture and tooling suite designed to assist operators in implementing network segmentation and multi-tenant isolation. It is provided on an **"AS IS"** and **"AS AVAILABLE"** basis, without warranties of any kind, whether express, implied, statutory, or otherwise, including but not limited to the implied warranties of merchantability, fitness for a particular purpose, title, security, or non-infringement.
>
> Architectural isolation and security hardening configurations (such as Linux namespaces, capability dropping, and unexposed host ports) reduce operational exposure but do **NOT** guarantee absolute immunity, zero vulnerabilities, or prevention of all security breaches. Deploying organizations remain solely and exclusively responsible for the overall security posture, host OS administration, kernel patching, firewall rules, access credentials, regulatory compliance, and periodic security auditing of their environments.
>
> **Regulatory Non-Certification:** Reference to frameworks such as ISO/IEC 27001, SOC 2, NIST SP 800-53, or GDPR describes technical architectural alignment only and does **not** constitute formal compliance certification, accreditation, or legal advice.

### Trademarks & Nominative Fair Use

All product names, trademarks, registered trademarks, service marks, and company names mentioned in this repository and documentation (including but not limited to **Docker®**, **Docker Compose™**, **Nginx®**, **PostgreSQL®**, **MongoDB®**, **Valkey™**, **Redis®** [strictly nominative RESP wire-protocol compatibility], **Overleaf®**, **Nextcloud®**, **Cloudflare®**, **Cloudflare Tunnel™**, **Tailscale®**, **Python®**, and **Linux®**) are the property of their respective holders.

Their use within this project is strictly for nominative, descriptive, and architectural identification purposes under fair use principles, and does not imply any affiliation, sponsorship, endorsement, certification, or commercial partnership between the trademark owners and the author or maintainers of Stratum.
