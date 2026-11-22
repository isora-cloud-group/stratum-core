# DISEÑO-UNIQUE-ORG — Arquitectura de 5 Escenarios, Modo `unique-org`, Migración a Valkey y Endurecimiento Integral

> **«Aislamiento por diseño, no por disciplina»**  
> *(“Isolation by design, not by discipline”)*  
>  
> **Repositorio destino:** `stratum-core` · **Fase:** A (Solo Diseño — cero modificaciones en código)  
> **Fecha:** `2026-11-22` · **Versión objetivo de diseño:** `v3.0.0-draft`  
> **Entorno verificado:** Docker Engine `29.9.3` · Docker Compose `v5.7.0`  
> **Autoría y Arquitectura:** Sandra Gabriela Puerto Torres (SGPT) · **Distribuidor:** Isora Cloud Group (ICG)

---

## 0. Resumen Ejecutivo y Conteo Real de Repositorios

Este documento define el diseño arquitectónico completo de la evolución de la suite **Stratum** hacia:
1. **Cinco escenarios explícitos de despliegue** gobernados por perfiles aditivos de Docker Compose (`multi-org`, `multi-org-dedicated`, `unique-org`, `unique-org-dedicated` y `standalone`), eliminando servicios dependientes de escenario sin `profiles:`.
2. **El modo mono-organización (`unique-org`)** integrado como perfil dentro de `stratum-core/gateway` (con `cloudflared` y portero dinámico `stratum-apps-gatekeeper`), sin crear repositorios adicionales.
3. **Aislamiento estricto por namespaces de red Linux y firewall del kernel (`DOCKER-USER`)** mediante redes especializadas (`stratum_egress`, `gateway_internal`, `stratum_dmz`, `stratum_database_internal`/`blind`, `stratum_applications`, `stratum_${TENANT_ORG}_ingress` y `stratum_outbound` opcional). *(Nota terminológica: en toda la suite se evita el término "aislamiento físico"; el aislamiento es por namespaces de red del kernel y reglas `netfilter`/`DOCKER-USER`.)*
4. **Migración de Redis a Valkey** (`valkey/valkey:8.1-alpine`), nuevas reglas de contratos en `stratum-cli`/`stratum doctor`, gobernanza de licencias de terceros (`THIRD-PARTY-NOTICES.md`) y transición terminológica de «Zero Host Ports» a **«Zero Public Ports»**.

### Verificación del Conteo Real de Repositorios (10 locales vs. 11 mencionados)

Al inspeccionar el espacio de trabajo local (`c:\Users\sandra.puerto\develop\ICG\`) y la documentación central de `stratum-hub`:
- En `stratum-hub/README.md` (líneas 142–154) y `stratum-hub/COMPATIBILITY_MATRIX.md` (líneas 11–19) se declaran exactamente **10 repositorios** de la suite Stratum:
  1. Núcleo y control (3): `stratum-core`, `stratum-cli`, `stratum-org`.
  2. Cargas de trabajo Tier 3 (6): `stratum-laravel`, `stratum-python`, `stratum-node`, `stratum-spring`, `stratum-nextcloud`, `overleaf-stratum` (clonado localmente en `stratum-overleaf/`).
  3. Documentación central (1): `stratum-hub`.
- En el directorio padre `c:\Users\sandra.puerto\develop\ICG\` existen además el repositorio **`Sentinel-IT`** (remoto `git@github.com:sandra-puerto/Sentinel-IT.git`, agente/instalador PowerShell para Windows que no figura en `stratum-hub`) y las carpetas locales `.vscode/` y `tests/`.
- **Qué no se verificó:** no se consultó la API remota de la organización GitHub `isora-cloud-group` para comprobar si existe un 11.º repositorio no clonado localmente (por ejemplo, `.github` institucional o una séptima carga de trabajo). **Se solicita confirmación a la arquitecta** antes de la Fase B sobre si el conteo oficial de la suite Stratum es **10** (los listados en `stratum-hub`) o **11** (incluyendo algún repo adicional).

---

## 1. Estado Actual Verificado (Redes, Perfiles y Puertos)

Estado observado directamente leyendo los 10 `docker-compose.yml` existentes y ejecutando comandos de verificación:

| Archivo Compose | Servicios sin `profiles:` | `profiles:` existentes | Redes declaradas | `internal: true` | Puertos publicados hoy |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `stratum-core/dmz/docker-compose.yml` | `anchor` (`alpine:latest`) | Ninguno | Crea `stratum_dmz` (`ipam: 172.16.0.0/24`) | **No** (falta) | Ninguno |
| `stratum-core/gateway/docker-compose.yml` | `npm` (`jc21/nginx-proxy-manager:latest`) | Ninguno | Crea `gateway_internal` (`stratum_gateway_internal`); consume `stratum_dmz` (`external: true`) | **No** en `gateway_internal` | `127.0.0.1:81:81` (hardcodeado) |
| `stratum-core/database/docker-compose.yml` | `postgres`, `mongodb-init-keyfile`, `mongodb`, `mongodb-init-replicaset`, `nginx-database` | Ninguno | Crea `database_internal` (`stratum_database_internal`); consume `stratum_dmz` (`external: true`) | **Sí** en `database_internal` | Ninguno |
| `stratum-org/docker-compose.yml` | `nginx-org-boundary` | `tunnel`/`all` (`cloudflared`), `cache`/`all` (`redis`), `relational`/`dedicated-db`/`all` (`postgres`), `document`/`dedicated-db`/`all` (`mongodb`) | Crea `org_internal` (`stratum_${TENANT_ORG}_internal`); consume `stratum_dmz` y `gateway_internal` (`external: true`) | **Sí** en `org_internal` | Ninguno |
| `stratum-laravel/docker-compose.yml` | `app` | `worker`/`all` (`worker`), `standalone`/`all` (`postgres`, `redis`) | `tenant_network` (`external: true`) | No crea red local | Comentado (`ports:` inactivo) |
| `stratum-python/docker-compose.yml` | `app` | `worker`/`all` (`worker`), `standalone`/`all` (`postgres`, `redis`) | `tenant_network` (`external: true`) | No crea red local | Comentado (`ports:` inactivo) |
| `stratum-node/docker-compose.yml` | `app` | `standalone` (`redis`) *(sin `postgres`/`mongo` propio)* | `tenant_network` (`external: true`) | No crea red local | Comentado (`ports:` inactivo) |
| `stratum-spring/docker-compose.yml` | `app` | `standalone`/`all` (`postgres`, `redis`) | `tenant_network` (`external: true`) | No crea red local | Comentado (`ports:` inactivo) |
| `stratum-nextcloud/docker-compose.yml` | `app`, `cron`, `push` | `standalone`/`all` (`postgres`, `redis`) | `tenant_network` (`external: true`) | No crea red local | Comentado (`ports:` inactivo) |
| `stratum-overleaf/docker-compose.yml` | `sharelatex` | `standalone` (`redis`, `mongo`, `mongo-init`) | `tenant_network` (`external: true`) | No crea red local | Comentado (`ports:` inactivo) |

### Verificaciones Adicionales sobre el Estado Actual
- **Combinación inválida `external: true` + `internal: true`:** verificado en los 10 `docker-compose.yml`; actualmente **ninguno** combina ambas directivas en la misma red. La regla se mantendrá estrictamente en Fase B (`internal: true` se declara **únicamente** donde se crea la red; los consumidores usan solo `external: true` y `name:`).
- **Aclaración sobre `stratum-database-core`:** en `stratum-core/database/docker-compose.yml` (líneas 309–326) **no** existe un contenedor llamado `stratum-database-core`. El contenedor del proxy L4 se llama `stratum-database-nginx` (servicio `nginx-database`), y **`stratum-database-core` es su alias de red dentro de `stratum_dmz`**.
- **Configuración actual de Replica Set `rs0` en MongoDB:** en `stratum-core/database/docker-compose.yml` (líneas 271–283), `mongodb-init-replicaset` configura `members[0].host = "stratum-database-nginx:27017"`.
- **Inconsistencia en `stratum-core/gateway` sin flags:** hoy `gateway` levanta `npm` siempre sin perfil, y `stratum-org` conecta todos los `cloudflared` de distintas organizaciones a la misma red compartida `stratum_gateway_internal`.

---

## 2. Hallazgos de Choque de Contratos entre Repositorios (`CON-01` a `CON-08`)

Antes de modificar código, se documentan los choques reales detectados entre el nuevo diseño y el contrato actual del código:

### `CON-01` — Flujo HTTP de `stratum-org` frente a la Decisión B (sin NPM en `multi-org`)
- **Choque:** Si en `multi-org` cada organización usa su antesala `stratum_${TENANT_ORG}_ingress` (`cloudflared` → `nginx-org-boundary`) sin pasar por NPM (`gateway`), el tráfico HTTP entrante llega desde **`stratum_${TENANT_ORG}_ingress`**, **no** desde `stratum_dmz`. Aplicar `allow ${STRATUM_DMZ_SUBNET}; deny all;` en HTTP `:80` de `nginx-org-boundary` rechazaría con `403 Forbidden` todo el tráfico web de Cloudflare.
- **Resolución propuesta:** En `stratum-org/nginx/nginx.conf`, bajo Decisión B, el `server` HTTP `:80` aplicará `allow ${TENANT_INGRESS_SUBNET}; deny all;` (bloqueando conexiones HTTP desde `stratum_dmz` y desde `stratum_${TENANT_ORG}_internal`). `stratum_dmz` en `nginx-org-boundary` queda restringida al cliente L4 saliente (`stream {}` hacia `stratum-database-core`). *(Si en cambio se conservara NPM en `multi-org`, entonces HTTP aceptaría `${STRATUM_DMZ_SUBNET}`.)*

### `CON-02` — Cardinalidad de `stratum_egress` en `unique-org` vs. `multi-org`
- **Choque:** En `unique-org` existe un único túnel, por lo que `stratum_egress` tiene exactamente `1` miembro (`cloudflared`). En `multi-org` con $N$ organizaciones soberanas, cada `stratum-org` levanta su propio `cloudflared`, y todos necesitan salida NAT hacia Cloudflare (`7844/udp,tcp`).
- **Opciones:**
  - **M1 (Recomendada):** Una única red `stratum_egress` (`ipam` fijo `${STRATUM_EGRESS_SUBNET:-172.30.10.0/24}`, `com.docker.network.bridge.enable_icc: "false"`, IPv6 deshabilitado) compartida exclusivamente por contenedores `cloudflared`, más regla `DOCKER-USER` bloqueando origen→destino dentro de la propia subred y hacia rangos privados/host. En `unique-org`, la cardinalidad es exactamente `1`; en `multi-org`, hay $N$ contenedores `cloudflared`, ninguno puede alcanzar a otro (`enable_icc=false` + `DOCKER-USER`) ni a DMZ/apps.
  - **M2 (Alternativa):** Una red `stratum_${TENANT_ORG}_egress` por org. Evita compartir puente entre `cloudflared`, pero requiere un bloque CIDR agregado amplio (p. ej. `/20`) o reglas `DOCKER-USER` por cada red creada.

### `CON-03` — Valkey `8.1.12` (Verificado en Ejecución Real en Contenedor)
Pruebas ejecutadas sobre `valkey/valkey:8.1-alpine` (`Valkey server v=8.1.12`, digest `sha256:9971099af41c36e887aabdfe22b80c0fe45df949163dfc9cb434febc57cfc3fc`):
1. **Usuario inexistente `redis`:** `id redis` falla (`unknown user redis`). El usuario no-root en la imagen es **`valkey` (`uid=999`, `gid=1000`)**. El `user: "redis:redis"` actual de `stratum-org/docker-compose.yml:217` rompería el arranque.
2. **Variable `VALKEYCLI_AUTH` ignorada:** en ejecución real, `VALKEYCLI_AUTH=testpass123 valkey-cli PING` falló con `NOAUTH Authentication required`, mientras que `REDISCLI_AUTH=testpass123 valkey-cli PING` devolvió `PONG` (exit `0`). Los healthchecks con `valkey-cli` deben usar `REDISCLI_AUTH` (sin pasar `-a` por argumentos).
3. **Flag `--user` en CLI vs `--aclfile`:** ejecutar `valkey-server --user "default on ..."` falló al iniciar (`Connection refused`), mientras que montar/generar `--aclfile /tmp/users.acl` con `user "999:1000"` y `--read-only` arrancó limpiamente, autenticó `PING` y bloqueó `CONFIG GET`, `MODULE LIST`, `DEBUG SEGFAULT` (`ERR DEBUG command not allowed`) y `SHUTDOWN` (`NOPERM`). `--rename-command` también funcionó en `8.1.12`, pero expone argumentos en CLI y carece de granularidad por usuario/canal.

### `CON-04` — Descubrimiento de Replica Set `rs0` en MongoDB (`unique-org` y `dedicated`)
- **Choque:** En `stratum-core/database/docker-compose.yml:271-283`, `rs0` anuncia como miembro primario `"stratum-database-nginx:27017"`. Cuando el driver de MongoDB (por ejemplo Overleaf en `unique-org`) se conecta a `stratum_applications`, el servidor devuelve `rs0 -> stratum-database-nginx:27017` y el cliente abre la conexión hacia ese nombre DNS.
- **Resolución:** En `unique-org`, `stratum-apps-gatekeeper` debe declarar los alias de red **`stratum-database-nginx`** y **`db-gateway`** dentro de `stratum_applications`. En los perfiles `dedicated` (`multi-org-dedicated`, `unique-org-dedicated`) y `standalone`, el contenedor `mongo` privado vive dentro de `<app>_internal`, se anuncia como `mongo:27017` en su propio `rs0`, y la app se conecta a `mongo:27017` sin alias de `stratum-database-nginx` para evitar colisión DNS en redes duales.

### `CON-05` — Descargas en Runtime y Subruta `/push` en `stratum-nextcloud`
- **Choque:** `stratum-nextcloud/scripts/init-nextcloud.sh` ejecuta descargas en runtime: `curl` a `cloudflare.com` (líneas 98 y 114, con fallback local), `occ app:install previewgenerator` (línea 199) y `occ app:install notify_push` (línea 209). En una red `internal: true` sin `stratum_outbound`, `app:install` fallará o bloqueará el arranque. Además, `init-nextcloud.sh` configura `notify_push base_endpoint` en `/push`, pero `stratum-cli/commands/route_cmd.py` solo genera `location /`.
- **Resolución:** Empaquetar `notify_push`, `previewgenerator` y listas estáticas de Cloudflare IP en el `Dockerfile` durante el `build`, eliminar descargas obligatorias en `init-nextcloud.sh` y añadir soporte de subruta `/push` → `<app>-nextcloud-push:7867` en `stratum route add` y en la guía NPM de `unique-org`.

### `CON-06` — Desfase Crítico en `stratum-cli` vs. Documentación de `stratum-hub`
- **Choque:** `stratum-hub/README.md:81` y `GETTING_STARTED.md` documentan `stratum org create`, comando inexistente en `stratum-cli/stratum_cli/cli.py`. Adicionalmente, `postgres.py:50` y `mongo.py:53` crean un rol compartido por organización (`org.lower()`) en lugar de `<org>_<servicio>`, rotan la contraseña al re-ejecutar `db create` (rompiendo idempotencia), omiten `REVOKE ALL ON DATABASE ... FROM PUBLIC`, pasan SQL por `-c` (riesgo con `$$`) y exponen contraseñas en `argv` (`mongosh -u ... -p ...`).
- **Resolución:** Corregir el modelo de roles/idempotencia/stdin, implementar `org create`, `org delete`, `db drop`, `db rotate-password`, rutas `/push` y soporte `unique-org`; eliminar de README/hub cualquier referencia a comandos aún no implementados hasta concluirlos en Fase B.

### `CON-07` — «Zero Host Ports» vs. Excepciones Controladas (`NPM_ADMIN_BIND` y `standalone`)
- **Choque:** `stratum-core/.cursorrules:4`, `CLAUDE.md:9` y `ADR-0004` prohíben publicar cualquier puerto en host (incluyendo `127.0.0.1`), pero `gateway/docker-compose.yml:39` publica `127.0.0.1:81:81` y el escenario `standalone` permite publicación local en `127.0.0.1`.
- **Resolución:** Sustituir el principio de marketing «Zero Host Ports» por **«Zero Public Ports (Cero Puertos en 0.0.0.0)»** mediante un nuevo `ADR-0007` (más puntero en `ADR-0004`), permitiendo únicamente dos excepciones auditables por `stratum doctor`: (1) `${NPM_ADMIN_BIND:-127.0.0.1}:${NPM_ADMIN_PORT:-81}:81` validado como loopback o CIDR Tailscale `100.64.0.0/10` (o acceso interno vía Cloudflare Access/WARP sin mapeo en host cuando `NPM_ADMIN_EXPOSE=tunnel`), y (2) puerto de aplicación del perfil `standalone` estrictamente en `127.0.0.1`.

### `CON-08` — `ENABLE_SHELL_ESCAPE: "true"` y Política ImageMagick en `overleaf-stratum`
- **Choque:** `stratum-overleaf/docker-compose.yml:155` fuerza `ENABLE_SHELL_ESCAPE: "true"` y `Dockerfile:74,108` habilita lectura/escritura PDF/PS/EPS/XPS en ImageMagick junto con `shell_escape_commands`. Cualquier usuario con permisos de compilación LaTeX puede ejecutar comandos arbitrarios dentro del contenedor.
- **Resolución en Fase B:** Cambiar `ENABLE_SHELL_ESCAPE` a variable configurable con valor por defecto `"false"` (o modo restringido `p` documentado con riesgo aceptado), restringir ImageMagick en lo posible y garantizar aislamiento de red `internal: true` sin acceso a motores compartidos ajenos.

---

## 3. Diseño de los 5 Escenarios y Estrategia Modular (`include:` / Perfiles Explícitos)

En Docker Compose (`v2.20+` / `v5.7.0`), **los perfiles son aditivos y todo servicio sin atributo `profiles:` arranca siempre**, sin importar qué `--profile` pase el operador. Para impedir que un servicio de un escenario arranque en otro:

> **Invariante de Perfiles:** **Ningún servicio de aplicación Tier 3 ni ningún servicio específico de escenario puede omitir `profiles:`.** Cada escenario tiene un perfil explícito y único.

### Los 5 Escenarios Oficiales

1. **`multi-org` (`--profile multi-org`):** Varias organizaciones soberanas en un host. Cada organización despliega su instancia de `stratum-org` (`--profile multi-org`) y consume persistencia compartida de `stratum-core/database` vía el proxy L4 (`stratum-database-core`), más Valkey soberano propio de la organización.
2. **`multi-org-dedicated` (`--profile multi-org-dedicated`):** Igual que `multi-org` en el borde e ingreso de organización, pero la carga de trabajo crea su propia red privada `<app>_internal` (`internal: true`) donde viven sus motores dedicados (PostgreSQL/MongoDB/Valkey propios). **Solo** el servicio web (y `push` si aplica) se adjunta también a `stratum_${TENANT_ORG}_internal`.
3. **`unique-org` (`--profile unique-org`):** Servidor de una sola organización con múltiples aplicaciones, **sin** `stratum-org`. `stratum-core/gateway` con `--profile unique-org` levanta `cloudflared` + `NPM` + `stratum-apps-gatekeeper`. Las aplicaciones se conectan a `stratum_applications` (`internal: true`) y consumen `stratum-core/database` a través del portero L4.
4. **`unique-org-dedicated` (`--profile unique-org-dedicated`):** Igual que `unique-org` en borde/portero, pero la aplicación crea su red privada `<app>_internal` (`internal: true`) para sus propios motores (PostgreSQL/MongoDB/Valkey). **Solo** el servicio web se conecta además a `stratum_applications`.
5. **`standalone` (`--profile standalone`, desarrollo/staging local):** Sin `stratum-core` ni `stratum-org`. Crea únicamente su red local `<app>_internal` (`internal: true` para motores/workers o bridge local aislado). Es el **único** perfil autorizado para publicar un puerto en host, estrictamente en `127.0.0.1:${APP_LOCAL_PORT}:${APP_PORT}` (nunca en `0.0.0.0`).

### Estrategia Anti-Duplicación (`include:` y Anclas YAML)

Para evitar repetir 4 o 5 veces el bloque de entorno, hardening, `tmpfs`, `healthcheck`, `deploy.resources` y labels:
- **En `stratum-core`:**
  - `dmz/` crea `stratum_dmz` (`internal: true`), `stratum_egress` (bridge con NAT, `enable_icc: "false"`) y opcionalmente la red `stratum_outbound` (bajo perfil `outbound`) mediante un ancla compartida o `dmz/networks.yml` incluido con `include:`. Así `stratum-core/gateway` y `stratum-org` consumen `stratum_egress` y `stratum_dmz` como `external: true` sin recrearlas.
  - `database/` permanece común (sin perfil específico de escenario, ya que sirve tanto a `multi-org` como a `unique-org`): crea `stratum_database_internal` (`blind`, `internal: true`) y levanta `postgres`, `mongodb` (+ init) y `nginx-database`.
  - `gateway/`:
    - Con `--profile unique-org`: levanta `cloudflared` (`egress` + `gateway_internal`), `npm` (`gateway_internal` + `stratum_dmz`), `apps-gatekeeper` (`stratum_dmz` + `stratum_applications`), y define `gateway_internal` (`internal: true`) y `stratum_applications` (`internal: true`).
    - Sin flags (`docker compose up -d`): en `gateway/` **no arranca nada específico de `unique-org`** (y si se adopta la Decisión Abierta B —sin NPM en `multi-org`—, en `multi-org` ni siquiera es necesario levantar `gateway/`; basta `dmz/` + `database/` + cada `stratum-org/`). Si el operador mantuviera NPM en `multi-org`, `npm` llevaría `profiles: ["unique-org", "multi-org"]`.
- **En cada carga de trabajo Tier 3:**
  - Se modulariza en `compose/common.yml` (o anclas `x-app-base`, `x-worker-base`, `x-postgres-dedicated`, `x-valkey-dedicated`, `x-mongo-dedicated`) combinados mediante `include:` + merge `<<: *app-base`.
  - Cada perfil solo sobrescribe `profiles:`, `networks:` (agregando el alias `app-${APP_PROJECT}` en los perfiles `unique-org*`), el `DB_HOST`/`CACHE_HOST` si cambia de centralizado a dedicado, y `ports:` (`127.0.0.1:...`) únicamente en `app-standalone`.
  - **Perfil `outbound`:** no se adjunta por defecto. Si una carga lo requiere explícitamente y el operador lo habilita, puede usar `--profile outbound` (o variable/override sobre `stratum_outbound` declarada `external: true`) que adjunta **exclusivamente al servicio web** a `stratum_outbound`. **Nunca** motores ni `cloudflared`.
- **Validación de perfiles incompatibles en `stratum doctor` y wrapper:**
  - Rechazar inmediatamente si coexisten: `multi-org` + `unique-org`, `multi-org` + `multi-org-dedicated`, `unique-org` + `unique-org-dedicated`, `standalone` + cualquier otro escenario (`multi-org*`, `unique-org*`), `all` en producción, o `outbound` combinado con `standalone`.

---

## 4. Topología de Redes, Diagramas y Script de Firewall `DOCKER-USER`

### Inventario Completo de Redes y Contratos de Propiedad

| Red (nombre Docker fijo / parametrizado) | Quién la crea (`driver: bridge`) | `internal: true` (solo creador) | NAT / Salida | `enable_icc` | Subred IPAM fija | Miembros permitidos (exactos) | Quién declara `external: true` |
| :--- | :--- | :---: | :---: | :---: | :--- | :--- | :--- |
| `stratum_egress` | `stratum-core/dmz` *(anchor egress o bootstrap)* | `false` | **Sí (NAT)** | `"false"` | `${STRATUM_EGRESS_SUBNET:-172.30.10.0/24}` | **Solo `cloudflared`** (`1` en `unique-org`; $N$ aislados entre sí en `multi-org`) | `stratum-core/gateway`, `stratum-org` |
| `stratum_gateway_internal` | `stratum-core/gateway` *(perfil `unique-org`)* | **`true`** | No | `"true"` | Dinámica o `${STRATUM_GW_SUBNET:-172.30.11.0/24}` | **Exactamente 2 en `unique-org`:** `cloudflared` y `npm` | Ninguno (o `stratum-org` solo si se eligiera conservar NPM en `multi-org`) |
| `stratum_dmz` | `stratum-core/dmz` | **`true`** | No | `"true"` | `${STRATUM_DMZ_SUBNET:-172.16.0.0/24}` | `dmz-anchor`, `npm` (`unique-org`), `stratum-apps-gatekeeper` (`unique-org`), `nginx-database` (`stratum-database-core`), `nginx-org-boundary` (`multi-org`). **Cero apps y cero `cloudflared`.** | `stratum-core/gateway`, `stratum-core/database`, `stratum-org` |
| `stratum_database_internal` *(blind)* | `stratum-core/database` | **`true`** | No | `"true"` | Dinámica | `nginx-database`, `postgres`, `mongodb`, init containers | Ninguno (solo `database/`) |
| `stratum_applications` | `stratum-core/gateway` *(perfil `unique-org`)* | **`true`** | No | `"true"` | `${STRATUM_APPS_SUBNET:-172.30.12.0/24}` | `stratum-apps-gatekeeper` y **solo servicios web/push** de apps Tier 3 en `unique-org` / `unique-org-dedicated`. **Cero motores y cero `cloudflared`.** | Cargas Tier 3 (`unique-org`, `unique-org-dedicated`) |
| `stratum_${TENANT_ORG}_ingress` | `stratum-org` *(multi-org, Decisión B)* | **`true`** | No | `"true"` | `${TENANT_INGRESS_SUBNET:-}` (o dinámica /28) | **Exactamente 2:** `cloudflared` de esa org y `nginx-org-boundary` de esa org | Ninguno (solo `stratum-org`) |
| `stratum_${TENANT_ORG}_internal` | `stratum-org` *(multi-org)* | **`true`** | No | `"true"` | Dinámica | `nginx-org-boundary`, `valkey` de la org y cargas web/worker de esa org | Cargas Tier 3 (`multi-org`, `multi-org-dedicated`) |
| `<app>_internal` *(p. ej. `stratum_${TENANT_ORG}_${APP_PROJECT}_internal`)* | Cada carga Tier 3 (`*-dedicated`, `standalone`) | **`true`** | No | `"true"` | Dinámica | Servicio web/worker/cron/push de la app y **sus motores dedicados** (`postgres`, `mongo`, `valkey`) | Ninguno (propietaria la propia app) |
| `stratum_outbound` | `stratum-core/dmz` *(perfil `outbound`, apagada por defecto)* | `false` | **Sí (NAT restringido)** | `"false"` | `${STRATUM_OUTBOUND_SUBNET:-172.30.20.0/24}` | **Solo servicios web con salida justificada.** **Nunca motores, nunca `cloudflared`.** | Solo cargas Tier 3 explícitamente autorizadas (`--profile outbound`) |

> **Regla de no duplicidad en Compose:** Ninguna aplicación Tier 3 puede escribir `internal: true` sobre `stratum_applications` ni `stratum_${TENANT_ORG}_internal`. Únicamente escribe:
> ```yaml
> networks:
>   stratum_applications:
>     name: ${STRATUM_APPLICATIONS_NETWORK:-stratum_applications}
>     external: true
> ```

### Diagrama 1 — Topología Mono-Organización (`unique-org` y `unique-org-dedicated`)

```mermaid
flowchart TD
    CF_EDGE["Cloudflare Edge<br/>(7844 TCP/UDP)"]
    HOST_ADMIN["Operador<br/>(127.0.0.1 o Tailscale 100.64.0.0/10 :81)"]

    subgraph KernelFW ["Kernel Linux: Namespaces + DOCKER-USER"]
        EGRESS_NET["stratum_egress<br/>(bridge NAT, enable_icc=false, 172.30.10.0/24)"]
        CF["cloudflared (unique-org)"]
        GW_NET["gateway_internal<br/>(internal: true)"]
        NPM["NPM<br/>(Admin: NPM_ADMIN_BIND:81)"]
        DMZ_NET["stratum_dmz<br/>(internal: true, 172.16.0.0/24)"]
        GK["stratum-apps-gatekeeper<br/>(:8080 allow DMZ | :5432,:27017)"]
        L4PROXY["nginx-database / alias: stratum-database-core"]
        BLIND_NET["stratum_database_internal / blind<br/>(internal: true)"]
        DB_SHARED[("PostgreSQL + MongoDB<br/>(Compartidos por Roles)")]

        APPS_NET["stratum_applications<br/>(internal: true, alias: stratum-database-nginx)"]
        APP_STD["App Web Estándar (unique-org)<br/>alias: app-&lt;proyecto&gt;"]
        APP_DED["App Web Dedicada (unique-org-dedicated)<br/>alias: app-&lt;proyecto&gt;"]

        subgraph AppPriv ["&lt;app&gt;_internal (internal: true)"]
            APP_ENG[("Motores Propios:<br/>Postgres / Mongo / Valkey")]
        end

        OUT_NET["stratum_outbound (Opcional, apagada por defecto)<br/>(bridge NAT, enable_icc=false, 172.30.20.0/24)"]
        INTERNET_WEB["Internet 80/443 (+587 solo si SMTP)"]
    end

    CF <-->|"7844/udp+tcp"| EGRESS_NET <-->|"DOCKER-USER"| CF_EDGE
    CF --> GW_NET --> NPM
    HOST_ADMIN -.->|"NPM_ADMIN_BIND"| NPM
    NPM --> DMZ_NET --> GK
    GK -->|":8080 (allow DMZ; X-Stratum-Upstream: app-*)"| APPS_NET
    APPS_NET --> APP_STD
    APPS_NET --> APP_DED
    APP_STD -->|":5432 / :27017"| APPS_NET --> GK --> DMZ_NET --> L4PROXY --> BLIND_NET --> DB_SHARED
    APP_DED --> AppPriv --> APP_ENG
    APP_STD -.->|"Solo si --profile outbound"| OUT_NET -.-> INTERNET_WEB
```

### Diagrama 2 — Topología Multi-Organización (`multi-org` y `multi-org-dedicated`, Decisión B)

```mermaid
flowchart TD
    CF_EDGE["Cloudflare Edge (Cuentas independientes por Org)"]

    subgraph KernelFW ["Kernel Linux: Namespaces + DOCKER-USER"]
        EGRESS_NET["stratum_egress (bridge NAT, enable_icc=false)<br/>Contenedores cloudflared incomunicados entre sí"]
        DMZ_NET["stratum_dmz (internal: true)"]
        L4PROXY["nginx-database / stratum-database-core"]
        BLIND_NET["blind / stratum_database_internal (internal: true)"]
        DB_SHARED[("PostgreSQL + MongoDB<br/>Roles &lt;org&gt;_&lt;servicio&gt;")]

        subgraph OrgA ["stratum-org: Organización A"]
            CF_A["cloudflared Org A"]
            ING_A["stratum_orgA_ingress (internal: true, 2 miembros)"]
            RTR_A["nginx-org-boundary A"]
            NET_A["stratum_orgA_internal (internal: true)"]
            VK_A[("Valkey 8.1 Org A")]
            APP_A1["App A1 (multi-org)"]
            APP_A2["App A2 (multi-org-dedicated)"]
            PRIV_A2["&lt;appA2&gt;_internal (internal: true) + Motores"]
        end
    end

    CF_EDGE <-->|"7844/udp+tcp"| EGRESS_NET
    EGRESS_NET <--> CF_A --> ING_A --> RTR_A --> NET_A
    NET_A --> VK_A
    NET_A --> APP_A1
    NET_A --> APP_A2 --> PRIV_A2
    APP_A1 -->|":5432 / :27017"| RTR_A --> DMZ_NET --> L4PROXY --> BLIND_NET --> DB_SHARED
```

### Diseño del Script Idempotente `DOCKER-USER` (`stratum-core/scripts/stratum-firewall.sh`)

El script gestionará el firewall del kernel sobre Docker sin interferir con reglas ajenas de otras aplicaciones del host:

1. **Idempotencia mediante subcadenas propias:**
   - Crea (si no existen) e inserta en la posición `1` de `DOCKER-USER` (eliminando duplicados previos antes de reinsertar) dos saltos específicos por IP origen (`-s ${STRATUM_EGRESS_SUBNET} -j STRATUM-EGRESS` y `-s ${STRATUM_OUTBOUND_SUBNET} -j STRATUM-OUTBOUND`), ejecutando `iptables -F <subcadena>` antes de poblarla.
2. **Reglas exactas para `STRATUM-EGRESS` (`-s 172.30.10.0/24`):**
   - `ACCEPT` tráfico `ESTABLISHED,RELATED`.
   - `DROP` hacia loopback (`127.0.0.0/8`), link-local/metadata cloud (`169.254.0.0/16`), RFC1918 (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`), CGNAT/Tailscale (`100.64.0.0/10`), multicast (`224.0.0.0/4`) y cualquier IP local del host (`-m addrtype --dst-type LOCAL`).
   - `ACCEPT` únicamente `udp/7844` y `tcp/7844` hacia los CIDRs oficiales de Cloudflare Tunnel Edge (`198.41.192.0/24`, `198.41.200.0/24` — configurables en `.env` si Cloudflare actualiza rangos), más `udp/53` y `tcp/53` únicamente hacia los servidores DNS autorizados configurados en `${STRATUM_EGRESS_DNS_SERVERS}` (por defecto resolvers públicos autorizados, nunca resolvers locales en RFC1918 salvo excepción explícita del Docker embedded DNS en loopback que no atraviesa `DOCKER-USER`).
   - `DROP` (con `LOG` opcional rate-limited) al final de la cadena (`default deny`).
3. **Reglas exactas para `STRATUM-OUTBOUND` (`-s 172.30.20.0/24`):**
   - `ACCEPT` `ESTABLISHED,RELATED`.
   - `DROP` hacia todos los rangos privados, CGNAT/Tailscale, link-local/metadata `169.254.169.254`, loopback, multicast y `-m addrtype --dst-type LOCAL`.
   - `ACCEPT` `tcp/80`, `tcp/443`, DNS `udp/53` y `tcp/53` hacia DNS públicos autorizados, y `tcp/587` / `tcp/465` **únicamente** si `STRATUM_OUTBOUND_ALLOW_SMTP=true`.
   - `DROP` al final de la cadena.
4. **Control de IPv6:**
   - **Nivel 1 (por defecto recomendado):** todas las redes Stratum en Compose se crean con `enable_ipv6: false`. En `/etc/docker/daemon.json` se documenta `"ipv6": false` salvo necesidad explícita.
   - **Nivel 2 (defensa en `ip6tables`):** el mismo script crea `STRATUM-EGRESS6` y `STRATUM-OUTBOUND6` dentro de `ip6tables -N DOCKER-USER` bloqueando `::1/128`, `fc00::/7`, `fe80::/10`, `ff00::/8`, `--dst-type LOCAL`, y dejando `DROP` por defecto (o solo `7844` Cloudflare IPv6 `2606:4700:a8::/48` / `80,443` si IPv6 está activo en el host).
5. **Persistencia tras reinicio (Linux systemd):**
   - El script incluye subcomandos `apply`, `verify` (salida máquina para `stratum doctor`), `uninstall` e `install-systemd`.
   - Unidad `systemd` (`/etc/systemd/system/stratum-firewall.service`): `After=docker.service network-online.target`, `Requires=docker.service`, `Type=oneshot`, `RemainAfterExit=yes`, `ExecStart=/usr/local/sbin/stratum-firewall.sh apply`. Se documenta además la compatibilidad con sistemas basados en `iptables-persistent`/`nftables` (`xtables-nft`), recordando que en Ubuntu/Debian modernos `iptables` suele apuntar al backend `nf_tables`.

---

## 5. Diseño del Portero Dinámico (`stratum-apps-gatekeeper`) en `unique-org`

### Flujos de Tráfico Exactos y Justificación de Proxies L4

- **Flujo HTTP/WebSocket (L7):**
  `cloudflared` → `gateway_internal` (`internal: true`) → `NPM` → `stratum_dmz` (`internal: true`) → `stratum-apps-gatekeeper:8080` → `stratum_applications` (`internal: true`) → `app-<proyecto>:<puerto>`
- **Flujo de Persistencia (L4):**
  `app-<proyecto>` → `stratum_applications` → `stratum-apps-gatekeeper:5432|27017` *(alias `stratum-database-nginx`)* → `stratum_dmz` → `nginx-database:5432|27017` *(alias `stratum-database-core`)* → `stratum_database_internal` (`blind`) → `postgres` / `mongodb`
- **Evaluación de los dos proxies L4 encadenados:**
  1. `stratum-apps-gatekeeper` ↔ `nginx-database` (`stratum-database-core`) añade únicamente un salto local Nginx `stream {}` TCP (< 0.3 ms de latencia en el mismo kernel host).
  2. Eliminar `nginx-database` metería a `postgres`/`mongodb` en `stratum_dmz` (violando `ADR-0002` y la invariante `blind = solo L4 + motores`). Eliminar L4 del portero obligaría a conectar `nginx-database` a `stratum_applications` (violando la invariante de `stratum_applications = solo portero + apps`).
  3. **Decisión de diseño:** Se **mantienen ambos proxies L4** por separación limpia de planos (`stratum-core/database` no conoce `unique-org` ni `stratum_applications`), manteniendo latencia despreciable sin duplicar motores ni romper las invariantes de red.

### Lista Blanca Estricta, Gestión de Puertos y Anti-Spoofing

En `stratum-apps-gatekeeper` (`nginx.conf`):
1. **Validación por lista blanca del upstream (`X-Stratum-Upstream`):**
   - Se elimina cualquier lista negra (`CON-01`/`bypass` imposible). Solo se acepta el patrón estricto:
     ```nginx
     map $http_x_stratum_upstream $stratum_upstream_host {
         default "";
         ~^app-([a-z0-9][a-z0-9-]{0,48})$ "app-$1";
     }
     ```
   - Cada plantilla Tier 3 asigna exclusivamente al servicio web/push el alias `app-${APP_PROJECT}` en `stratum_applications` (p. ej. `app-laravel`, `app-python`, `app-node`, `app-spring`, `app-nextcloud`, `app-nextcloud-push`, `app-overleaf`).
   - Ningún componente de núcleo (`npm`, `cloudflared`, `stratum-database-nginx`, `stratum-database-core`, `localhost`, IPs numéricas) comienza con `app-`, por lo que es imposible alcanzar la infraestructura core desde el header.
2. **Convención y validación de puerto (`X-Stratum-Port`):**
   - Si no se especifica `X-Stratum-Port`, se usa `80` por defecto (cubre Laravel/PHP-FPM Nginx, Nextcloud Apache y Overleaf Nginx).
   - Si la app escucha en otro puerto (Python `8000`, Node `3000`, Spring `8080`, Nextcloud `notify_push` `7867`), NPM envía `X-Stratum-Port`, validado con lista blanca explícita de puertos de aplicación permitidos (configurables vía variable, excluyendo siempre puertos administrativos/BD `22`, `81`, `5432`, `6379`, `27017`):
     ```nginx
     map $http_x_stratum_port $stratum_upstream_port {
         default "invalid";
         ""      "80";
         ~^(80|3000|7867|8000|8080)$ "$1";
     }
     ```
   - Si `$stratum_upstream_host = ""` o `$stratum_upstream_port = "invalid"`, el portero responde `400 Bad Request`.
   - Con `resolver 127.0.0.11 valid=10s ipv6=off;` y `set $stratum_target "${stratum_upstream_host}:${stratum_upstream_port}"; proxy_pass http://$stratum_target;`, Nginx resuelve dinámicamente sin reiniciar el contenedor al desplegar nuevas apps.
3. **Neutralización de inyección externa del cliente:**
   - En NPM, todo Proxy Host hacia `stratum-apps-gatekeeper:8080` **debe** definir en *Custom Nginx Configuration*:
     ```nginx
     proxy_set_header X-Stratum-Upstream "app-<proyecto>";
     proxy_set_header X-Stratum-Port "<puerto>";
     ```
   - Además, en el bloque global HTTP de NPM (`custom/http_top.conf` montado en el volumen de NPM), se fuerza la limpieza preventiva por defecto de `X-Stratum-Upstream` y `X-Stratum-Port` antes del enrutado por vhost, impidiendo que un cliente externo envíe esos headers si algún Proxy Host se configurara por error sin sobrescritura.
4. **Aislamiento unidireccional en el portero y endurecimiento:**
   - El servidor HTTP `:8080` aplica `allow ${STRATUM_DMZ_SUBNET}; deny all;` mediante plantilla `envsubst` estándar de `nginx:alpine`. Cualquier petición originada en `stratum_applications` hacia `http://stratum-apps-gatekeeper:8080` recibe `403 Forbidden`.
   - El bloque `stream {}` escucha únicamente `5432` (→ `stratum-database-core:5432`) y `27017` (→ `stratum-database-core:27017`), sin depender de headers.
   - El portero **no** tiene acceso a internet (solo conectado a `stratum_dmz` y `stratum_applications`, ambas `internal: true`), corre con `user: "101:101"`, `read_only: true`, `cap_drop: [ALL]`, `security_opt: [no-new-privileges:true]`, `tmpfs` (`nosuid,nodev,noexec`), `init: true` y límites cgroups v2 (`mem_limit: 128m`, `pids_limit: 100`).
5. **Responsabilidad compartida en `stratum_applications`:**
   - Las aplicaciones dentro de `stratum_applications` comparten segmento L2/L3. La separación de datos entre ellas depende de **credenciales y roles dedicados en PostgreSQL/MongoDB** (y ACLs o instancias dedicadas en Valkey), documentado explícitamente como responsabilidad compartida en `README`, `SECURITY.md` y `stratum-hub`.

---

## 6. Migración de Redis a Valkey y Gobernanza de Licencias

### Especificación Técnica de Contenedores Valkey
- **Variables de entorno obligatorias en `.env.example`:**
  ```env
  STRATUM_CACHE_IMAGE=valkey/valkey
  STRATUM_CACHE_VERSION=8.1-alpine
  # Digest verificado linux/amd64/index en valkey/valkey:8.1-alpine (Valkey v8.1.12):
  STRATUM_CACHE_DIGEST=sha256:9971099af41c36e887aabdfe22b80c0fe45df949163dfc9cb434febc57cfc3fc
  ```
  *(Se indica explícitamente que Valkey no usa nomenclatura "LTS"; se fija la versión mayor estable `8.1-alpine` + digest.)*
- **Endurecimiento y healthcheck verificados:**
  - `user: "999:1000"` (usuario `valkey` nativo en Alpine, verificado en `CON-03`), `read_only: true`, `cap_drop: [ALL]`, `security_opt: [no-new-privileges:true]`, `--maxmemory`, `--maxmemory-policy allkeys-lru`, `--save "" --appendonly no`.
  - Healthcheck sin exponer contraseña en `ps`/`argv`:
    ```yaml
    test: ["CMD-SHELL", "REDISCLI_AUTH=\"$$VALKEY_PASSWORD\" valkey-cli ping | grep -q PONG"]
    ```
    *(Verificado en vivo en `valkey:8.1-alpine` porque `valkey-cli` actual aún consume `REDISCLI_AUTH` e ignora `VALKEYCLI_AUTH`.)*
- **Mecanismo de deshabilitación de comandos críticos (`CONFIG`, `MODULE`, `DEBUG`, `SHUTDOWN`) — Decisión Abierta C:**
  - Se recomienda **`--aclfile` generado en `/tmp/users.acl` (`0600`) en entrypoint**:
    `user default on >$VALKEY_PASSWORD ~* &* +@all -acl -config -module -debug -shutdown -save -bgsave -bgrewriteaof -replicaof -slaveof`
  - **Ventajas probadas en `valkey 8.1.12`:** no coloca `--requirepass $PASS` en la línea de comandos visible en `ps aux` / `docker inspect`, y sigue permitiendo deshabilitar comandos sin depender del legacy `rename-command`. (Alternativa B: `--rename-command` también probado funcional en `valkey 8.1.12`).

### Plan de Pruebas y Procedimiento de Migración (Fase B)
- **Compatibilidad de clientes en cargas Tier 3 (a verificar en vivo en Fase B):**
  - `stratum-laravel`: `phpredis` (`REDIS_CLIENT=phpredis`) + colas Laravel.
  - `stratum-python`: `redis-py>=5.0` (`redis://`) + `celery>=5.3.6` broker/backend.
  - `stratum-node`: cliente `redis` / `ioredis`.
  - `stratum-spring`: `spring-boot-starter-data-redis` (Lettuce).
  - `stratum-nextcloud`: `phpredis` (locking/distributed cache) + `notify_push` (Rust `redis` crate).
  - `overleaf-stratum`: `ioredis` / PubSub / Redis locks.
- **Procedimiento obligatorio de corte de colas antes de migrar:** dado que Stratum configura `--save "" --appendonly no` (caché/colas volátiles por `ADR-0003`) y los volúmenes/contenedores heredados pueden tener colas pendientes en memoria, **todas las colas activas (Laravel Queue, Celery, trabajos pendientes) y sesiones deben drenarse/vaciarse antes de detener Redis y arrancar Valkey**.
- **Uso nominativo de marcas:** toda mención residual a `"Redis"` en documentación, código o variables heredadas de frameworks externos (ej. `SPRING_DATA_REDIS_*`, `OVERLEAF_REDIS_HOST`, `REDIS_CLIENT=phpredis`) deberá incluir la nota de uso estrictamente nominativo para indicar compatibilidad de protocolo RESP2/RESP3 con Valkey.

### Propuesta de Nuevos ADRs y Punteros (Sin Editar ADRs Existentes en Fase A)
- **`ADR-0005` (Nuevo):** *Migración de motor en memoria a Valkey (`valkey/valkey:8.1-alpine`, BSD-3-Clause) y control de comandos mediante ACL.*
- **`ADR-0006` (Nuevo):** *Arquitectura de cinco escenarios con perfiles explícitos y modo mono-organización (`unique-org`) con portero dinámico.*
- **`ADR-0007` (Nuevo):** *Transición a «Zero Public Ports (0.0.0.0)» y excepciones locales controladas (`NPM_ADMIN_BIND` y perfil `standalone`).*
- **Texto exacto propuesto de puntero en `ADR-0003` (para aprobación en Fase B):**
  > **`[ACTUALIZACIÓN — Ver ADR-0005]`:** *El motor de ejecución en memoria ha migrado de Redis a **Valkey** (`valkey/valkey:8.1-alpine`, licencia BSD-3-Clause), conservando el aislamiento por instancia soberana, límite de memoria, política `allkeys-lru`, rootfs `read_only: true` y deshabilitación de comandos administrativos (`CONFIG`, `MODULE`, `DEBUG`, `SHUTDOWN`) mediante ACL.*
- **Texto exacto propuesto de puntero en `ADR-0004` (para aprobación en Fase B):**
  > **`[ACTUALIZACIÓN — Ver ADR-0006 y ADR-0007]`:** *El principio de no exposición pública evoluciona formalmente a «Zero Public Ports» (prohibición estricta de publicar en `0.0.0.0`), admitiendo únicamente el acceso administrativo de NPM en loopback/Tailscale/túnel en modo `unique-org` y el puerto local `127.0.0.1` en el perfil de desarrollo `standalone`.*

### Diseño de `THIRD-PARTY-NOTICES.md` (Aviso — No Constituye Opinión Legal)

> **Descargo de responsabilidad:** El siguiente inventario tiene carácter estrictamente informativo sobre licencias declaradas por los proyectos de terceros upstream que Stratum orquesta. **No constituye asesoría ni opinión legal.** Cualquier modelo comercial de alojamiento gestionado debe revisarse con asesoría jurídica especializada.

| Imagen / Proyecto Upstream | Licencia Declarada | Uso en Stratum | Semáforo / Señalamiento para Despliegue Comercial Gestionado |
| :--- | :--- | :--- | :--- |
| `valkey/valkey` | BSD-3-Clause | Caché / PubSub / colas | Permisiva. Resuelve la restricción RSALv2/SSPLv1 introducida en Redis ≥7.4. |
| `postgres` | PostgreSQL License (permisiva tipo MIT/BSD) | Persistencia relacional | Permisiva. Conservar aviso de copyright upstream. |
| `mongo` *(MongoDB Server)* | **SSPL v1 (Server Side Public License)** | Persistencia documental (`stratum-core`, `overleaf`) | **ALTO — REVISAR CON ABOGADO:** SSPL v1 impone obligaciones copyleft amplias (Sección 13) al ofrecer la base de datos como servicio administrado ("offering the functionality of the Program as a service"). |
| `nginx` | BSD-2-Clause | Proxies L4/L7 (`database`, `org`, `gatekeeper`) | Permisiva. |
| `jc21/nginx-proxy-manager` | MIT | Panel ingress en `unique-org` | Permisiva (atención a dependencias OpenResty/Certbot incluidas en imagen). |
| `cloudflare/cloudflared` | Apache-2.0 | Túnel saliente autenticado | Permisiva; sujeta a términos del servicio Cloudflare Zero Trust. |
| `alpine` | MIT / GPLv2 (herramientas BusyBox/kernel userland) | Imagen base / anchor | Revisar distribución de imágenes derivadas si se redistribuyen binarios GPL sin fuente. |
| `nextcloud` | **AGPL-3.0** | `stratum-nextcloud` | **MEDIO/ALTO — REVISAR CON ABOGADO:** SaaS modificado o redistribuido activa obligación de código fuente AGPL-3.0; marcas sujetas a Nextcloud Trademark Policy. |
| `sharelatex/sharelatex` *(Overleaf CE)* | **AGPL-3.0** | `overleaf-stratum` | **MEDIO/ALTO — REVISAR CON ABOGADO:** Uso como SaaS modificado exige entrega de modificaciones bajo AGPL-3.0; marca Overleaf sujeta a política upstream. |
| `serversideup/php` / `composer` / `node` / `python` | MIT / PSF-2.0 | Imágenes base runtime/build | Permisivas. |
| `eclipse-temurin` / `maven` | GPLv2 + Classpath Exception / Apache-2.0 | `stratum-spring` | Permisiva para código de aplicación gracias a Classpath Exception; conservar avisos al redistribuir imagen. |

---

## 7. Cargas de Trabajo Tier 3 — Contrato Uniforme y Matriz de Escenarios

### Contrato Uniforme de Variables de Entorno (Idéntico en los 6 Repositorios)

Todo `.env.example` de Tier 3 se dividirá en secciones uniformes:
```env
# 1. Identidad y Escenario (obligatorio alinear con --profile)
APP_PROJECT=miapp                  # Produce alias app-${APP_PROJECT} en unique-org
TENANT_ORG=acme                    # Requerido en multi-org*; opcional slug en unique-org*/standalone
APP_PORT=80                        # Puerto interno del contenedor web (ej. 80, 3000, 8000, 8080)
APP_LOCAL_PORT=8080                # SOLO usado por --profile standalone (enlazado a 127.0.0.1)

# 2. Redes Externas (según escenario; NUNCA declarar internal:true en el repo de la app)
TENANT_NETWORK=stratum_acme_internal
STRATUM_APPLICATIONS_NETWORK=stratum_applications
STRATUM_OUTBOUND_NETWORK=stratum_outbound

# 3. Contrato de Persistencia (Base de datos)
DB_CONNECTION=pgsql                # pgsql | mongodb
DB_HOST=stratum-database-nginx     # En dedicated*/standalone apunta al servicio privado 'postgres' o 'mongo'
DB_PORT=5432                       # 5432 o 27017
DB_NAME=acme_miapp
DB_USER=acme_miapp
DB_PASSWORD=
DB_SSLMODE=prefer

# 4. Contrato de Caché / Colas (Valkey)
CACHE_HOST=valkey                  # 'valkey' (en org_internal o <app>_internal)
CACHE_PORT=6379
CACHE_PASSWORD=

# 5. Versiones de Imágenes (sin hardcodear en compose/Dockerfiles)
STRATUM_CACHE_IMAGE=valkey/valkey
STRATUM_CACHE_VERSION=8.1-alpine
```
*(Nota: variables específicas de framework como `SPRING_DATA_REDIS_*`, `REDIS_*` o `OVERLEAF_*` dentro del bloque `environment:` de cada compose se mapearán desde `${CACHE_HOST}`, `${CACHE_PORT}`, `${CACHE_PASSWORD}`, `${DB_HOST}`, `${DB_PORT}`, `${DB_NAME}`, `${DB_USER}`, `${DB_PASSWORD}` para mantener compatibilidad sin romper el contrato externo uniforme.)*

### Tabla Matriz por Carga de Trabajo Tier 3

| Repositorio | Perfiles Soportados Propuestos | Servicios por Perfil | Redes Exactas por Servicio (invariantes cumplidas) | Alias en `unique-org` y Puerto | ¿Salida a Internet en Runtime? y Causa |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`stratum-laravel`** | Los 5 (`multi-org`, `multi-org-dedicated`, `unique-org`, `unique-org-dedicated`, `standalone`) + `worker` | `app-*`, `worker-*`, y en `dedicated`/`standalone`: `postgres`, `valkey` | • `app-multi-org`, `worker`: solo `tenant_network`<br>• `app-unique-org`, `worker`: solo `stratum_applications`<br>• `*-dedicated`: `app` en `(tenant_network \| stratum_applications)` + `<app>_internal` (`internal: true`); `worker`, `postgres`, `valkey` **solo** en `<app>_internal`<br>• `standalone`: todos en `<app>_internal`; `app` publica `127.0.0.1:${APP_LOCAL_PORT}:80` | `app-${APP_PROJECT:-laravel}` · `:80` | **NO por defecto.** Solo `--profile outbound` opcional en web/worker si usa APIs de pago/SMTP externo. Dep/Vite/Composer en build. *(Corrección auditoría: habilitar `read_only: true` + `tmpfs` `/var/run` y `/storage`.)* |
| **`stratum-python`** | Los 5 + `worker` (Celery) | `app-*`, `worker-*`, y en `dedicated`/`standalone`: `postgres`, `valkey` | Idéntico a `stratum-laravel` (`app` dual en `*-dedicated`; `worker`, `postgres`, `valkey` nunca tocan `stratum_applications` ni DMZ) | `app-${APP_PROJECT:-python}` · `:8000` | **NO por defecto.** Solo `--profile outbound` opcional si llama APIs LLM/webhooks/SMTP. `pip` va en build; eliminar bind `./src:/app/src:rw` en prod o fijar `:ro`. |
| **`stratum-node`** | Los 5 *(añadir `postgres`/`mongo` opcional en `dedicated`/`standalone`, hoy solo tenía `redis`)* | `app-*`, y en `dedicated`/`standalone`: `valkey` (+ `postgres` o `mongo`) | Igual esquema de confinamiento; `node` UID `1000` no-root; corregir `read_only: true` + `tmpfs /tmp` y `HEALTHCHECK` (`exit 0` -> `exit 1`) | `app-${APP_PROJECT:-node}` · `:3000` | **NO por defecto.** Solo `--profile outbound` opcional si consume APIs externas. `npm ci` ya corre en Dockerfile build stage. |
| **`stratum-spring`** | Los 5 | `app-*`, y en `dedicated`/`standalone`: `postgres`, `valkey` | Igual esquema de confinamiento; `spring` UID `1000` no-root; añadir `read_only: true` + `tmpfs /tmp` y alinear UID `1000` con docs (`COMPATIBILITY_MATRIX` decía `10001`) | `app-${APP_PROJECT:-spring}` · `:8080` | **NO por defecto.** Solo `--profile outbound` si integra OIDC/APIs externas. Maven corre en Stage 1 build. |
| **`stratum-nextcloud`** | **`multi-org`, `multi-org-dedicated`, `unique-org-dedicated`, `standalone`** *(omite `unique-org` sin caché dedicada porque Nextcloud exige Valkey obligatorio para locking/`notify_push`)* | `app-*`, `cron-*`, `push-*`, y en `dedicated`/`standalone`: `postgres`, `valkey` | • `app`: único servicio dual-homed (`tenant_network` \| `stratum_applications` con alias `app-${APP_PROJECT:-nextcloud}`) + `app_internal`; en `dedicated`/`standalone` Apache interno reenvía `/push` hacia `push:7867`<br>• `cron`, `push` (`dedicated`), `postgres`, `valkey`: **exclusivamente** en `app_internal` (`internal: true`)<br>• `standalone`: `app-standalone` añade `standalone_local` (`enable_icc=false`) para publicar `127.0.0.1:${APP_LOCAL_PORT}:80` | `app-${APP_PROJECT:-nextcloud}` `:80` (y `notify_push` interno `/push`) | **NO por defecto tras corregir `CON-05`.** `previewgenerator` (`v5.9.0`) y `notify_push` (`v1.4.2`) + IPs CF estáticas se empaquetan en `Dockerfile` (build). Activar `--outbound` solo si se habilita App Store/Federación/SMTP en runtime. |
| **`overleaf-stratum`** *(directorio `stratum-overleaf`)* | **Recomendado: `multi-org-dedicated`, `unique-org-dedicated`, `standalone`** *(y `multi-org`/`unique-org` solo si comparte Mongo central con usuario scoped y alerta AGPL/RCE)* | `sharelatex`, y en `dedicated`/`standalone`: `mongo`, `mongo-init`, `valkey` | • En `*-dedicated`: `sharelatex` en `(tenant_network \| stratum_applications)` + `<app>_internal`; `mongo`, `mongo-init`, `valkey` **solo** en `<app>_internal`<br>• En `standalone`: todos en `<app>_internal` + `127.0.0.1:${APP_LOCAL_PORT}:80` | `app-${APP_PROJECT:-overleaf}` · `:80` | **NO.** TeX Live `scheme-full` y fuentes se compilan en `Dockerfile` (build time). Sin necesidad de internet en runtime salvo correo SMTP externo (`--profile outbound`). Hardening prioritario: `ENABLE_SHELL_ESCAPE=false` por defecto. |

---

## 8. Plan de `stratum-cli`, `stratum doctor`, Pruebas, CI y Documentación

### A. Cambios en `stratum-cli`
1. **Seguridad y privilegios mínimos en PostgreSQL y MongoDB:**
   - Rol dedicado por servicio: `<org>_<servicio>` (en lugar del rol compartido `<org>`).
   - PostgreSQL: `REVOKE ALL ON DATABASE "<db>" FROM PUBLIC;`, `REVOKE ALL ON SCHEMA public FROM PUBLIC;` y verificación de `password_encryption = scram-sha-256` + `pg_hba.conf`.
   - MongoDB: `roles: [{ role: "readWrite", db: "<db>" }]` sin `dbAdmin` salvo flag explícito; lectura/ejecución de payload por `stdin` en lugar de `argv` (`mongosh --file /dev/stdin` / `psql -v` por `stdin`, sin inyección `$$` ni contraseñas visibles en `ps`).
   - Idempotencia real: re-ejecutar `stratum db create` sobre una BD/rol existente **no rotará ni sobrescribirá** la contraseña existente (exigirá `--rotate-password` o `stratum db rotate-password`).
   - Ninguna contraseña generada se escribe en logs ni en historial de comandos CLI.
2. **Nuevos comandos y flags:**
   - `stratum org create <org>` (provisiona directorio/env, redes y genera clave segura sin guardar secretos en logs).
   - `stratum org delete <org> [--dry-run] [--yes]` (desaprovisionamiento atómico GDPR Art. 17).
   - `stratum db drop <org> <service> -e <engine> [--dry-run] [--yes]`.
   - `stratum db rotate-password <org> <service> -e <engine> [--dry-run]`.
   - `stratum route add`: soporte de subruta `--push` (`location /push` hacia `push:7867`) y gestión/validación de rutas/alias `app-<proyecto>` para `unique-org` (verificando formato `^app-[a-z0-9-]+$` y puerto en allowlist).
   - **Sincronización documental:** no anunciar ningún comando nuevo en `README.md` ni `stratum-hub` hasta que esté implementado y probado.

### B. `stratum doctor` y Script Reproducible de Verificación (`scripts/verify-isolation.sh`)
Cada verificación devuelve estado binario claro **`[PASS]`** o **`[FAIL]`** (exit code distinto de `0` si algún chequeo crítico falla):
1. **Aislamiento de apps frente a `cloudflared` y `egress`:** desde contenedor de app activo, resolver DNS `cloudflared` / `stratum-tunnel-*` debe fallar (`NXDOMAIN`), y conectar TCP/UDP a `198.41.192.x:7844` o subnet `stratum_egress` debe fallar/timeout.
2. **Aislamiento de `cloudflared` frente a DMZ y apps:** desde `cloudflared`, intentar alcanzar cualquier IP/nombre de `stratum_dmz`, `stratum_applications` o `stratum_<org>_internal` falla; en `multi-org`, `cloudflared` de Org A no alcanza al de Org B (`enable_icc: "false"` + `DOCKER-USER`).
3. **Cardinalidad y membresía de redes:**
   - En `unique-org`: `stratum_egress` tiene exactamente `1` contenedor (`cloudflared`); `gateway_internal` tiene exactamente `2` (`cloudflared` y `npm`).
   - `stratum_outbound`: `0` motores (`postgres`, `mongodb`, `valkey`) y `0` `cloudflared`.
4. **Exposición de puertos y `NPM_ADMIN_BIND`:** ningún contenedor publica en `0.0.0.0` (ni `::`); si NPM expone puerto en host, `NPM_ADMIN_BIND` debe pertenecer estrictamente a `127.0.0.0/8`, `::1` o CGNAT/Tailscale `100.64.0.0/10` — cualquier otro valor (como `0.0.0.0` o IP LAN pública) devuelve **`[FAIL]`**.
5. **Confinamiento de motores y redes `<app>_internal`:** ningún motor está conectado a `stratum_dmz` ni a `stratum_applications`; toda red `<app>_internal` y `stratum_database_internal` tiene `Internal == true`; solo el servicio web (y `push`) conecta las redes duales en `*-dedicated`.
6. **Presencia de reglas `DOCKER-USER`:** `stratum-firewall.sh verify` comprueba que existen saltos activos en `DOCKER-USER` hacia `STRATUM-EGRESS` y `STRATUM-OUTBOUND` con bloqueo de RFC1918/host/CGNAT.
7. **Validación del portero `unique-org` (`X-Stratum-Upstream`):**
   - Peticiones con `X-Stratum-Upstream: npm`, `cloudflared`, `172.16.0.2`, `stratum-database-core` o sin prefijo `app-` devuelven `400`/`403`.
   - Petición simulada desde un contenedor en `stratum_applications` hacia `http://stratum-apps-gatekeeper:8080` devuelve **`403 Forbidden`**.
   - Petición externa simulada hacia NPM inyectando `X-Stratum-Upstream: app-otra` queda sobrescrita por el Proxy Host configurado.
8. **Perfiles incompatibles:** detectar `COMPOSE_PROFILES` o flags en conflicto (`multi-org` + `unique-org`, `standalone` + prod, `all`, etc.) y fallar explícitamente.
9. **No regresión `multi-org`:** comprobar `nginx -t` en `stratum-org` + resolución L4 a `stratum-database-core` + Valkey operativo + paso íntegro de `stratum doctor`.

### C. CI, Mantenimiento y Documentación (`stratum-hub` y Repos)
- **Pipelines CI (`.github/workflows/ci.yml`) en los repositorios:** `actionlint`, `hadolint` (Dockerfiles), `gitleaks` (secretos), `trivy` (escaneo de vulnerabilidades en imágenes), matriz `docker compose --profile <p> config` por cada perfil soportado, *smoke tests* de arranque/healthcheck de al menos un escenario por carga de trabajo, y configuración automatizada de actualización de digests (Renovate/Dependabot) con PRs periódicos.
- **Actualizaciones documentales (Fase B):**
  - Sustituir **"Zero Host Ports"** por **"Zero Public Ports"** explicando las dos excepciones (`NPM_ADMIN_BIND` y `standalone`).
  - Añadir sección explícita de **Responsabilidad Compartida** (Stratum garantiza aislamiento entre organizaciones/capas y hardening base; el operador asume el riesgo residual dentro de su propia red `stratum_<org>_internal` o `stratum_applications`).
  - Actualizar diagramas para los 5 escenarios y matizar el mapeo **ISO 27001 / SOC 2 / GDPR**: en `multi-org` aplica el aislamiento inter-tenant y el borrado atómico por organización/servicio; en `unique-org`, al ser monoorganización con red de aplicaciones compartida, los controles de separación estricta entre clientes externos no aplican igual y la segregación interna descansa en roles BD/credenciales y hardening de app.
  - **Conservar intactos todos los claims de autoría y licencia Apache-2.0** (solo reportar inconsistencias si existen, como las variantes de atribución en `stratum-hub/AUDITORIA.md`).

---

## 9. Riesgos Residuales y Decisiones Abiertas (Para Aprobación de la Arquitecta)

### Riesgos Residuales Aceptados Documentados
1. **Movimiento lateral dentro de red compartida de aplicaciones (`unique-org` Estándar y `multi-org` Estándar):** cualquier app comprometida dentro de `stratum_applications` o `stratum_${TENANT_ORG}_internal` puede intentar conectarse a otra app en esa misma red. **Mitigación:** roles mínimos dedicados en BD + credenciales independientes + perfiles `*-dedicated` para cargas de alto riesgo (Overleaf, Nextcloud) + Disclaimer de Responsabilidad Compartida.
2. **Panel admin de NPM (`:81`) en `stratum_dmz`:** en modo `unique-org`, como NPM es dual-homed entre `gateway_internal` y `stratum_dmz`, un compromiso de NPM expone ambos lados. **Mitigación:** solo el portero y el L4 de BD comparten `stratum_dmz` con NPM (ninguna aplicación está en `stratum_dmz`); además se recomienda autenticar el panel tras Tailscale o Cloudflare Access/WARP en lugar de dejarlo expuesto incluso en local sin MFA.
3. **Licenciamiento SSPL v1 (MongoDB) y AGPL-3.0 (Nextcloud/Overleaf):** riesgo jurídico potencial en despliegues comerciales gestionados si no se valida con asesoría legal antes de comercializar como servicio administrado.

### Decisiones Abiertas (Con Recomendación por Defecto de la Arquitecta)

| ID | Tema | Opción por Defecto (Recomendada) | Alternativa | Impacto en Fase B |
| :--- | :--- | :--- | :--- | :--- |
| **A** | Salida a internet en `stratum_applications` (`unique-org`) | **`stratum_applications` con `internal: true` + `stratum_outbound` opcional** (apagada por defecto; solo web cuando se justifique) | NAT directo en `stratum_applications` + reglas `DOCKER-USER` | Requiere mover descargas `init-nextcloud.sh` a `Dockerfile` en build (resuelve `CON-05`) y da máximo aislamiento sin internet accidental en apps. |
| **B** | Papel de NPM en `multi-org` | **`cloudflared` de cada org → `stratum_${TENANT_ORG}_ingress` → `nginx-org-boundary` directo** (NPM queda **solo** en `unique-org`) | Conservar NPM compartido en `stratum_dmz` también en `multi-org` | Elimina punto único de fallo y superficie compartida entre orgs; actualiza `nginx.conf` de `stratum-org` para permitir HTTP desde `${TENANT_INGRESS_SUBNET}` (`CON-01`). |
| **C** | Deshabilitar comandos críticos en Valkey `8.1` | **`--aclfile` en `/tmp/users.acl` (`0600`)** deshabilitando `-config -module -debug -shutdown` | `--rename-command` en CLI | Verificado en vivo en `valkey:8.1-alpine`; `--aclfile` además evita exponer `--requirepass` en argumentos de proceso. |

### Confirmaciones Puntuales Requeridas Antes de Iniciar la Fase B
1. **Conteo de repositorios:** confirmar si el conteo oficial de Stratum son los **10 repositorios** listados en `stratum-hub` (y `Sentinel-IT` es externo/aparte) o si existe un 11.º repositorio en GitHub `isora-cloud-group`.
2. **Aprobación de nuevos ADRs y punteros:** autorizar la creación de `ADR-0005`, `ADR-0006` y `ADR-0007` junto con la inserción de los punteros propuestos en `ADR-0003` y `ADR-0004`.
3. **`stratum_egress` en `multi-org` (`CON-02`):** confirmar preferencia entre red única `stratum_egress` (`enable_icc: "false"` + `DOCKER-USER`) vs. una red egress por cada organización.
4. **Orden de ejecución en Fase B (tras aprobación):** ramas `feat/unique-org-valkey-20261122` con commits atómicos Conventional Commits en orden **`stratum-core` → `stratum-cli` → `stratum-org` → Tier 3 (primero escenarios 1 y 3 en las 6 cargas → `dedicated` → `standalone`) → `stratum-hub`**, finalizando con captura de ejecución real E2E y `stratum doctor`.
