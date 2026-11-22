# ADR-0005: Migration from Redis to Sovereign Valkey (BSD-3-Clause) with ACL Hardening

* **Status:** Accepted *(Supersedes the cache engine choice in [ADR-0003](0003-sovereign-local-redis-bus.md))*
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-11
* **Technical Domain:** In-Memory Caching, Licensing Governance & Tenant Isolation

---

## 1. Context and Problem Statement

In [ADR-0003](0003-sovereign-local-redis-bus.md), Stratum standardized dedicated per-tenant in-memory instances for session locks, application cache, and asynchronous queues. However, starting in March 2024 (Redis 7.4+ and Redis 8.x), upstream Redis adopted dual non-OSI source-available licensing (**RSALv2 / SSPLv1**, plus **AGPLv3** in Redis 8), imposing commercial restrictions on managed and hosted multi-tenant platforms. Additionally, running `:latest` tags caused silent drift toward Redis 8.x across unpinned descriptors.

How should Stratum maintain wire-protocol compatibility across Laravel (`phpredis`), Python (`redis-py`/Celery), Node (`ioredis`/`redis`), Spring (`Lettuce`), Nextcloud (`notify_push`), and Overleaf without upstream source-available licensing conflicts?

---

## 2. Decision Outcome

We decided to **migrate all sovereign cache and queue broker containers across the entire Stratum suite from Redis to Valkey** (`valkey/valkey:8.1-alpine`, Linux Foundation / **BSD-3-Clause**):

* Image configuration is parameterized strictly via `.env` variables (`STRATUM_CACHE_IMAGE=valkey/valkey`, `STRATUM_CACHE_VERSION=8.1-alpine`, optional digest pinning; Valkey does not use "LTS" naming, so supported minor releases are pinned explicitly).
* Non-root runtime executes under the image-native unprivileged `valkey` user (`UID 999 / GID 1000`; note that `redis:redis` does not exist in `valkey:8.1-alpine`).
* Root filesystem remains immutable (`read_only: true`) with `cap_drop: [ALL]`, `no-new-privileges:true`, `--maxmemory`, and `--maxmemory-policy allkeys-lru` preserved from ADR-0003.
* **ACL Hardening (`--aclfile`) vs `--rename-command`:** High-risk administrative commands (`CONFIG`, `MODULE`, `DEBUG`, `SHUTDOWN`, `ACL`, `SAVE`, `BGSAVE`, `BGREWRITEAOF`, `REPLICAOF`, `SLAVEOF`) are disabled via a generated `users.acl` (`chmod 600`) loaded with `--aclfile`, avoiding secret exposure in process command-line arguments (`ps aux` / `docker inspect`).
* **Healthchecks:** Executed using `valkey-cli ping` with `REDISCLI_AUTH` in environment variables (verified in `valkey 8.1.12` that `VALKEYCLI_AUTH` is not read by `valkey-cli`).
* **Operational Migration Rule:** Active queues and ephemeral locks must be drained/flushed cleanly prior to switching a tenant or workload container from Redis to Valkey (`--save "" --appendonly no`).

---

## 3. Considered Options

* **Option A: Retain Redis 7.2.x legacy frozen tags.** (Rejected: end-of-life security risk over time; risk of unpinned upgrades crossing into RSALv2/SSPLv1).
* **Option B: Migrate to Valkey 8.1 (`valkey/valkey:8.1-alpine`) under BSD-3-Clause with `--aclfile`.** (Selected: permissive OSI-approved license, drop-in RESP wire compatibility, active upstream maintenance).

---

## 4. Consequences and Trade-offs

### Positive
* Eliminates RSALv2/SSPLv1 uncertainty from the in-memory broker tier across both self-hosted and commercial managed deployments.
* Improves process hygiene by replacing `--requirepass` CLI arguments with `--aclfile` permission checks.

### Nominal Compatibility Note
* Residual framework variables (`REDIS_CLIENT`, `SPRING_DATA_REDIS_*`, `REDISCLI_AUTH`, `OVERLEAF_REDIS_*`) remain in client environments purely as **nominative references** to wire-protocol compatibility with RESP2/RESP3 when connecting to Valkey.
