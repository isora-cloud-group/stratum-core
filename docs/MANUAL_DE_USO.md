# Manual de Operación y Despliegue Paso a Paso — Stratum-Core
### Stratum Sovereign Multi-Tenant Architecture — Isolation-by-Design Tooling Suite

> **«Aislamiento por diseño, no por disciplina»**  
> *(“Isolation by design, not by discipline”)*
>
> *Stratum es una arquitectura de referencia y un conjunto de herramientas para operar múltiples organizaciones (inquilinos) sobre una misma infraestructura, con aislamiento de red por organización y un plano de control administrativo en línea de comandos. Está diseñada para reducir la dependencia de la disciplina operativa en el aislamiento entre inquilinos, y no constituye garantía de resultado.*

**Componente:** Plataforma Núcleo e Infraestructura Base (Tier 1)  
**Versión:** 2.0.0  
**Licencia:** Apache License, Version 2.0 (Apache-2.0)  
**Titularidad:** Sandra Gabriela Puerto Torres / Isora Cloud Group  
**Contacto y Soporte:** `contact@isora.com.co` | [https://sandrapuerto.com](https://sandrapuerto.com)

---

## 📋 Tabla de Contenidos
1. [Introducción y Arquitectura de Tier 1](#1-introducción-y-arquitectura-de-tier-1)
2. [Requisitos del Servidor y del Sistema Operativo](#2-requisitos-del-servidor-y-del-sistema-operativo)
3. [Estructura del Directorio de Stratum-Core](#3-estructura-del-directorio-de-stratum-core)
4. [Secuencia de Despliegue Obligatoria](#4-secuencia-de-despliegue-obligatoria)
5. [Fase 1: Despliegue de la Red DMZ y Contenedor de Anclaje (dmz/)](#5-fase-1-despliegue-de-la-red-dmz-y-contenedor-de-anclaje-dmz)
6. [Fase 2: Despliegue de la Capa de Persistencia Aislada (database/)](#6-fase-2-despliegue-de-la-capa-de-persistencia-aislada-database)
7. [Fase 3: Despliegue del Gateway Perimetral y Túneles (gateway/)](#7-fase-3-despliegue-del-gateway-perimetral-y-túneles-gateway)
8. [Verificación Integral de Salud y Aislamiento](#8-verificación-integral-de-salud-y-aislamiento)
9. [Operaciones de Respaldo y Restauración Central](#9-operaciones-de-respaldo-y-restauración-central)
10. [Resolución de Problemas Frecuentes (Troubleshooting)](#10-resolución-de-problemas-frecuentes-troubleshooting)

---

## 1. Introducción y Arquitectura de Tier 1

`stratum-core` constituye la base fundamental sobre la que se construyen y operan las islas de inquilinos (`stratum-org`) y las cargas de trabajo consumidoras (`stratum-laravel`, `stratum-overleaf`).

Se compone de tres subsistemas desacoplados:
1. **`dmz/`**: Define la red bridge perimetral `stratum_dmz` y el contenedor de anclaje `stratum-dmz-anchor` para garantizar la persistencia de la red incluso ante el reinicio de servicios.
2. **`database/`**: Motores de datos (PostgreSQL 16 y MongoDB 7.0 clúster) aislados en una red ciega (`internal: true`) sin conexión al exterior, mediados por un proxy TCP stream L4.
3. **`gateway/`**: Enrutador perimetral central (Nginx Proxy Manager) y túneles cifrados salientes de Cloudflare sin apertura de puertos en el firewall del host.

---

## 2. Requisitos del Servidor y del Sistema Operativo

* **Sistema Operativo:** Linux (Ubuntu 22.04/24.04 LTS, Debian 12, o RHEL 9).
* **Motor de Contenedores:** Docker Engine v24.0+ y Docker Compose v2.20+.
* **Herramientas de Soporte:** `curl`, `jq`, `openssl`, `git`.
* **Privilegios:** Acceso administrativo `sudo` para inicializar volúmenes y permisos.

---

## 3. Estructura del Directorio de Stratum-Core

```
stratum-core/
├── dmz/                    # Fase 1: Red perimetral DMZ y contenedor de anclaje
│   ├── docker-compose.yml
│   └── README.md
├── database/               # Fase 2: Motores de persistencia y proxy L4
│   ├── docker-compose.yml
│   ├── .env.example
│   ├── nginx/
│   │   └── nginx.conf
│   └── README.md
├── gateway/                # Fase 3: Ingress perimetral y túneles
│   ├── docker-compose.yml
│   ├── .env.example
│   └── README.md
├── docs/                   # Documentación y registros de arquitectura
│   ├── adr/                # Architectural Decision Records (ADR-0001, 0002, 0003)
│   └── MANUAL_DE_USO.md    # Este manual de operaciones
├── LICENSE                 # Apache License, Version 2.0
└── README.md               # Resumen ejecutivo del repositorio
```

---

## 4. Secuencia de Despliegue Obligatoria

> [!CAUTION]
> El orden de inicialización es estricto. La red DMZ debe existir antes de iniciar la base de datos o el gateway.

```
Paso 1: dmz/      ───► Crea stratum_dmz y levanta anchor
                         │
                         ▼
Paso 2: database/ ───► Conecta proxy L4 a stratum_dmz y arranca motores
                         │
                         ▼
Paso 3: gateway/  ───► Conecta ingress a stratum_dmz e inicia túneles
```

---

## 5. Fase 1: Despliegue de la Red DMZ y Contenedor de Anclaje (dmz/)

Navegue al directorio de la DMZ y levante el servicio:

```bash
cd /ruta/a/stratum-core/dmz
docker compose up -d
```

### Verificación
```bash
docker ps --filter "name=stratum-dmz-anchor" --format "{{.Names}}: {{.Status}}"
# Salida esperada: stratum-dmz-anchor: Up (healthy)

docker network ls --filter "name=stratum_dmz"
# Debe listar la red stratum_dmz con driver bridge
```

---

## 6. Fase 2: Despliegue de la Capa de Persistencia Aislada (database/)

Navegue al directorio de base de datos, configure variables e inicie los motores:

```bash
cd /ruta/a/stratum-core/database
cp .env.example .env
nano .env
```

### Inyección de Secretos Maestros
Genere contraseñas seguras para los superusuarios de PostgreSQL y MongoDB:

```bash
POSTGRES_ROOT_PASS=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 24)
MONGO_ROOT_PASS=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 24)

sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$POSTGRES_ROOT_PASS|" .env
sed -i "s|^MONGO_ROOT_PASSWORD=.*|MONGO_ROOT_PASSWORD=$MONGO_ROOT_PASS|" .env
```

### Puesta en Marcha
```bash
docker compose up -d
```

### Comprobación de Servicios
```bash
docker compose ps
```
Debe observar en estado `healthy`:
* `stratum-database-nginx` (Proxy L4 Stream)
* `stratum-database-postgres` (PostgreSQL 16)
* `stratum-database-mongodb` (MongoDB 7.0 clúster rs0)

---

## 7. Fase 3: Despliegue del Gateway Perimetral y Túneles (gateway/)

Navegue al directorio del gateway y configure las credenciales del panel de control:

```bash
cd /ruta/a/stratum-core/gateway
cp .env.example .env
nano .env
```

Inicie el enrutador de ingreso:
```bash
docker compose up -d
```

### Verificación del Gateway
```bash
docker compose ps
```
El contenedor `stratum-gateway-npm` estará conectado a `stratum_dmz` y a la red interna del gateway (`stratum_gateway_internal`), listo para recibir tráfico de los túneles Cloudflare de las organizaciones.

---

## 8. Verificación Integral de Salud y Aislamiento

Puede auditar el estado global de la plataforma ejecutando Stratum-CLI:

```bash
stratum doctor
```

O inspeccionando directamente el aislamiento de red:
```bash
# 1. Verificar que la red ciega de datos NO tenga salida externa
docker network inspect stratum_database_internal --format '{{.Internal}}'
# Salida esperada: true

# 2. Verificar que los motores de DB no publiquen puertos en el host
docker port stratum-database-postgres
docker port stratum-database-mongodb
# Salida esperada: (vacío, sin puertos mapeados en el host)
```

---

## 9. Operaciones de Respaldo y Restauración Central

### Respaldo Determinista con Stratum-CLI
```bash
# Respaldar la base de datos de PostgreSQL de un servicio de un inquilino
stratum backup isora portal --engine postgres

# Respaldar la base de datos documental de MongoDB de un servicio de un inquilino
stratum backup isora overleaf --engine mongo
```

Los respaldos se almacenan cifrados o comprimidos con marca de tiempo en la ruta configurada (por defecto `stratum-backups/`).

---

## 10. Resolución de Problemas Frecuentes (Troubleshooting)

### Error: `network stratum_dmz already exists` al desplegar dmz/
* **Causa:** La red ya fue creada previamente por Docker.
* **Solución:** `docker compose up -d` la adoptará sin problemas. Si hay inconsistencia, ejecute `docker network prune` (asegurándose de que no afecte otros servicios).

### Error: MongoDB Replica Set `rs0` no se autoconfigura
* **Causa:** El contenedor transitorio `mongodb-init-replicaset` corrió antes de que el motor completara el arranque en frío.
* **Solución:**
  ```bash
  docker compose restart mongodb-init-replicaset
  docker compose logs mongodb-init-replicaset
  ```
