# Stratum-Core · dmz

> *Isolation by design, not by discipline.*

**Repository:** `stratum-core`
**Component:** `dmz`
**Revision:** 3.0.0
**Status:** Production

---

## 1. Overview

`dmz` is a foundational component of the Stratum platform. It provisions
and maintains `stratum_dmz` (`internal: true`, IPv6 disabled, default `10.201.0.0/26` with
dynamic `ip_range: 10.201.0.32/27`), the isolated internal Docker network (`internal: true`) that serves as the convergence
plane between Central NPM (`gateway/` at fixed `NPM_DMZ_IP=10.201.0.10`), per-organization routers
(`stratum-org`), and the Layer 4 database proxy (`database/`).

> **Zero Applications in `stratum_dmz`:** Business applications **never**
> attach directly to `stratum_dmz`. Workloads reside strictly inside per-organization
> networks (`stratum_${TENANT_ORG}_internal`), private isolated networks (`<app>_internal`),
> or local test bridges (`<app>_test_local`).

External NAT networks (`stratum_tunnel` at `10.201.0.64/26` and optional `stratum_outbound` at
`10.201.0.128/26`, both with `enable_icc=false` and `DOCKER-USER` host firewall rules) are
provisioned alongside DMZ via `../scripts/init-core-networks.sh` so that egress cardinality stays minimal.

## 2. Purpose and Scope

**In scope.**

- Provisioning of the `stratum_dmz` network.
- Maintenance of the network for the lifetime of the platform.
- Documentation of the network's configuration parameters.

**Out of scope.**

- Hosting of any business service.
- Termination of ingress or egress traffic.
- Reverse proxying, load balancing, or routing.
- Management of secrets or credentials.
- Management of certificates or TLS material.

Any addition of services to this component constitutes a deviation from
the Stratum design and is not supported.

## 3. Architecture

### 3.1 Network topology

```mermaid
graph TD
    Gateway["gateway/<br/>stratum-gateway-npm (10.201.0.10)"] -->|HTTP L7 -> Org Routers| DMZ(("stratum_dmz<br/>internal: true, 10.201.0.0/26<br/>ip_range: 10.201.0.32/27"))
    Orgs["stratum-org<br/>nginx-org-boundary"] -->|L4 Egress Only| DMZ
    DMZ --> Anchor["stratum-dmz-anchor (UID 65534)"]
    DMZ --> DB["database/ (stratum-database-nginx / stratum-database-core)<br/>[denies 10.201.0.10]"]
```

`stratum_dmz` is shared strictly among hardened boundary proxies (`gateway/`, `stratum-org`, `database/`). Application workloads cannot reach it directly.

### 3.2 Why `stratum_dmz` enforces `internal: true` and `ip_range`

`stratum_dmz` enforces `internal: true`, `enable_ipv6: false`, and partitions `10.201.0.0/26` into a static range (`10.201.0.2–10.201.0.30`, reserved for pinned DMZ services such as `NPM_DMZ_IP=10.201.0.10`) and a dynamic Docker IPAM range (`ip_range: 10.201.0.32/27`) so dynamic containers never collide with fixed ACL IPs (ADR-0008). Components requiring internet connectivity (`stratum-org/tunnel/` `cloudflared`, or justified `--profile outbound` web apps) receive NAT strictly through dedicated `enable_icc=false` networks filtered by `scripts/stratum-firewall.sh` (`DOCKER-USER`).

### 3.2 Anchor mechanism

Docker Compose does not permit the declaration of a network without at
least one attached service. To satisfy this constraint, the component
deploys a minimal anchor container (`stratum-dmz-anchor`) whose sole
function is to keep the network alive. The anchor executes no
application logic.

## 4. Prerequisites

| Item | Requirement |
|---|---|
| Docker Engine | 24.0 or later |
| Docker Compose | v2.20 or later |
| Operating system | Linux (x86_64 or arm64) |
| Privileges | Ability to create Docker networks |
| Host ports | None required |

## 5. Configuration

### 5.1 Environment variables

| Variable | Required | Default | Description |
|---|---|---|---|
| `STRATUM_DMZ_NETWORK` | No | `stratum_dmz` | Name of the shared DMZ network |
| `STRATUM_DMZ_SUBNET` | No | `10.201.0.0/26` | IPv4 CIDR range of `stratum_dmz` |
| `STRATUM_DMZ_IP_RANGE` | No | `10.201.0.32/27` | Dynamic Docker IPAM sub-range (protects `.2–.30` static IPs) |
| `STRATUM_TUNNEL_NETWORK` | No | `stratum_tunnel` | External tunnel NAT network name (used by `init-core-networks.sh`) |
| `STRATUM_TUNNEL_SUBNET` | No | `10.201.0.64/26` | Tunnel NAT subnet (`enable_icc=false`) |
| `STRATUM_OUTBOUND_NETWORK` | No | `stratum_outbound` | Optional web outbound network name (used by `init-core-networks.sh`) |
| `STRATUM_OUTBOUND_SUBNET` | No | `10.201.0.128/26` | Optional web outbound subnet (`enable_icc=false`) |

### 5.2 Procedure

1. Copy the template:

   ```bash
   cp .env.example .env
   ```

2. Edit `.env` and set values appropriate for the target environment.

3. Restrict file permissions:

   ```bash
   chmod 600 .env
   ```

## 6. Deployment

### 6.1 Order of operations

The component must be deployed before any of its consumers. The
following order is mandatory:

1. `dmz/` — provisions `stratum_dmz`.
2. `gateway/` — consumes `stratum_dmz`.
3. `database/` — consumes `stratum_dmz`.

Deploying a consumer before this component results in the following
error at container startup:

```
network stratum_dmz declared as external, but could not be found
```

### 6.2 Commands

```bash
# Provision the network.
docker compose up -d

# Verify operational state.
docker compose ps

# Inspect logs.
docker compose logs -f

# Decommission (the network persists if consumers remain attached).
docker compose down
```

## 7. Operations

### 7.1 Health verification

The component contains no application service; traditional health
checks are not applicable. Operational verification consists of
confirming the network exists and the anchor is running:

```bash
docker network inspect stratum_dmz
docker inspect --format '{{.State.Status}}' stratum-dmz-anchor
```

### 7.2 Maintenance windows

The component may be restarted at any time without affecting running
consumers. The network persists as long as at least one consumer is
attached.

### 7.3 Update procedure

1. Edit `docker-compose.yml` and update the pinned image version.
2. Apply the change:

   ```bash
   docker compose up -d
   ```

3. Verify the container is running with the expected image.

## 8. Security Controls

The following controls are enforced on the anchor container:

| Control | Configuration | Rationale |
|---|---|---|
| Unprivileged user | `user: "65534:65534"` | Eliminates root within the container |
| Immutable filesystem | `read_only: true` | Prevents persistence of malicious code |
| Capability drop | `cap_drop: ALL` | Removes all Linux capabilities |
| No privilege escalation | `no-new-privileges:true` | Blocks setuid/setgid escalation |
| No published ports | (no `ports:` directive) | No host-level exposure |
| Process limit | `pids_limit: 10` | Prevents fork bombs |
| Memory limit | `mem_limit: 16m` | Prevents resource exhaustion |
| Swap limit | `memswap_limit: 16m` | Prevents swap-based escapes |
| Init process | `init: true` | Proper signal handling and reaping |
| Signal handling | `stop_signal: SIGTERM` | Clean termination |
| Grace period | `stop_grace_period: 5s` | Bounded shutdown window |
| Log rotation | 10 MB × 3 files, compressed | Bounded disk usage |

### 8.1 Recommended hardening for regulated environments

For deployments subject to regulatory oversight, the following
additional controls are recommended:

- Pin the base image by digest rather than by version tag.
- Deploy on a host with a read-only Docker daemon configuration.
- Enable Docker Content Trust or equivalent image signature verification.
- Monitor the container with the host's audit subsystem.

## 9. Design Rationale

**Why a dedicated component for network provisioning.**
Docker Compose does not support declaring a network without an attached
service. Isolating this constraint in a dedicated component prevents
its workaround from contaminating business components. The `dmz`
component is the only place in Stratum where the anchor pattern is
applied.

**Why the anchor executes no logic.**
Any logic executed by the anchor constitutes additional attack surface
without operational benefit. The container's only requirement is to
remain running.

**Why an unprivileged user.**
The anchor requires no elevated privileges. Running as UID/GID 65534
eliminates a class of container escape techniques that depend on
root-level capabilities.

**Why the network enforces `internal: true`.**
`internal: true` prevents any container attached to `stratum_dmz` from opening outbound connections to the internet or host LAN. Components requiring external egress (`cloudflared`, or explicitly approved `--profile outbound` web apps) receive internet access solely through `enable_icc=false` NAT bridges filtered by `scripts/stratum-firewall.sh` (`DOCKER-USER`).

## 10. Troubleshooting

| Symptom | Probable cause | Resolution |
|---|---|---|
| `network stratum_dmz declared as external, but could not be found` | Consumer deployed before this component | Deploy `dmz/` first |
| `Pool overlaps with other one on this address space` | Subnet collision with existing Docker network | Adjust `STRATUM_DMZ_SUBNET` in `.env` |
| Anchor in restart loop | Base image pull failure or incompatible runtime | Inspect `docker compose logs anchor` |
| Network disappears after `down` | No consumers attached | Expected behavior; redeploy to recreate |

## 11. References

- `../../README.md` — repository root.
- `../../SECURITY.md` — repository root.
- `../gateway/README.md` — access layer documentation.
- `../database/README.md` — data layer documentation.

---

**Document control**

| Field | Value |
|---|---|
| Repository | `stratum-core` |
| Component | `dmz` |
| Architect / Author | Sandra Gabriela Puerto Torres |
| Revision | 3.0.0 |
| Status | Production |
| Classification | Public / Architecture Specification |
| License | Apache-2.0 |