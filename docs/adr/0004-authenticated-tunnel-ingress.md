# ADR-0004: Authenticated Edge Tunnels with Zero Host Port Exposure

> **`[UPDATED BY ADR-0006 & ADR-0007]`:** *The perimeter ingress principle transitions formally to **«Zero Public Ports»** (strict prohibition of `0.0.0.0` bindings), admitting audited exceptions strictly for `NPM_ADMIN_BIND` (loopback, Tailscale `100.64.0.0/10`, or tunnel-only override in `unique-org`) and loopback `127.0.0.1` in `standalone` development mode. See [ADR-0006](0006-five-scenarios-and-unique-org-gatekeeper.md) and [ADR-0007](0007-zero-public-ports-and-admin-bind-exceptions.md).*

* **Status:** Accepted (Amended by [ADR-0006](0006-five-scenarios-and-unique-org-gatekeeper.md) and [ADR-0007](0007-zero-public-ports-and-admin-bind-exceptions.md))
* **Deciders:** Sandra Gabriela Puerto Torres
* **Date:** 2026-10
* **Technical Domain:** Edge Ingress & Network Perimeter

---

## 1. Context and Problem Statement

Traditional internet-facing web servers publish TCP ports `80` and `443` directly to the host's public IP address (`0.0.0.0`). This exposes the host operating system and web server to automated volumetric port scanning, SSH brute-forcing, zero-day HTTP parser attacks, and DDoS flooding.

In multi-organization hosting, publishing host ports also requires managing TLS certificates across domains on the local server.

---

## 2. Decision Outcome

We decided that **Stratum-Core shall publish zero application ports on physical host network interfaces**:
* All inbound ingress traffic arrives via outbound authenticated Cloudflare Zero Trust Tunnels (`cloudflared`).
* The tunnel daemon initiates encrypted outbound connections (QUIC / HTTP/2 over TLS 1.3) to Cloudflare edge nodes.
* No inbound firewall ports (`80`, `443`) need to be open on the host.
* Edge security controls (DDoS protection, Web Application Firewall, Cloudflare Access IdP / SSO) terminate at the edge before traffic enters the host.
* Each organization can manage its own sovereign tunnel token and edge policies.

---

## 3. Consequences and Trade-offs

### Positive
* **Zero Public Attack Surface:** Automated internet scanners find closed or filtered ports on the host.
* **Dynamic IP Resilience:** The server can change public IPs or operate behind NAT/firewalls without DNS reconfiguration.
* **Decoupled TLS Management:** Edge certificates are automated; host complexity is reduced.
