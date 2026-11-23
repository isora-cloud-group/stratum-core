# Manual de Operación y Despliegue Paso a Paso — Stratum-Core
### Stratum Sovereign Multi-Tenant Architecture — Isolation-by-Design Tooling Suite

> **«Aislamiento por diseño, no por disciplina»**  
> *(“Isolation by design, not by discipline”)*
>
> *Stratum es una arquitectura de referencia y un conjunto de herramientas para operar múltiples organizaciones (inquilinos) sobre una misma infraestructura, con aislamiento de red por organización y un plano de control administrativo en línea de comandos. Está diseñada para reducir la dependencia de la disciplina operativa en el aislamiento entre inquilinos, y no constituye garantía de resultado.*

**Componente:** Plataforma Núcleo e Infraestructura Base (Tier 1)  
**Versión:** 3.1.0  
**Licencia:** Apache License, Version 2.0 (Apache-2.0)  
**Titularidad:** Sandra Gabriela Puerto Torres / Isora Cloud Group  
**Contacto y Soporte:** `contact@isora.com.co` | [https://sandrapuerto.com](https://sandrapuerto.com)

> 📖 Ver también las decisiones arquitectónicas en [docs/adr/README.md](adr/README.md) y licencias de contenedores base en [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

---

## 📋 Tabla de Contenidos
1. [Introducción y Topología Unificada de Tier 1](#1-introducción-y-topología-unificada-de-tier-1)
2. [Prerrequisitos del Host Linux y Pool `/28`](#2-prerrequisitos-del-host-linux-y-pool-28)
3. [Estructura del Directorio de Stratum-Core](#3-estructura-del-directorio-de-stratum-core)
4. [Secuencia de Despliegue Obligatoria](#4-secuencia-de-despliegue-obligatoria)
5. [Fase 0 y 1: Redes Kernel, Firewall DOCKER-USER y DMZ (`dmz/`)](#5-fase-0-y-1-redes-kernel-firewall-docker-user-y-dmz-dmz)
6. [Fase 2: Despliegue de la Capa de Persistencia Aislada (`database/`)](#6-fase-2-despliegue-de-la-capa-de-persistencia-aislada-database)
7. [Fase 3: Despliegue del Gateway Central NPM (`gateway/`)](#7-fase-3-despliegue-del-gateway-central-npm-gateway)
8. [Verificación Integral de Salud y Aislamiento](#8-verificación-integral-de-salud-y-aislamiento)
9. [Operaciones de Respaldo y Troubleshooting](#9-operaciones-de-respaldo-y-troubleshooting)

---

## 1. Introducción y Topología Unificada de Tier 1

`stratum-core` constituye la base Tier 1 compartida para despliegues con **una o múltiples organizaciones**. Toda organización opera mediante una instancia universal de `stratum-org` con su propio túnel aislado (`stratum-org/tunnel/`), bahía privada (`stratum_<org>_ingress`), caché Valkey 8.1 con ACLs y enrutador Nginx.

Se compone de tres subsistemas desacoplados + scripts de kernel:
1. **`dmz/`**: Define la red ciega `stratum_dmz` (`10.201.0.0/26`, `ip_range: 10.201.0.32/27`, `internal: true`) y el contenedor `stratum-dmz-anchor`.
2. **`database/`**: Motores centrales PostgreSQL 16 (`scram-sha-256`) y MongoDB 8.0 (`rs0`) en `stratum_database_internal` (`10.201.0.192/28`, `internal: true`), mediados por `nginx-database` (`stratum-database-core`), que bloquea explícitamente `${NPM_DMZ_IP}` (`deny 10.201.0.10;`).
3. **`gateway/`**: Ejecuta únicamente el multiplexor HTTP/L7 central `stratum-gateway-npm` (`10.201.0.10` en DMZ) conectado a todas las bahías `stratum_<org>_ingress` vía `docker-compose.bays.yml` y expuesto administrativamente solo en `127.0.0.1` o Tailscale (`100.64.0.0/10`) sobre `stratum_npm_admin_local`.

---

## 2. Prerrequisitos del Host Linux y Pool `/28`

* **Sistema Operativo:** Host Linux real (`x86_64` o `arm64`, Ubuntu 22.04/24.04 LTS o Debian 12) con netfilter `DOCKER-USER`. *(Las verificaciones finales de aislamiento kernel y firewall no deben realizarse en Docker Desktop para Windows/macOS.)*
* **Motor:** Docker Engine v24.0+ y Docker Compose v2.20+.
* **Verificación previa de colisión de rutas (obligatoria):** Antes de crear redes, verifique en el servidor que `10.200.0.0/16` y `10.201.0.0/16` no se solapen con rutas VPC, VPN o LAN existentes:
  ```bash
  ip route show | grep -E '10\.20[01]\.' || echo "Sin colisión en tabla de rutas"
  docker network ls
  ```
* **Configuración única de `/etc/docker/daemon.json`:**
  ```json
  {
    "default-address-pools": [
      { "base": "10.200.0.0/16", "size": 28 }
    ],
    "live-restore": true
  }
  ```
  Aplique el cambio con `sudo systemctl restart docker`.

---

## 3. Estructura del Directorio de Stratum-Core

```
stratum-core/
├── scripts/
│   ├── init-core-networks.sh   # stratum_tunnel (10.201.0.64/26) y stratum_outbound opcional
│   ├── stratum-firewall.sh     # Cadenas DOCKER-USER IPv4/IPv6 + systemd
│   └── verify-isolation.sh     # Auditoría en vivo de aislamiento y bahías
├── dmz/                        # Red DMZ 10.201.0.0/26 (ip_range .32/27) + anchor
├── database/                   # Postgres 16 + MongoDB 8.0 + proxy L4 (nginx.conf.template)
├── gateway/                    # NPM central + docker-compose.bays.yml
├── tests/validate_specs.py     # Validador Compose + paridad 1:1 .env.example
└── docs/                       # ADRs (0001-0008) y este manual
```

---

## 4. Secuencia de Despliegue Obligatoria

```text
Paso 0: daemon.json (/28) + verify routes + ./scripts/init-core-networks.sh + stratum-firewall.sh apply
Paso 1: dmz/        ───► Crea stratum_dmz (10.201.0.0/26, internal: true)
Paso 2: database/   ───► Arranca Postgres 16 / MongoDB 8.0 + proxy L4 (deny NPM_DMZ_IP)
Paso 3: gateway/    ───► Arranca NPM central (10.201.0.10 + admin localhost/Tailscale)
Paso 4: stratum-org/tunnel/ ──► Crea bahía stratum_<org>_ingress + cloudflared
Paso 5: stratum-org/        ──► Arranca router + Valkey ACL en stratum_<org>_internal
Paso 6: workloads/          ──► Aplicaciones en perfil delegated | isolated | test
```

---

## 5. Fase 0 y 1: Redes Kernel, Firewall DOCKER-USER y DMZ (`dmz/`)

```bash
cd /ruta/a/stratum-core
./scripts/init-core-networks.sh            # Opcional: añadir --with-outbound
sudo ./scripts/stratum-firewall.sh apply
sudo ./scripts/stratum-firewall.sh install-systemd

cd dmz
cp .env.example .env && chmod 600 .env
docker compose up -d
```

Verificación esperada:
```bash
docker network inspect stratum_dmz --format '{{.Internal}}'
# Salida esperada: true
```

---

## 6. Fase 2: Despliegue de la Capa de Persistencia Aislada (`database/`)

```bash
cd /ruta/a/stratum-core/database
cp .env.example .env && chmod 600 .env
POSTGRES_ROOT_PASS=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 24)
MONGO_ROOT_PASS=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 24)
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$POSTGRES_ROOT_PASS|" .env
sed -i "s|^MONGO_ROOT_PASSWORD=.*|MONGO_ROOT_PASSWORD=$MONGO_ROOT_PASS|" .env
docker compose up -d
docker compose ps
```

Contenedores saludables esperados: `stratum-database-nginx`, `stratum-database-postgres`, `stratum-database-mongodb`.

---

## 7. Fase 3: Despliegue del Gateway Central NPM (`gateway/`)

```bash
cd /ruta/a/stratum-core/gateway
cp .env.example .env && chmod 600 .env
# Revise NPM_ADMIN_BIND (127.0.0.1 por defecto o IP Tailscale 100.64.0.0/10; NUNCA 0.0.0.0)
docker compose up -d
```

* `gateway/.env` configura `COMPOSE_FILE=docker-compose.yml:docker-compose.bays.yml`. Al crear organizaciones con `stratum org create <org>`, `stratum-cli` conecta la bahía `stratum_<org>_ingress` al NPM vivo y regenera `docker-compose.bays.yml` de forma atómica.
* En cada Proxy Host de NPM apunte al router de la organización (`nginx-org-<org>:80` sobre `stratum_dmz`) con credenciales robustas + MFA en `:81`.

---

## 8. Verificación Integral de Salud y Aislamiento

```bash
./scripts/verify-isolation.sh
python3 tests/validate_specs.py --core-only
stratum doctor
```

---

## 9. Operaciones de Respaldo y Troubleshooting

* **Respaldos:** `stratum backup <org> <servicio> --engine postgres|mongo`
* **Error en `/healthz` de `nginx-database`:** Verifique que `NPM_DMZ_IP` esté definido en `database/.env` y que `./nginx/nginx.conf.template` esté montado en modo lectura (`envsubst` genera `/tmp/nginx.conf`).
* **Bahía desconectada tras recrear NPM:** Ejecute `stratum doctor --reconcile` para reconectar bahías activas y regenerar `gateway/docker-compose.bays.yml`.
