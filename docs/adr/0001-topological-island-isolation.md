# ADR-0001: Topological Island Isolation instead of Shared Host Bridge

* **Status:** Accepted
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-10
* **Technical Domain:** Network Architecture & Multi-Tenant Security

---

## 1. Context and Problem Statement

When hosting containerized applications for multiple independent client organizations on a single server, operators traditionally face three structural dilemmas:
1. **Flat Bridge Exposure:** Default Docker bridge networks allow any compromised container to scan and attack neighboring containers on the same subnet.
2. **Port Collisions:** Multiple tenants running standard web workloads compete for physical host ports (`80`, `443`), leading to brittle port-forwarding workarounds.
3. **Reliance on Discipline:** Enforcing tenant boundaries via firewall scripts or application-level rules fails when an operator makes a syntax error or omits a rule.

How should Stratum enforce tenant boundaries without requiring dedicated physical hosts or oversized cloud VPC budgets?

---

## 2. Decision Outcome

We decided to implement **Topological Island Isolation**:
* Each organization is assigned a dedicated, sovereign virtual bridge network named `stratum_${TENANT_ORG}_internal` marked with `internal: true`.
* Application workloads run strictly inside their tenant's internal network with **zero direct attachment to the shared DMZ** (`stratum_dmz`) and **zero published host ports** (`0.0.0.0` or `127.0.0.1`).
* Communication between the DMZ and tenant workloads is mediated exclusively through a **dual-homed Layer 7 Boundary Router** (`stratum-org`), which alone has interfaces in both `stratum_dmz` and `stratum_${TENANT_ORG}_internal`.

---

## 3. Considered Options

* **Option A: Single Shared Docker Bridge with iptables rules.** (Rejected: brittle, easily bypassed by Docker daemon restarts, prone to operator error).
* **Option B: Separate VPS per client.** (Rejected: economically unviable for small organizations and agencies, high idle resource overhead).
* **Option C: Topological Island Isolation with dual-homed boundary proxies.** (Selected: enforces separation at the Linux network namespace level by design).

---

## 4. Consequences and Trade-offs

### Positive
* **Defense in Depth:** Even if a tenant application container is compromised, the attacker cannot reach neighbor tenant networks or the DMZ.
* **Predictable Topology:** Network policies are declarative and defined in Docker Compose specifications.

### Negative / Mitigations
* Requires one lightweight Nginx proxy container per organization (~15MB RAM), which is negligible compared to the isolation gain.
