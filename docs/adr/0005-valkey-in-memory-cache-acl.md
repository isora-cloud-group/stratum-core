# ADR-0005: Migration from Redis to Sovereign Valkey 8.1 (BSD-3-Clause) with ACL Hardening

* **Status:** Accepted *(Supersedes the cache engine choice in [ADR-0003](0003-sovereign-local-redis-bus.md))*
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-11
* **Technical Domain:** In-Memory Caching, Licensing Governance & Tenant Isolation

---

## 1. Context and Problem Statement

In [ADR-0003](0003-sovereign-local-redis-bus.md), Stratum standardized sovereign in-memory instances for session locks, application cache, and asynchronous queues. Starting in March 2024 (Redis 7.4+ and 8.x), upstream Redis adopted dual non-OSI source-available licensing (**RSALv2 / SSPLv1**, plus **AGPLv3** in Redis 8), imposing commercial restrictions on managed and hosted multi-tenant platforms. Furthermore, multiple delegated applications within the same organization share that organization's sovereign in-memory bus, so password-only `--requirepass` authentication without key/channel prefix ACLs leaves keys exposed across sibling workloads.

How should Stratum maintain RESP wire-protocol compatibility across Laravel (`phpredis`), Python (`redis-py`/Celery), Node (`ioredis`/`redis`), Spring (`Lettuce`), Nextcloud (`notify_push`), and Overleaf without upstream source-available licensing conflicts, while enforcing least-privilege per-service isolation inside an organization?

---

## 2. Decision Outcome

We decided to **migrate all sovereign cache and queue broker containers across the entire Stratum suite from Redis to Valkey 8.1** (`valkey/valkey:8.1-alpine`, Linux Foundation / **BSD-3-Clause**, upstream security support confirmed through 2028; minor pinned with Renovate digest updates):

* **Explicit Pinning:** Images are parameterized strictly via `.env` variables (`STRATUM_CACHE_IMAGE=valkey/valkey`, `STRATUM_CACHE_VERSION=8.1-alpine`). No `:latest` tags are allowed.
* **Non-Root Hardening:** Containers execute under the image-native unprivileged `valkey` user (`UID 999 / GID 1000`), `read_only: true` root filesystem, `cap_drop: [ALL]`, `security_opt: [no-new-privileges:true]`, `--maxmemory`, and `--maxmemory-policy allkeys-lru`.
* **Per-Service ACL (`--aclfile /etc/valkey/users.acl`):** Secret credentials and restrictions live in `chmod 600` ACL files (never in process CLI arguments) and are hot-reloaded with `ACL LOAD`:
  * Default user disabled: `user default off`
  * Healthcheck user least-privilege with strict left-to-right rule precedence: `user healthcheck on ><pw> -@all +ping` *(Note: Valkey evaluates ACL rules left-to-right; `+ping -@all` would strip `+ping`, so `-@all +ping` is mandatory.)*
  * Per-workload account (in `stratum-org` delegated bus): `user <org>_<svc> on ><pw> ~<org>_<svc>:* &<org>_<svc>:* +@all -@dangerous -acl -config -module -debug -shutdown -flushall -flushdb -save -bgsave -bgrewriteaof -replicaof -slaveof -keys`
* **Client Prefix Enforcement:**
  * Laravel (`phpredis`): `OPT_PREFIX` + array ACL `auth([user, pass])`.
  * Python / Celery (`delegated`): `broker_transport_options={"global_keyprefix": "<org>_<app>:"}` plus `worker_enable_remote_control=False`, `worker_send_task_events=False`, and worker flags `--without-gossip --without-mingle --without-heartbeat` so Kombu never accesses unprefixed `*.pidbox` / `celeryev.*` pubsub channels. Workloads requiring interactive Celery remote control/events must run in `--profile isolated`.
  * Node (`node-redis`) & Spring (`Lettuce`): explicit ACL `username`/`password` plus strict `<org>_<app>:` key prefixing.
* **Healthchecks:** Execute `valkey-cli --user healthcheck --no-auth-warning -a "$VALKEY_HEALTHCHECK_PASSWORD" ping` (note `valkey-cli` checks `REDISCLI_AUTH` only for single-password auth, whereas explicit `--user healthcheck` avoids exposing root ACLs).
* **Operational Migration Rule:** Active queues and ephemeral locks must be drained cleanly prior to switching a deployment from legacy Redis to Valkey (`--save "" --appendonly no`).

---

## 3. Considered Options

* **Option A: Retain Redis 7.2.x legacy tags.** (Rejected: approaching EOL security risk and drift risk toward RSALv2/SSPLv1).
* **Option B: Shared Valkey without prefix ACLs (`--requirepass` only).** (Rejected: allows one delegated workload in an org to read or flush another workload's session/cache keys).
* **Option C: Migrate to Valkey 8.1 (`valkey/valkey:8.1-alpine`, BSD-3-Clause) with strict per-service `--aclfile` key & pubsub prefixing.** (Selected: permissive OSI license, live ACL hot-reload via `stratum db`, verified across PHP `phpredis` and Celery/Kombu).

---

## 4. Consequences and Trade-offs

### Positive
* Eliminates RSALv2/SSPLv1 licensing exposure across self-hosted and managed commercial hosting.
* Enforces cryptographic per-service namespace isolation (`~<org>_<svc>:* &<org>_<svc>:*`) inside each organization's shared Valkey instance.
* Keeps dangerous admin commands completely inaccessible to workload containers.

### Nominal Compatibility & Operational Notes
* Legacy framework variable names (`REDIS_CLIENT`, `SPRING_DATA_REDIS_*`, `OVERLEAF_REDIS_*`) remain solely as **nominative RESP wire-protocol compatibility keys**; container runtimes connect exclusively to Valkey 8.1.
* Celery setups needing pidbox/events (`Flower`, remote control broadcast) must use `isolated` or `test` profiles where each app owns its dedicated Valkey instance.
