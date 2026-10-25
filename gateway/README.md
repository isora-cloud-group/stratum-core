# Stratum-Core · gateway

> *Isolation by design, not by discipline.*

**Repository:** `stratum-core`  
**Component:** `gateway`  
**Revision:** 2.0.0  
**Status:** Production  

---

## 1. Overview

`gateway` is the access layer of the Stratum platform. It serves as the sole point of contact between external networks and the platform. All inbound traffic is received exclusively through authenticated, outbound-initiated Cloudflare Zero-Trust Tunnels and distributed to internal boundary clients and consumer applications across the shared network `stratum_dmz`.

The component hosts:
1. **`npm` (Nginx Proxy Manager):** Acts as the central ingress reverse proxy and demultiplexer, terminating inbound HTTP/HTTPS traffic from `gateway_internal`, managing host routes, and forwarding requests across `stratum_dmz` to tenant organization boundary proxies based on hostname headers.
2. **`stratum_gateway_internal`:** High-performance internal bridge network where sovereign tenant organization tunnels (`stratum-tunnel-<org>`), hosted inside `/opt/<ORG>/stratum-org`, attach dynamically to deliver ingress traffic directly to NPM on port 80 without touching or restarting the platform core.

---

## 2. Purpose and Scope

**In scope.**

- Centralized Layer 7 HTTP/HTTPS reverse proxying and host-header demultiplexing to the Stratum DMZ.
- Automated management and renewal of TLS certificates.
- Enforcing network segmentation: preventing ingress tunnels from accessing DMZ workloads directly.
- Zero-restart core platform: tenant organization tunnels onboard dynamically without modifying this gateway.

**Out of scope.**

- Direct termination or processing of business logic.
- Direct connectivity to persistence engines (responsibility of `database`).
- Provisioning or managing shared platform networks (responsibility of `dmz`).
- Publishing open inbound ports (`80`, `443`, or database ports) on the host interface.

---

## 3. Architecture

### 3.1 Network Topology & Multi-Tenant Ingress

```mermaid
graph LR
    subgraph Edge ["Cloudflare Zero Trust Ingress"]
        EdgeOrg["Tenant Tunnels<br/>(Client Cloudflare Accounts)"]
    end

    subgraph CoreGateway ["stratum-core/gateway (Central Ingress Multiplexer)"]
        NPM["Nginx Proxy Manager<br/>(stratum-gateway-npm)"]
        NetGW(("stratum_gateway_internal<br/>(Bridge Network)"))
        NPM --- NetGW
    end

    subgraph OrgIslands ["Tenant Organization Islands (/opt/<ORG>/stratum-org)"]
        subgraph IslandA ["Organization A (e.g., ICG)"]
            TunnelA["stratum-tunnel-ICG<br/>(cloudflared in org island)"]
            ProxyA["stratum-org-ICG-nginx<br/>(L7 Boundary Proxy)"]
        end
        subgraph IslandB ["Organization B (e.g., SGPT)"]
            TunnelB["stratum-tunnel-SGPT<br/>(cloudflared in org island)"]
            ProxyB["stratum-org-SGPT-nginx<br/>(L7 Boundary Proxy)"]
        end
    end

    EdgeOrg -.->|Outbound Tunnel| TunnelA
    EdgeOrg -.->|Outbound Tunnel| TunnelB

    TunnelA -->|Delivers Traffic| NetGW
    TunnelB -->|Delivers Traffic| NetGW

    DMZ(("stratum_dmz<br/>(Platform DMZ)"))
    NPM -->|Route by Host Header| DMZ

    DMZ --> ProxyA
    DMZ --> ProxyB

    classDef core fill:#1e293b,stroke:#38bdf8,stroke-width:2px,color:#fff;
    classDef dmz fill:#0f172a,stroke:#f59e0b,stroke-width:2px,color:#fff;
    classDef org fill:#0f172a,stroke:#10b981,stroke-width:2px,color:#fff;
    classDef edge fill:#f59e0b,stroke:#b45309,stroke-width:2px,color:#000;

    class EdgePlat,EdgeOrg edge;
    class CF_Plat,NPM,NetGW core;
    class DMZ dmz;
    class TunnelA,ProxyA,TunnelB,ProxyB org;
```

### 3.2 Network Segmentation & Strict Lateral Movement Prevention

| Network | Type | Connectivity | Security Perimeter |
|---|---|---|---|
| `stratum_gateway_internal` | Bridge (egress permitted) | `npm` (gateway) and tenant tunnels (`stratum-tunnel-<org>`) | Ingress tunnel transport. Strictly isolates tunnels from application workloads. |
| `stratum_dmz` | External bridge | `npm` and all organization boundary clients (`stratum-org-*-nginx`) | Convergence distribution zone. |

> [!IMPORTANT]
> **Zero Direct DMZ Connectivity for Tunnels:**  
> In revision 1.2.1, `cloudflared` services are attached **strictly and exclusively** to `gateway_internal`. They have **zero** connectivity to `stratum_dmz`.  
> All ingress traffic is forced through `npm`, ensuring that TLS termination, host routing, WAF rules, and logging cannot be bypassed by an attacker attempting lateral movement through the edge tunnel.

### 3.3 Egress Requirement

`stratum_gateway_internal` is deliberately **not** marked with `internal: true`. Outbound egress is technically required so `cloudflared` can establish and maintain its persistent outbound WebSocket/QUIC connections to Cloudflare edge data centers.

---

## 4. Prerequisites

| Item | Requirement |
|---|---|
| Docker Engine | 24.0 or later |
| Docker Compose | v2.20 or later |
| Operating system | Linux (x86_64 or arm64) |
| `dmz` component | Deployed and operational (provisions `stratum_dmz`) |

---

## 5. Configuration

### 5.1 Environment Variables

| Variable | Required | Default | Description |
|---|---|---|---|
| `STRATUM_DMZ_NETWORK` | No | `stratum_dmz` | Name of the shared DMZ network provisioned by `dmz/` |
| `TZ` | No | `America/Bogota` | System time zone for container logs |

### 5.2 Deployment Procedure

1. Copy the template:
   ```bash
   cp .env.example .env
   ```

2. Enforce strict permissions:
   ```bash
   chmod 600 .env
   ```

---

## 6. Deployment Runbook

### 6.1 Order of Operations

1. `dmz/` — provisions `stratum_dmz`.
2. `gateway/` (this component) — connects to `stratum_dmz` and initializes `stratum_gateway_internal`.
3. `database/` — connects to `stratum_dmz`.
4. Tenant Organization Islands (`/opt/<ORG>/stratum-org`) — onboard dynamically.

### 6.2 Deployment Commands

```bash
# Launch the platform gateway (boots NPM)
docker compose up -d

# Verify container is operational
docker compose ps

# Inspect real-time gateway logs
docker compose logs -f
```

### 6.3 Dynamic Multi-Tenant Organization Onboarding

In accordance with Stratum's zero-blast-radius architecture:

**Tenant organization tunnels DO NOT modify or redeploy this gateway core.**

When onboarding a new client organization (e.g., `ICG`):
1. Initialize the tenant's sovereign island in `/opt/ICG/stratum-org/`.
2. Populate the tenant's Cloudflare Zero Trust token in `/opt/ICG/stratum-org/.env`:
   ```dotenv
   TENANT_ORG=ICG
   CF_TUNNEL_TOKEN=eyJh...
   ```
3. Launch the organization island:
   ```bash
   cd /opt/ICG/stratum-org && docker compose up -d
   ```
   The tenant's tunnel container (`stratum-tunnel-ICG`) automatically connects to `stratum_gateway_internal` via `external: true`, delivering traffic to NPM with **zero restarts of the platform core**.

---

## 7. Operations

### 7.1 Administrative Access (NPM GUI)

The Nginx Proxy Manager administrative GUI is bound strictly to `127.0.0.1:81`. It is never exposed to public networks. Access requires an authenticated SSH tunnel:

```bash
ssh -L 81:127.0.0.1:81 user@host-vps
```

Then access `http://localhost:81` in your local browser.

### 7.2 Health Verification

Verify that NPM is healthy:

```bash
docker inspect --format '{{.Name}}: {{.State.Health.Status}}' stratum-gateway-npm
```

---

## 8. Security Hardening Controls

### 8.1 Per-Service Controls Matrix

| Control | npm |
|---|---|
| Read-only Root Filesystem (`read_only: true`) | No (upstream s6 runtime writes) |
| Linux Capabilities Dropped (`cap_drop: ALL`) | Yes |
| Explicit Capabilities Added (`cap_add`) | 6 capabilities (`CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETGID`, `SETUID`, `NET_BIND_SERVICE`) |
| No Privilege Escalation (`no-new-privileges: true`) | Yes |
| Unprivileged Execution User | No (s6-overlay drops privileges internally) |
| Host Published Ports | `127.0.0.1:81:81` (Loopback only) |
| Process Ceiling (`pids_limit`) | 200 |
| Memory Ceiling (`mem_limit`) | 512 MB |
| Init Process (`init: true`) | No (managed by s6-overlay PID 1) |
| Structured Log Rotation (10 MB × 3 files) | Yes |

---

## 9. Design Rationale

1. **Why Pure L7 Multiplexing at Core:**  
   By delegating tunnels to sovereign organization islands, the platform gateway acts purely as an internal Layer 7 multiplexer. Adding or modifying tenant tunnels never causes downtime or restarts for other tenants.
2. **Why Tunnels Do Not Connect to DMZ:**  
   Sovereign tunnels forward traffic strictly to `npm` via `stratum_gateway_internal`. Keeping tunnels disconnected from `stratum_dmz` ensures that compromised edge configurations cannot directly probe backend apps or database boundary proxies.
3. **Why Loopback-Only for Port 81:**  
   The reverse-proxy management panel is restricted to `127.0.0.1:81` at the container port-binding layer, making it impossible to access without authenticated SSH access to the host.

---

## 10. Troubleshooting

| Symptom | Probable Cause | Resolution |
|---|---|---|
| `network stratum_dmz declared as external, but could not be found` | `dmz/` not running | Deploy `dmz/` before starting `gateway/` |
| `npm` reports unhealthy | `/bin/check-health` missing or slow start | Check `docker compose logs npm` and verify initialization period |
| Ingress traffic returns HTTP 502 Bad Gateway | Target organization boundary proxy not running in DMZ | Verify target boundary container is running and attached to `stratum_dmz` |

---

## 11. Document Control

| Field | Value |
|---|---|
| Repository | `stratum-core` |
| Component | `gateway` |
| Architect / Author | Sandra Gabriela Puerto Torres |
| Revision | 2.0.0 |
| Status | Production |
| Classification | Public / Architecture Specification |
| License | FSL-1.1-Apache-2.0 |