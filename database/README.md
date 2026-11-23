# Stratum-Core · database

> *Isolation by design, not by discipline.*

**Repository:** `stratum-core`  
**Component:** `database`  
**Revision:** 3.0.0  
**Status:** Production  

---

## 1. Overview

`database` is the persistence layer of the Stratum platform. Organization boundary routers (`stratum-org`) consume its Layer 4 TCP proxy (`stratum-database-nginx` / alias `stratum-database-core` in `stratum_dmz`) to reach isolated persistence engines inside `stratum_database_internal` (`10.201.0.192/28`, `internal: true`). As defense-in-depth, `nginx.conf.template` renders `deny ${NPM_DMZ_IP};` (`10.201.0.10`) inside `stream {}` so Central NPM can never establish L4 database connections (ADR-0006).

| Service | Lifecycle | Role | Pinned Image (via `.env`) | Wire Protocol / Port |
|---|---|---|---|---|
| `postgres` | Daemon | Relational engine (`scram-sha-256`) | `${POSTGRES_IMAGE:-postgres}:${POSTGRES_VERSION:-16-alpine}` | TCP :5432 |
| `mongodb-init-keyfile` | Transient (Init) | Automated keyfile generation | `${MONGO_IMAGE:-mongo}:${MONGO_VERSION:-8.0}` | N/A |
| `mongodb` | Daemon | Document engine (Replica Set `rs0`) | `${MONGO_IMAGE:-mongo}:${MONGO_VERSION:-8.0}` | TCP :27017 |
| `mongodb-init-replicaset` | Transient (Bootstrap) | Automated Replica Set `rs0` discovery | `${MONGO_IMAGE:-mongo}:${MONGO_VERSION:-8.0}` | TCP :27017 (`mongosh`) |
| `nginx-database` | Daemon | L4 TCP stream proxy (`stratum-database-core` in DMZ) | `${NGINX_IMAGE:-nginx}:${NGINX_VERSION:-1.28-alpine}` | TCP :5432, :27017 (HTTP :8080) |

> **Third-Party License Note:** `mongo:8.0` is licensed upstream under **SSPL v1**. See [../THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md) before offering MongoDB as part of a commercial managed service.

Engines use dedicated per-service credentials provisioned via `stratum-cli` (`<org>_<service>`) with `REVOKE ALL ON DATABASE ... FROM PUBLIC` and `scram-sha-256`.

---

## 2. Purpose and Scope

**In scope.**

- Persistence of structured relational data and document-store data.
- Automated, zero-touch initialization of single-node Replica Sets and cluster security keyfiles.
- Isolated internal network (`internal: true`) prohibiting direct ingress from or egress to external networks at the Docker bridge level.
- Termination of inbound database queries through a Layer 4 TCP Stream Boundary Proxy.
- Enforcing network-level topological boundaries between persistence engines and DMZ workloads.

**Out of scope.**

- Application account creation and credential rotation.
- Application-level database migration and schema management.
- External internet access for persistence engines (zero outbound routes).
- Query routing or cross-engine synchronization.
- Off-site automated snapshot replication (see section 7.2 for online backup runbooks).

---

## 3. Architecture

### 3.1 Network topology

```mermaid
graph TD
    OrgIslands["🏢 Tier 2: stratum-org Boundary Routers<br/>(L4 Forwarders on STRATUM_DMZ)"] -->|Query Ports :5432 / :27017| DMZ(("🛡️ stratum_dmz<br/>10.201.0.0/26 (internal: true)"))
    CentralNPM["🚪 gateway/ Central NPM<br/>(NPM_DMZ_IP=10.201.0.10)"] -.->|"DENIED by stream deny"| DBProxy
    
    DMZ --> DBProxy["🔀 stratum-database-nginx<br/>(L4 TCP Stream Proxy [Alias: stratum-database-core])"]
    
    subgraph IsolatedNet ["🔒 Isolated Internal Network (internal: true, 10.201.0.192/28)"]
        DBNet(("stratum_database_internal<br/>(Blind Persistence Island)"))
        DBProxy -->|Layer 4 Stream Forwarding| DBNet
        
        DBNet --> Postgres[("🐘 PostgreSQL 16<br/>Port 5432 (Relational)")]
        DBNet --> MongoDB[("🍃 MongoDB 8.0<br/>Port 27017 (ReplicaSet rs0)")]

        InitKey["🔑 mongodb-init-keyfile<br/>(Transient Security Bootstrap)"] -.->|Pre-flight: UID 999 400| MongoDB
        InitRS["⚙️ mongodb-init-replicaset<br/>(Transient RS Initializer)"] -.->|Post-flight: Proxy Announcement| MongoDB
    end

    style DMZ fill:#0f172a,stroke:#f59e0b,stroke-width:2px,color:#fff
    style DBProxy fill:#1e293b,stroke:#ec4899,stroke-width:2px,color:#fff
    style IsolatedNet fill:#030712,stroke:#ef4444,stroke-width:1px,color:#fff
    style DBNet fill:#1e293b,stroke:#ef4444,stroke-width:2px,color:#fff
    style Postgres fill:#1e293b,stroke:#38bdf8,stroke-width:1px,color:#fff
    style MongoDB fill:#1e293b,stroke:#10b981,stroke-width:1px,color:#fff
    style InitKey fill:#334155,stroke:#94a3b8,stroke-width:1px,color:#fff
    style InitRS fill:#334155,stroke:#94a3b8,stroke-width:1px,color:#fff
```

### 3.2 Network segmentation

| Network | Type | Purpose | Isolation Policy |
|---|---|---|---|
| `stratum_database_internal` | Internal bridge (`internal: true`) | Engine interconnect and proxy streaming. | **Isolated Internal.** Blocks external WAN egress and direct DMZ ingress at Docker daemon level. |
| `stratum_dmz` | External bridge | Distribution to consumers via the boundary client. | Multi-island convergence network. |

Engines are **never** attached to `stratum_dmz`. Their reachability is strictly confined to `stratum_database_internal`. The only component with dual interfaces (`stratum_dmz` + `stratum_database_internal`) is `stratum-database-nginx`.

### 3.3 Boundary Client Pattern (Layer 4 TCP Proxy)

The boundary client is a hardened Nginx container configured exclusively in Layer 4 (`stream { ... }`) mode:

- **Protocol Agnostic:** Forwards raw TCP streams without payload inspection or protocol termination.
- **Topology-Enforced Security:** Zero firewall rules or access control lists to misconfigure. If an application container is not attached to `stratum_dmz`, it cannot reach the boundary client.
- **Dynamic DNS Resolution:** Resolves engine hostnames via Docker's embedded DNS (`127.0.0.11 valid=10s`) to ensure seamless container failovers and IP renewals without restarting Nginx.
- **Persistent Streams:** Configured with `proxy_timeout 1h` and `proxy_socket_keepalive on` to prevent premature disconnections of application connection pools.
- **Stateless Host Exposure:** Zero ports are published to host interfaces (`127.0.0.1` or `0.0.0.0`). All communication occurs within Docker network boundaries.
- **Health Probe:** Exposes an independent HTTP probe at port `8080` (`/healthz`) to validate reverse-proxy readiness.

---

## 4. Prerequisites

| Item | Requirement |
|---|---|
| Docker Engine | 24.0 or later |
| Docker Compose | v2.20 or later |
| Operating system | Linux (x86_64 or arm64) |
| Kernel | Any stable LTS kernel (see MongoDB note) |
| `dmz` component | Deployed and operational (provisions `stratum_dmz`) |
| Host storage | Fast SSD/NVMe storage recommended for databases |
| Host memory | 2 GB minimum dedicated RAM |

> [!NOTE]
> **MongoDB and Kernel 6.19+ Compatibility:**  
> MongoDB 7.1+ carried an upstream issue (SERVER-121912) on certain Linux kernels ≥ 6.19. The default compose configuration supports pinning `MONGO_IMAGE=mongo:7.0` via `.env` if operating on affected distribution kernels.

---

## 5. Configuration

### 5.1 Environment variables

| Variable | Required | Default | Description |
|---|---|---|---|
| `POSTGRES_USER` | No | `stratum_admin` | Administrative superuser account for PostgreSQL |
| `POSTGRES_PASSWORD` | **Yes** | — | Administrative password for PostgreSQL |
| `POSTGRES_DB` | No | `stratum_db` | Initial administrative database name |
| `MONGO_ROOT_USERNAME` | **Yes** | — | Administrative superuser account for MongoDB |
| `MONGO_ROOT_PASSWORD` | **Yes** | — | Administrative password for MongoDB |
| `STRATUM_DMZ_NETWORK` | No | `stratum_dmz` | Shared convergence network name |
| `NPM_DMZ_IP` | **Yes** | `10.201.0.10` | Central NPM DMZ IP explicitly denied inside `nginx.conf.template` `stream {}` |
| `STRATUM_BLIND_NETWORK` | No | `stratum_database_internal` | Blind internal database network name |
| `STRATUM_BLIND_SUBNET` | No | `10.201.0.192/28` | Blind internal IPv4 CIDR subnet |
| `TZ` | No | `America/Bogota` | System time zone for container logs |
| `POSTGRES_IMAGE` | No | `postgres` | PostgreSQL image repository |
| `POSTGRES_VERSION` | No | `16-alpine` | PostgreSQL image version tag |
| `MONGO_IMAGE` | No | `mongo` | MongoDB image repository |
| `MONGO_VERSION` | No | `8.0` | MongoDB image version tag (set `7.0` on kernels impacted by SERVER-121912) |
| `NGINX_IMAGE` | No | `nginx` | Nginx image repository |
| `NGINX_VERSION` | No | `1.28-alpine` | Nginx image version tag |

### 5.2 Deployment Procedure

1. Copy the configuration template:
   ```bash
   cp .env.example .env
   ```

2. Generate strong, cryptographically secure credentials:
   ```bash
   openssl rand -base64 32
   ```

3. Populate variables in `.env`.

4. Enforce strict filesystem permissions:
   ```bash
   chmod 600 .env
   ```

### 5.3 Automated Replica Set and Keyfile Bootstrap

In previous revisions, deploying MongoDB as a single-node Replica Set (`--replSet rs0`) with keyfile authentication (`--keyFile`) required manual out-of-band host steps to generate keyfiles, adjust Linux permissions (`chmod 400`), and initiate replica members.

**Revision 1.4.2 delivers fully automated, zero-touch cold start orchestration:**

1. **`mongodb-init-keyfile`:** Checks whether `/data/configdb/mongo-keyfile` exists. If missing, it generates 756 cryptographically random bytes via OpenSSL, assigns `chown 999:999` and `chmod 400`, and cleanly exits.
2. **`mongodb`:** Starts with `depends_on: { mongodb-init-keyfile: { condition: service_completed_successfully } }`, ensuring it never crashes due to missing or overly permissive keyfiles.
3. **`mongodb-init-replicaset`:** Once `mongodb` is healthy, this transient bootstrap container executes `mongosh` to initiate `rs0` with member host `stratum-database-nginx:27017`. This ensures consumer drivers in the DMZ resolve replica set queries directly to the Layer 4 proxy address, eliminating split-brain DNS resolution crashes.

### 5.4 Application Account Provisioning

This component provisions administrative accounts only. Consuming applications must provision scoped, application-level accounts following the principle of least privilege.

**PostgreSQL (Provision via boundary proxy or internal exec):**
```sql
CREATE DATABASE app_production;
CREATE USER app_user WITH ENCRYPTED PASSWORD 'secure-application-password';
GRANT ALL PRIVILEGES ON DATABASE app_production TO app_user;
```

**MongoDB (Provision via mongosh):**
```javascript
use app_production
db.createUser({
  user: "app_user",
  pwd: "secure-application-password",
  roles: [{ role: "readWrite", db: "app_production" }]
})
```

---

## 6. Deployment Runbook

### 6.1 Order of Operations

The `dmz` component must be provisioned before deploying `database` (and `gateway` starts after `database`):

1. `dmz/` — provisions `stratum_dmz` (`10.201.0.0/26`).
2. `database/` (this component) — deploys persistence engines and L4 boundary proxy.
3. `gateway/` — deploys Central NPM L7 multiplexer.

### 6.2 Deployment Commands

```bash
# Deploy database tier in detached mode
docker compose up -d

# Verify all containers are running and healthy
docker compose ps

# Inspect logs of transient init containers (expected exit code 0)
docker compose logs mongodb-init-keyfile
docker compose logs mongodb-init-replicaset

# Inspect persistent engine logs
docker compose logs -f postgres mongodb nginx-database
```

---

## 7. Operations & Maintenance

### 7.1 Health Verification

All persistent services define rigorous health probes. Verify health status:

```bash
docker inspect --format '{{.Name}}: {{.State.Health.Status}}' \
  stratum-database-postgres \
  stratum-database-mongodb \
  stratum-database-nginx
```

The boundary client `stratum-database-nginx` will not start until all database engines report `healthy`, as enforced by `depends_on: condition: service_healthy`.

To test the boundary client's HTTP health probe from within the DMZ network:
```bash
docker run --rm --network stratum_dmz curlimages/curl:latest http://stratum-database-nginx:8080/healthz
```

### 7.2 Online Backup Runbook

Execute backups from within each container to prevent exposing data ports:

**PostgreSQL:**
```bash
docker exec stratum-database-postgres \
  pg_dump -U stratum_admin --all-databases > backups/postgres-$(date +%F).sql
```

**MongoDB:**
```bash
docker exec stratum-database-mongodb \
  mongodump --username "$MONGO_ROOT_USERNAME" \
  --password "$MONGO_ROOT_PASSWORD" \
  --authenticationDatabase admin \
  --archive > backups/mongodb-$(date +%F).archive
```

---

## 8. Security Hardening Controls

### 8.1 Per-Service Controls Matrix

| Control | postgres | mongodb-init-keyfile | mongodb | mongodb-init-replicaset | nginx-database |
|---|---|---|---|---|---|
| Read-only Root FS (`read_only: true`) | Yes | Yes | Yes | Yes (`HOME: /tmp`) | Yes |
| Linux Capabilities Drop (`cap_drop: ALL`) | Yes | Yes (`CHOWN`, `DAC_OVERRIDE`, `FOWNER`) | Yes | Yes (`ALL` dropped) | Yes |
| Explicit Capabilities Added (`cap_add`) | 5 caps | None | 6 caps | None | None |
| No Privilege Escalation (`no-new-privileges`) | Yes | Yes | Yes | Yes | Yes |
| Host Ports Published (`ports`) | None | None | None | None | None |
| Network Isolation | `internal: true` | `internal: true` | `internal: true` | `internal: true` | `internal` + `dmz` |
| Process Ceiling (`pids_limit`) | 150 | Default | 200 | Default | 100 |
| Memory Ceiling (`mem_limit`) | 512 MB | Default | 1 GB | Default | 64 MB |
| Health Check Verification | Yes | Exit 0 | Yes | Exit 0 | Yes |
| Log Rotation (10 MB × 3 files) | Yes | Yes | Yes | Yes | Yes |

### 8.2 Capability Rationale

- **PostgreSQL:** Requires `CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETGID`, and `SETUID` for entrypoint privilege drop from root to postgres UID 70.
- **MongoDB:** Requires `CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETGID`, `SETUID`, and `SETPCAP` for capability set manipulation during non-root drop on modern kernels.
- **Nginx Boundary Client:** Requires **zero** capabilities (`cap_drop: ALL`). Runs entirely as unprivileged user `101:101`.

---

## 9. Design Rationale

1. **Why Layer 4 Boundary Proxy instead of Direct DMZ Exposure:**  
   Exposing database ports directly to `stratum_dmz` allows any compromised web container to directly query and attack database ports. The boundary client terminates connections through a hardened, stateless TCP proxy with zero application logic, reducing lateral movement.
2. **Why `internal: true` on `stratum_database_internal`:**  
   Database engines have no valid reason to contact the public internet. Enforcing `internal: true` at the Docker network level blocks outbound egress at the Linux kernel bridge (`iptables/nftables`), preventing data exfiltration or reverse shells.
3. **Why Automated Init Containers:**  
   Manual setup of replica sets or keyfiles introduces operational human error and breaks CI/CD automated deployments. Transient init containers ensure declarative idempotency on cold start.

---

## 10. Troubleshooting

| Symptom | Probable Cause | Resolution |
|---|---|---|
| `network stratum_dmz declared as external, but could not be found` | `dmz/` component not running | Deploy `dmz/` first |
| `mongodb` container exits immediately on cold start | Keyfile permission error | Verify `mongodb-init-keyfile` ran successfully (`docker compose logs mongodb-init-keyfile`) |
| `mongodb-init-replicaset` logs connection error | MongoDB still booting | The init container will retry automatically; verify MongoDB health status |
| Application connects to MongoDB but transactions fail | Replica Set not active | Run `docker compose logs mongodb-init-replicaset` to verify `rs0` initialization |
| Boundary client returns 404 on `/healthz` | Template render or mount failure | Verify `./nginx/nginx.conf.template` is mounted and `NPM_DMZ_IP` is set in `.env` (`envsubst` renders to `/tmp/nginx.conf`) |

---

## 11. Document Control

| Field | Value |
|---|---|
| Repository | `stratum-core` |
| Component | `database` |
| Architect / Author | Sandra Gabriela Puerto Torres |
| Revision | 3.0.0 |
| Status | Production |
| Classification | Public / Architecture Specification |
| License | Apache-2.0 |