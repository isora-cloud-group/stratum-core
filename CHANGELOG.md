# Changelog — Stratum-Core

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.2.0] - 2026-10-24

### Added
- Multi-engine persistence database tier supporting PostgreSQL 16 and MongoDB 7.0 with single-node ReplicaSet (`rs0`) automated initialization.
- Layer 4 TCP Stream Boundary Proxy (`stratum-database-nginx`) for isolated internal streaming.
- Architecture Decision Records (ADRs) in `docs/adr/`.
- Automated GitHub Actions workflow to validate Compose specifications.
- FSL-1.1-Apache-2.0 licensing.

### Changed
- Replaced direct DMZ attachments with isolated internal bridge networks (`internal: true`).
- Hardened Redis and container configurations with CIS Docker Benchmark mount options (`nosuid`, `nodev`, `noexec`).

### Security
- Enforced zero host port publishing across all tiers.
- Dropped unnecessary Linux capabilities (`cap_drop: ALL`) across all daemon containers.
