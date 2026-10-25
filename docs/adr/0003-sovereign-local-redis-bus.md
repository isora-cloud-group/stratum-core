# ADR-0003: Sovereign Local Redis per Tenant instead of Centralized Redis

* **Status:** Accepted
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-10
* **Technical Domain:** In-Memory Caching, Message Bus & Tenant Isolation

---

## 1. Context and Problem Statement

Modern web workloads (Laravel queues, Overleaf real-time collaborative editing WebSockets, session stores) require in-memory caching and Pub/Sub message brokers (Redis).

In a multi-tenant platform:
1. A centralized Redis instance with shared databases (`db0` to `db15`) lacks strong cryptographic namespace isolation; a bug or command injection in one tenant's application could read or flush session keys of another tenant.
2. Redis Pub/Sub channels are global across the instance.
3. Memory contention: a memory-intensive query or queue spike from Tenant A could trigger the Redis OOM killer, evicting keys or crashing Tenant B.

---

## 2. Decision Outcome

We decided to deploy **Sovereign Local Redis Containers per Organization Island**:
* Each workload stack (e.g., `stratum-app-${TENANT_ORG}-overleaf-redis` or `stratum-app-${TENANT_ORG}-laravel-redis`) provisions its own dedicated Redis instance running inside `stratum_${TENANT_ORG}_internal`.
* The Redis instance enforces a hard memory ceiling (e.g. `--maxmemory 200mb`), `allkeys-lru` eviction policy, and disables high-risk administrative commands (`CONFIG`, `MODULE`, `DEBUG`, `SHUTDOWN`).
* The root filesystem of Redis is mounted `read_only: true`.

---

## 3. Consequences and Trade-offs

### Positive
* **Zero Cross-Tenant Contamination:** Complete isolation of session keys, locks, and Pub/Sub channels.
* **Deterministic Resource Budgeting:** A memory spike in Tenant A cannot affect Tenant B.
* **Lightweight Footprint:** `redis:alpine` idle memory consumption is ~10-15MB RAM per tenant.
