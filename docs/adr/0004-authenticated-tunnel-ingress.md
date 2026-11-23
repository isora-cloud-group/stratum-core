# ADR-0004: Authenticated Edge Tunnels with Zero Host Port Exposure

* **Status:** Amended by [ADR-0006](0006-org-bays-and-central-npm.md) & [ADR-0007](0007-zero-public-ports-and-admin-bind-exceptions.md) *(ingress `cloudflared` relocated per organization to `stratum-org/tunnel/` and `stratum_tunnel` bays; "Zero Host Ports" refined to "Zero Public Ports" with auditable admin/`test` exceptions)*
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
