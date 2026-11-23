# Third-Party Notices & Upstream Container Licenses — Stratum Suite

> **Informational Notice — Not Legal Advice:**  
> Stratum itself (the infrastructure orchestration, CLI, Compose templates, and documentation created by Sandra Gabriela Puerto Torres / Isora Cloud Group) is distributed under the **Apache License, Version 2.0 (Apache-2.0)**. When deploying Stratum, operators pull and execute upstream third-party software images from their respective distributors under each project's own license terms.  
>  
> This inventory summarizes the declared upstream licenses for planning and transparency **without offering legal opinions**. Before offering any Stratum deployment as a hosted or commercial managed service to external third parties, review flagged items (`[LEGAL-REVIEW-REQUIRED]`) with qualified intellectual property counsel.

---

## 1. Core Infrastructure & Control Images

| Image / Project | Role in Stratum | Upstream License | Managed Commercial Deployment Flag |
| :--- | :--- | :--- | :--- |
| **`valkey/valkey:8.1-alpine`** | In-memory cache, locks & queues (replaces Redis) | **BSD-3-Clause** (Linux Foundation) | Permissive. Replaces source-available Redis >= 7.4 (RSALv2/SSPLv1/AGPLv3). Retain upstream license notices. |
| **`postgres:16-alpine`** | Relational persistence engine | **PostgreSQL License** (Permissive, MIT/BSD-style) | Permissive. Retain upstream copyright notice. |
| **`mongo:8.0`** | Document store (`rs0`) | **SSPL v1** (Server Side Public License v1) | **[LEGAL-REVIEW-REQUIRED — HIGH]:** SSPL v1 Section 13 imposes copyleft source-release conditions when offering the software's functionality as a third-party hosted/managed service. Review with legal counsel before commercial SaaS/managed offering. |
| **`nginx:1.28-alpine`** | L4 TCP stream proxy (`database/`), org boundary router (`stratum-org`) | **BSD-2-Clause** | Permissive. |
| **`jc21/nginx-proxy-manager:2.12.3`** | Central HTTP/L7 multiplexer & admin panel (`gateway/`) | **MIT License** *(bundles OpenResty / Certbot / Node components under BSD/MIT/Apache/GPLv2+ packages)* | Review bundled Alpine/Certbot packages if redistributing customized images. |
| **`cloudflare/cloudflared:2026.2.0`** | Per-org outbound Zero Trust Tunnel daemon (`stratum-org/tunnel/`) | **Apache-2.0** | Permissive code license; runtime operation requires compliance with Cloudflare Zero Trust Service Terms. |
| **`alpine:3.21`** | Base OS / DMZ network anchor | **MIT** *(runtime system includes GPLv2/LGPL/MPL base utilities such as BusyBox/musl)* | Review standard Alpine/GPL redistribution obligations if publishing derivative binary images. |

---

## 2. Tier 3 Workload Base Images & Applications

| Image / Project | Workload Repository | Upstream License | Managed Commercial Deployment Flag |
| :--- | :--- | :--- | :--- |
| **`serversideup/php:8.4-fpm-nginx-alpine`** | `stratum-laravel` | **GPL-3.0** *(scripts/image definitions per upstream repo; runtime PHP under PHP License 3.01, Alpine/Nginx components)* | Review image redistribution terms if publishing modified container images instead of building locally from upstream. |
| **`composer:2.8`** | `stratum-laravel` (build stage) | **MIT** | Build-time stage only; not present in final runtime image. |
| **`node:22-alpine`** | `stratum-node`, `stratum-laravel` (build) | **MIT** (Node.js) | Permissive runtime/build image. |
| **`python:3.12-slim`** | `stratum-python` | **PSF License 2.0** *(on Debian Bookworm Slim userland)* | Permissive language license; underlying Debian packages carry mixed GPL/MIT/BSD licenses. |
| **`eclipse-temurin:21-jre-alpine`** | `stratum-spring` | **GPLv2 with Classpath Exception** | Classpath Exception permits running proprietary/Apache-2.0 JVM applications on Temurin; review GPL obligations if redistributing the JRE image directly. |
| **`maven:3.9-eclipse-temurin-21-alpine`** | `stratum-spring` (build stage) | **Apache-2.0** + Temurin JRE/JDK | Build-time stage only. |
| **`nextcloud:31-apache`** | `stratum-nextcloud` | **AGPL-3.0** *(core; plugins vary)* | **[LEGAL-REVIEW-REQUIRED — MEDIUM/HIGH]:** Network interaction users receive source rights under AGPL-3.0 if Nextcloud or AGPL apps are modified; commercial branding/managed use is also governed by Nextcloud Trademark Policy. |
| **`sharelatex/sharelatex:5.5.0`** *(Overleaf CE)* | `stratum-overleaf` | **AGPL-3.0** *(plus TeX Live LPPL/GPL/public-domain packages)* | **[LEGAL-REVIEW-REQUIRED — MEDIUM/HIGH]:** Modified SaaS/managed deployments trigger AGPL-3.0 source availability obligations; usage of the Overleaf trademark is governed by Overleaf Trademark Policy. |

---

## 3. Nominative Trademark Fair Use Notice

All references to third-party trademarks (including **Redis®**, which is cited strictly in a nominative sense when documenting historical architecture ADRs or framework client compatibility for **RESP** wire-protocol clients such as `phpredis`, `redis-py`, `ioredis`, or `spring-boot-starter-data-redis`) remain the exclusive property of their respective trademark owners and do not imply endorsement or affiliation.
