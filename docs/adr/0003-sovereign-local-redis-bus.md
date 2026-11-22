# ADR-0003: Sovereign Local Redis per Tenant instead of Centralized Redis

> **`[SUPERSEDED BY ADR-0005 — See 0005-valkey-in-memory-cache-acl.md]`:** *The canonical in-memory engine has migrated from Redis to **Valkey** (`valkey/valkey:8.1-alpine`, BSD-3-Clause) due to upstream Redis licensing changes (RSALv2/SSPLv1/AGPLv3). All isolation guarantees, memory bounds, read-only filesystem constraints, and command restrictions (`CONFIG`, `MODULE`, `DEBUG`, `SHUTDOWN`, enforced via ACL) remain mandatory under Valkey.*

* **Status:** Superseded in part by [ADR-0005](0005-valkey-in-memory-cache-acl.md)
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
* The sovereign Redis instance is provisioned within the Organization Island (`stratum-org`, under the `cache` profile) running inside `stratum_${TENANT_ORG}_internal`. It serves as the unified, isolated in-memory broker and event bus for all workloads belonging to that tenant, eliminating wasteful duplication while preserving absolute multi-tenant isolation.
* Individual workload stacks (`stratum-laravel`, `stratum-overleaf`, `stratum-node`, `stratum-spring`, `stratum-python`) connect directly to `redis:6379` in production, and retain an optional `standalone` profile to spin up a local instance during isolated developer testing.
* The Redis instance enforces a hard memory ceiling (e.g. `--maxmemory 256mb`), `allkeys-lru` or `volatile-lru` eviction policy, and disables high-risk administrative commands (`CONFIG`, `MODULE`, `DEBUG`, `SHUTDOWN`).
* The root filesystem of Redis is mounted `read_only: true`.

---

## 3. Consequences and Trade-offs

### Positive
* **Zero Cross-Tenant Contamination:** Complete isolation of session keys, locks, and Pub/Sub channels.
* **Deterministic Resource Budgeting:** A memory spike in Tenant A cannot affect Tenant B.
* **Lightweight Footprint:** `redis:alpine` idle memory consumption is ~10-15MB RAM per tenant.
