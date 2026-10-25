# ADR-0002: Layer 4 TCP Stream Proxy for Shared Persistence

* **Status:** Accepted
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-10
* **Technical Domain:** Persistence & Database Boundary Architecture

---

## 1. Context and Problem Statement

Stratum hosts centralized persistence engines (PostgreSQL 16, MongoDB 7.0) to avoid running redundant database instances per tenant while optimizing host RAM.

However:
1. Attaching database engines directly to the shared `stratum_dmz` allows any container attached to the DMZ to initiate raw TCP scans against database ports.
2. Publishing database ports to the host interface (`5432`, `27017`) exposes persistence to the public internet or requires complex host-level firewall rules.

How can tenant workloads securely reach database engines without attaching database containers directly to the untrusted DMZ?

---

## 2. Decision Outcome

We decided to implement the **Layer 4 TCP Stream Proxy Pattern** (`stratum-database-nginx`):
* The database engines live exclusively on an internal isolated bridge network (`stratum_database_internal`, `internal: true`) with **zero external routing**.
* A hardened Nginx boundary container acts as a dual-homed Layer 4 TCP Stream Proxy (using Nginx's `stream { ... }` module).
* The proxy listens on `stratum_dmz` and forwards raw TCP streams to the database engines inside `stratum_database_internal`.
* The proxy does not inspect or alter payloads, preserving TLS in transit and native database wire protocols.

---

## 3. Considered Options

* **Option A: Direct attachment of database engines to `stratum_dmz`.** (Rejected: exposes engines directly to the DMZ network namespace).
* **Option B: One database instance per organization island.** (Rejected: unsustainable RAM and disk footprint on mid-tier servers).
* **Option C: Layer 4 Stream Boundary Proxy.** (Selected: provides topological isolation with near-zero latency overhead).

---

## 4. Consequences and Trade-offs

### Positive
* Database daemon ports remain strictly unexposed on host interfaces.
* Single convergence point for access logging and connection throttling.
* Nginx stream forwarding introduces negligible CPU and sub-millisecond latency overhead.
