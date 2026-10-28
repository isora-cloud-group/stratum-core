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
[![Architecture](https://img.shields.io/badge/Architecture-Stratum%20Core%20v2.0-4f46e5?style=for-the-badge&logo=docker&logoColor=white)](#2-architecture)
[![Ingress](https://img.shields.io/badge/Ingress-Multi--Organization%20Tunnels-0284c7?style=for-the-badge&logo=cloudflare&logoColor=white)](gateway/README.md)
[![Security](https://img.shields.io/badge/Security-Cap--Drop%20%7C%20Isolated%20Data%20Tier-emerald?style=for-the-badge)](SECURITY.md)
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

Stratum-Core addresses them through **topological island isolation and per-organization tunnels**:

* **Self-managed, lower recurring cost:** several organizations run on one self-managed host instead of separate managed services.
* **Per-organization ingress:** each organization runs its own `cloudflared` process with its own tunnel token. Organizations connect their own Cloudflare accounts, WAF rules and access policies without sharing credentials.
* **No application ports published on the host:** all web ingress arrives through authenticated outbound Cloudflare Tunnels.
* **Boundary client pattern:** the persistence engines live on a network with `internal: true` (no external egress) and are reached only through a Layer 4 TCP proxy.

> **Dependency note:** the pattern runs on any Docker host, but its ingress layer depends on Cloudflare Tunnel.

---

## 2. Architecture

### 2.1 Platform Topology

```mermaid
graph TB
    subgraph Edge ["🌐 Cloudflare Edge (one account per organization)"]
        UsersPri["🏢 Primary Org Users<br/>(primary-org.com)"] --> CF_Pri["Primary Org<br/>Cloudflare Account"]
        UsersA["🏢 Org A Users<br/>(org-a.com)"] --> CF_A["Org A<br/>Cloudflare Account"]
    end

    subgraph Host ["🖥️ Docker Host (no application ports published)"]
        subgraph GatewayIsland ["🚪 Tier 1: Access Layer (gateway/)"]
            NPM["Nginx Proxy Manager<br/>(internal routing & SSL)"]
            Net_GW(("stratum_gateway_internal<br/>(internal bridge)"))
            NPM --- Net_GW
        end

        subgraph SharedDMZ ["🛡️ Tier 1: Shared DMZ (dmz/)"]
            DMZ_Net(("stratum_dmz<br/>(shared bridge network)"))
        end

        subgraph OrgIslands ["🏢 Tier 2: Organization Islands (stratum-org)"]
            subgraph IslandPri ["Primary Org Sovereign Island"]
                Tunnel_Pri["stratum-tunnel-primary<br/>(Cloudflare Tunnel)"]
                OrgNginxPri["stratum-org-primary-nginx<br/>(L7 Boundary Client)"]
                OrgNetPri(("stratum_primary_internal<br/>(internal bridge)"))
                AppPri["primary-portal<br/>(primary-org.com)"]

                Tunnel_Pri -.->|HTTP Ingress| Net_GW
                OrgNginxPri --> OrgNetPri
                OrgNetPri --> AppPri
            end

            subgraph IslandA ["Org A Sovereign Island (/opt/org-a/)"]
                Tunnel_A["stratum-tunnel-org-a<br/>(Cloudflare Tunnel)"]
                OrgNginxA["stratum-org-org-a-nginx<br/>(L7 Boundary Client)"]
                OrgNetA(("stratum_org-a_internal<br/>(internal bridge)"))
                AppA["org-a-workloads<br/>(Overleaf, APIs, Portals)"]

                Tunnel_A -.->|HTTP Ingress| Net_GW
                OrgNginxA --> OrgNetA
                OrgNetA --> AppA
            end
        end

        subgraph DatabaseIsland ["🗄️ Tier 1: Data Layer (database/)"]
            DB_Proxy["stratum-database-nginx<br/>(Layer 4 TCP boundary proxy)"]
            DB_Net(("stratum_database_internal<br/>(internal: true)"))

            Postgres[("PostgreSQL 16")]
            MongoDB[("MongoDB 7.0")]

            DB_Proxy --> DB_Net
            DB_Net --> Postgres
            DB_Net --> MongoDB
        end
    end

    CF_Pri -.->|Outbound tunnel| Tunnel_Pri
    CF_A -.->|Outbound tunnel| Tunnel_A

    NPM --> DMZ_Net
    DMZ_Net --> OrgNginxPri
    DMZ_Net --> OrgNginxA
    DMZ_Net --> DB_Proxy

    AppPri -->|Split-Horizon TCP| OrgNginxPri
    AppA -->|Split-Horizon TCP| OrgNginxA
    OrgNginxPri -.->|L4 Egress Forwarder| DB_Proxy
    OrgNginxA -.->|L4 Egress Forwarder| DB_Proxy

    classDef edge fill:#f59e0b,stroke:#b45309,stroke-width:2px,color:#000;
    classDef gateway fill:#1e293b,stroke:#38bdf8,stroke-width:2px,color:#fff;
    classDef dmz fill:#0f172a,stroke:#f59e0b,stroke-width:2px,color:#fff;
    classDef org fill:#0f172a,stroke:#10b981,stroke-width:2px,color:#fff;
    classDef consumer fill:#1e293b,stroke:#38bdf8,stroke-width:2px,color:#fff;
    classDef database fill:#1e293b,stroke:#ec4899,stroke-width:2px,color:#fff;

    class UsersPri,UsersA,CF_Pri,CF_A edge;
    class Tunnel_Pri,Tunnel_A,NPM gateway;
    class DMZ_Net dmz;
    class OrgNginxPri,OrgNginxA org;
    class AppPri,AppA consumer;
    class DB_Proxy,Postgres,MongoDB database;
```

---

## 3. Components

Stratum is split into three autonomous components. Each one is an independent Compose project with its own lifecycle, configuration and network:

| Component | Revision | Responsibility | Network | Isolation |
| :--- | :--- | :--- | :--- | :--- |
| [`dmz/`](dmz/) | `1.0.0` | Shared network provisioning & persistence anchor | `stratum_dmz` | Convergence bridge between tiers |
| [`gateway/`](gateway/) | `2.0.0` | Central L7 Ingress Multiplexer (Nginx Proxy Manager) | `stratum_gateway_internal`, `stratum_dmz` | Zero-Trust L7 routing, zero host port exposure |
| [`database/`](database/) | `2.0.0` | Multi-engine persistence (Postgres 16, Mongo 7.0 with auto-bootstrap) & TCP proxy | `stratum_database_internal` | Isolated internal network (`internal: true`) |

---

## 4. Request Flow

```mermaid
sequenceDiagram
    autonumber
    actor UserA as Org A User (app.org-a.com)
    participant CF_A as Cloudflare Edge (Org A account)
    participant Tunnel_A as stratum-tunnel-org-a (Org Island)
    participant NPM as Nginx Proxy Manager (Gateway)
    participant DMZ as stratum_dmz
    participant OrgNginx as stratum-org-org-a-nginx (Org Boundary)
    participant App as Org A Workload (Internal)
    participant DBProxy as stratum-database-nginx
    participant MongoDB as MongoDB 7.0 (internal network)

    UserA->>CF_A: HTTPS request (app.org-a.com)
    CF_A->>Tunnel_A: Encrypted stream (outbound tunnel)
    Tunnel_A->>NPM: Forward HTTP via stratum_gateway_internal
    NPM->>DMZ: Route by Host header via stratum_dmz
    DMZ->>OrgNginx: Route by Host header
    OrgNginx->>App: Proxy to Workload via stratum_org-a_internal
    opt Persistence query
        App->>OrgNginx: Connect to stratum-database-nginx:27017 (Split-Horizon L4 Egress)
        OrgNginx->>DBProxy: Forward stream over stratum_dmz to stratum-database-core:27017
        DBProxy->>MongoDB: Forward TCP stream over stratum_database_internal
        MongoDB-->>DBProxy: Query result
        DBProxy-->>OrgNginx: Stream response over stratum_dmz
        OrgNginx-->>App: Stream response over stratum_org-a_internal
    end
    App-->>OrgNginx: HTTP response
    OrgNginx-->>NPM: Forward response via stratum_dmz
    NPM-->>Tunnel_A: Forward response via stratum_gateway_internal
    Tunnel_A-->>CF_A: Encrypted response
    CF_A-->>UserA: Rendered response
```

---

## 5. Security Baseline

The hardening specification below is applied to the containers in each tier **where the image supports it**. Some images (for example Nginx Proxy Manager or the database engines) require writable paths, which are handled through volumes or `tmpfs`.

```
                         ┌────────────────────────────────────┐
                         │   STRATUM HARDENING BASELINE       │
                         ├────────────────────────────────────┤
                         │ • read_only: true (where possible) │
                         │ • cap_drop: [ALL]                  │
                         │ • no-new-privileges: true          │
                         │ • tmpfs for volatile paths         │
                         │ • internal: true for the data tier │
                         │ • Memory, CPU & PID constraints    │
                         │ • Log rotation (10 MB x 3)         │
                         └────────────────────────────────────┘
```

### 5.1 What the design provides

* **No application ports on the host:** the host does not publish `80`, `443` or database ports. Cloudflare terminates TLS at the edge and forwards requests through authenticated outbound tunnels.
* **Per-organization ingress separation:** organizations do not share Cloudflare API keys or tunnel credentials. Each one runs a separate `cloudflared` process.
* **Defined data-tier boundary:** the database engines (`postgres`, `mongodb`) sit on `stratum_database_internal` (`internal: true`), with no external egress. Applications reach them only through the TCP boundary proxy, and still need valid database credentials.
* **Immutable root filesystem where supported:** with `read_only: true`, containers cannot modify their own root filesystem. Temporary files go to capped `tmpfs` mounts.

### 5.2 Scope and limitations

* **Applications share `stratum_dmz`.** Isolation between organizations is enforced at the ingress layer (separate tunnels and credentials) and at the data tier (credentials per database or user). It is **not** enforced between application containers: any container on `stratum_dmz` can reach the other applications and the database proxy. A compromised application therefore reaches the DMZ, not only itself.
* **Stronger tenant isolation** requires a separate network per organization and separate database credentials with minimal privileges. This is a recommended extension and is not part of the current baseline.
* **Ingress depends on Cloudflare Tunnel.** The host does not publish ports, but availability and access policies at the edge depend on that service.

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

The components must be started in order to satisfy the Docker network dependencies.

```mermaid
graph LR
    Step1["1. dmz/<br/>(provision DMZ network)"] --> Step2["2. gateway/<br/>(tunnels + Nginx Proxy Manager)"]
    Step2 --> Step3["3. database/<br/>(engines + TCP proxy)"]
    Step3 --> Step4["4. Applications<br/>(attach to stratum_dmz)"]

    style Step1 fill:#0f172a,stroke:#f59e0b,stroke-width:2px,color:#fff
    style Step2 fill:#0f172a,stroke:#38bdf8,stroke-width:2px,color:#fff
    style Step3 fill:#0f172a,stroke:#ec4899,stroke-width:2px,color:#fff
    style Step4 fill:#0f172a,stroke:#10b981,stroke-width:2px,color:#fff
```

### 7.1 Commands

```bash
# 1. Provision the shared DMZ network
cd dmz/
cp .env.example .env && chmod 600 .env
docker compose up -d

# 2. Deploy the access tier
cd ../gateway/
cp .env.example .env && chmod 600 .env
docker compose up -d

# 3. Deploy the data tier and boundary proxy
cd ../database/
cp .env.example .env && chmod 600 .env
docker compose up -d
```

### 7.2 Verification

```bash
# Container health and networks across tiers
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Networks}}"

# Network segmentation
docker network ls | grep stratum
```

Expected networks:
* `stratum_dmz` (bridge, shared between tiers)
* `stratum_gateway_internal` (bridge, tunnel ingress)
* `stratum_database_internal` (bridge, `internal: true`)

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

All product names, trademarks, registered trademarks, service marks, and company names mentioned in this repository and documentation (including but not limited to **Docker®**, **Docker Compose™**, **Nginx®**, **PostgreSQL®**, **MongoDB®**, **Redis®**, **Overleaf®**, **Cloudflare®**, **Cloudflare Tunnel™**, **Python®**, and **Linux®**) are the property of their respective holders.

Their use within this project is strictly for nominative, descriptive, and architectural identification purposes under fair use principles, and does not imply any affiliation, sponsorship, endorsement, certification, or commercial partnership between the trademark owners and the author or maintainers of Stratum.
