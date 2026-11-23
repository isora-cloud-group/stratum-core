#!/usr/bin/env python3
"""
Stratum Docker Compose & Architectural Invariant Validator (Pure Python)
Supports all 10 Stratum repositories across delegated, isolated, test, outbound,
and worker profiles, plus strict .env.example <-> docker-compose*.yml parity.
"""

import argparse
import glob
import os
import re
import sys

try:
    import yaml
except ImportError:
    yaml = None

VALID_WORKLOAD_PROFILES = {
    "delegated",
    "isolated",
    "test",
    "outbound",
    "worker",
    "delegated-worker",
    "isolated-worker",
    "test-worker",
}

LEGACY_PROFILES = {
    "multi-org",
    "multi-org-dedicated",
    "unique-org",
    "unique-org-dedicated",
    "standalone",
    "all",
    "relational",
    "document",
    "dedicated-db",
}

# Explicit allowlist for variables declared in .env.example that are intentionally
# not interpolated as ${VAR} inside docker-compose*.yml (e.g., host helper scripts,
# native Compose CLI vars, or container runtime env_file keys).
ENV_PARITY_ALLOWLIST = {
    "dmz": {
        "STRATUM_TUNNEL_NETWORK",
        "STRATUM_TUNNEL_SUBNET",
        "STRATUM_OUTBOUND_NETWORK",
        "STRATUM_OUTBOUND_SUBNET",
    },
    "gateway": {
        "COMPOSE_FILE",
    },
    "database": set(),
    "tunnel": set(),
    "stratum-org": set(),
}


class ComposeValidator:
    def __init__(self, repo_dir, is_workload=False, label=None):
        self.repo_dir = os.path.abspath(repo_dir)
        self.repo_name = label or os.path.basename(self.repo_dir)
        self.allowlist_key = self.repo_name
        self.is_workload = is_workload
        self.errors = []
        self.warnings = []

    def load_env(self, env_path):
        env = {}
        if not os.path.exists(env_path):
            return env
        with open(env_path, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if "=" in line:
                    k, v = line.split("=", 1)
                    v = v.strip()
                    if v.startswith('"') and v.endswith('"'):
                        v = v[1:-1]
                    elif v.startswith("'") and v.endswith("'"):
                        v = v[1:-1]
                    elif "#" in v:
                        v = v.split("#")[0].strip()
                    env[k.strip()] = v
        return env

    def evaluate_expression(self, expr, env):
        m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)(:\?|\?|:-|-|:\+|\+)?(.*)$", expr, re.DOTALL)
        if not m:
            return env.get(expr, "")
        var_name, op, rest = m.group(1), m.group(2), m.group(3)
        if op is None:
            return env.get(var_name, "")
        if op == ":?":
            val = env.get(var_name, "")
            if not val:
                self.errors.append(f"Missing required variable '{var_name}': {rest}")
                return "ERROR_MISSING"
            return val
        if op == "?":
            if var_name not in env:
                self.errors.append(f"Unset required variable '{var_name}': {rest}")
                return "ERROR_UNSET"
            return env[var_name]
        if op == ":-":
            val = env.get(var_name, "")
            return val if val else self.expand_nested(rest, env)
        if op == "-":
            if var_name in env:
                return env[var_name]
            return self.expand_nested(rest, env)
        if op == ":+":
            return self.expand_nested(rest, env) if env.get(var_name, "") else ""
        if op == "+":
            return self.expand_nested(rest, env) if var_name in env else ""
        return env.get(expr, "")

    def expand_nested(self, text, env):
        out = []
        i = 0
        n = len(text)
        while i < n:
            if text.startswith("$$", i):
                out.append("$")
                i += 2
                continue
            if text.startswith("${", i):
                depth = 1
                j = i + 2
                while j < n and depth > 0:
                    if text[j] == "{":
                        depth += 1
                    elif text[j] == "}":
                        depth -= 1
                    j += 1
                if depth == 0:
                    expr = text[i + 2 : j - 1]
                    out.append(self.evaluate_expression(expr, env))
                    i = j
                    continue
            out.append(text[i])
            i += 1
        return "".join(out)

    @staticmethod
    def _strip_yaml_comments(text):
        stripped_lines = []
        for line in text.splitlines():
            # Drop pure comment lines and trailing inline comments preceded by space
            if re.match(r"^\s*#", line):
                continue
            cleaned = re.sub(r"\s+#.*$", "", line)
            stripped_lines.append(cleaned)
        return "\n".join(stripped_lines)

    def extract_compose_vars(self, raw_content):
        cleaned = self._strip_yaml_comments(raw_content)
        found = set()
        self._collect_vars_from_text(cleaned, found)
        return found

    def _collect_vars_from_text(self, text, found):
        i = 0
        n = len(text)
        while i < n:
            if text.startswith("$$", i):
                i += 2
                continue
            if text.startswith("${", i):
                depth = 1
                j = i + 2
                while j < n and depth > 0:
                    if text[j] == "{":
                        depth += 1
                    elif text[j] == "}":
                        depth -= 1
                    j += 1
                if depth == 0:
                    expr = text[i + 2 : j - 1]
                    m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)(?::\?|\?|:-|-|:\+|\+)?(.*)$", expr, re.DOTALL)
                    if m:
                        found.add(m.group(1))
                        if m.group(2):
                            self._collect_vars_from_text(m.group(2), found)
                    i = j
                    continue
            i += 1

    def expand_compose_content(self, raw_content, env):
        return self.expand_nested(raw_content, env)

    def _validate_single_compose(self, compose_path, env):
        fname = os.path.basename(compose_path)
        with open(compose_path, "r", encoding="utf-8") as f:
            raw_content = f.read()

        expanded_content = self.expand_compose_content(raw_content, env)

        # Invariant 1: No :latest tags in rendered compose
        if re.search(r"^\s*image:\s*[^\s#]+:latest(\s|$)", expanded_content, re.MULTILINE):
            self.errors.append(f"{fname}: Disallowed ':latest' image tag detected")

        # Invariant 2: No 0.0.0.0 port binding
        if re.search(r"0\.0\.0\.0:\d+:\d+", expanded_content):
            self.errors.append(f"{fname}: Forbidden public binding '0.0.0.0:...' detected")

        parsed = None
        if yaml is not None:
            try:
                parsed = yaml.safe_load(expanded_content)
            except yaml.YAMLError as e:
                self.errors.append(f"{fname}: YAML Syntax Error: {e}")
        else:
            if "services:" not in expanded_content:
                self.errors.append(f"{fname}: Missing 'services:' top-level key")

        if parsed:
            valid_top_keys = {
                "version", "name", "include", "services", "networks",
                "volumes", "secrets", "configs", "x-defaults"
            }
            for key in parsed.keys():
                if key not in valid_top_keys and not key.startswith("x-"):
                    self.warnings.append(f"{fname}: Non-standard top-level key: {key}")

            # Invariant 3: external: true and internal: true must NEVER coexist on same network
            networks = parsed.get("networks", {}) or {}
            for net_name, net_def in networks.items():
                if isinstance(net_def, dict) and net_def.get("external") is True and net_def.get("internal") is True:
                    self.errors.append(
                        f"{fname}: Network '{net_name}' invalidly combines external:true and internal:true"
                    )

            services = parsed.get("services", {}) or {}
            if not services:
                self.errors.append(f"{fname}: No services defined")
            else:
                for s_name, s_def in services.items():
                    if not isinstance(s_def, dict):
                        self.errors.append(f"{fname}: Service '{s_name}' is not a dictionary mapping")
                        continue
                    # Override files like docker-compose.bays.yml extend existing services
                    if fname == "docker-compose.yml" and "image" not in s_def and "build" not in s_def:
                        self.errors.append(f"{fname}: Service '{s_name}' missing both 'image' and 'build'")
                    profs = s_def.get("profiles") or []
                    for prof in profs:
                        if prof in LEGACY_PROFILES:
                            self.errors.append(
                                f"{fname}: Service '{s_name}' uses retired legacy profile '{prof}'"
                            )
                    # Invariant 4: Every workload service must specify explicit profiles from VALID_WORKLOAD_PROFILES
                    if self.is_workload:
                        if not profs:
                            self.errors.append(
                                f"{fname}: Workload service '{s_name}' missing explicit 'profiles:' list"
                            )
                        else:
                            unknown = set(profs) - VALID_WORKLOAD_PROFILES
                            if unknown:
                                self.errors.append(
                                    f"{fname}: Workload service '{s_name}' has invalid profile(s): {sorted(unknown)}"
                                )
                            if self.repo_name in ("stratum-nextcloud", "stratum-overleaf"):
                                for prof in profs:
                                    if prof in ("delegated", "delegated-worker"):
                                        self.errors.append(
                                            f"{fname}: {self.repo_name} supports only 'isolated' and 'test' modes (found '{prof}' on '{s_name}')"
                                        )
                    # Invariant 5: Only 'test' workload profile or explicit gateway NPM admin binds host ports
                    if "ports" in s_def and s_def["ports"]:
                        if self.is_workload and profs != ["test"]:
                            self.errors.append(
                                f"{fname}: Workload service '{s_name}' publishes ports outside 'test' profile"
                            )
                        for p in s_def["ports"]:
                            if not isinstance(p, str):
                                continue
                            if self.is_workload:
                                if not self._is_loopback_bind(p):
                                    self.errors.append(
                                        f"{fname}: Test port binding '{p}' on '{s_name}' must default to loopback"
                                    )
                            elif not self._is_valid_admin_bind(p):
                                self.errors.append(f"{fname}: Disallowed port binding '{p}' on service '{s_name}'")

        return self.extract_compose_vars(raw_content)

    def validate(self):
        compose_files = sorted(glob.glob(os.path.join(self.repo_dir, "docker-compose*.yml")))
        env_example_path = os.path.join(self.repo_dir, ".env.example")

        if not compose_files:
            return True

        print(f"\n[TESTING] {self.repo_name}...")
        env = self.load_env(env_example_path)

        compose_vars = set()
        for cpath in compose_files:
            compose_vars |= self._validate_single_compose(cpath, env)

        # Invariant 6: Strict 1:1 parity between .env.example and docker-compose*.yml variables
        if os.path.exists(env_example_path):
            env_keys = set(env.keys())
            allow_unused = ENV_PARITY_ALLOWLIST.get(self.allowlist_key, set())
            missing_in_env = sorted(compose_vars - env_keys)
            unused_in_compose = sorted(env_keys - compose_vars - allow_unused)
            if missing_in_env:
                self.errors.append(
                    f"Variables used in compose but missing in .env.example: {missing_in_env}"
                )
            if unused_in_compose:
                self.errors.append(
                    f"Variables declared in .env.example but unused in compose (add to allowlist if intentional): {unused_in_compose}"
                )
        else:
            if compose_vars:
                self.errors.append(f"Missing .env.example for compose variables: {sorted(compose_vars)}")

        if self.errors:
            print(f"  [FAIL] ({len(self.errors)} errors):")
            for err in self.errors:
                print(f"     - {err}")
            return False

        print("  [OK] PASSED (Valid Compose Specification, Env Parity & Stratum Invariants)")
        for w in self.warnings:
            print(f"     [WARN] {w}")
        return True

    @staticmethod
    def _is_loopback_bind(port_spec):
        if port_spec.startswith("[::1]:"):
            return True
        ip_part = port_spec.split(":", 1)[0]
        return ip_part in ("127.0.0.1", "::1")

    @staticmethod
    def _is_valid_admin_bind(port_spec):
        if ComposeValidator._is_loopback_bind(port_spec):
            return True
        ip_part = port_spec.split(":", 1)[0]
        octets = ip_part.split(".")
        if len(octets) == 4 and octets[0] == "100":
            try:
                return 64 <= int(octets[1]) <= 127
            except ValueError:
                return False
        return False


def main():
    parser = argparse.ArgumentParser(description="Stratum Compose & Invariant Validator")
    parser.add_argument(
        "--core-only",
        action="store_true",
        help="Validate only stratum-core components (dmz, gateway, database)",
    )
    args = parser.parse_args()

    root_dir = os.path.abspath(os.path.dirname(__file__))
    if os.path.basename(os.path.dirname(root_dir)) == "stratum-core":
        parent_dir = os.path.dirname(os.path.dirname(root_dir))
    elif os.path.basename(root_dir) == "tests":
        parent_dir = os.path.dirname(root_dir)
    else:
        parent_dir = root_dir

    workload_names = {
        "stratum-laravel",
        "stratum-python",
        "stratum-node",
        "stratum-spring",
        "stratum-nextcloud",
        "stratum-overleaf",
    }

    all_passed = True
    print("=" * 70)
    print("STRATUM SPECIFICATION & INVARIANT VALIDATOR")
    print("=" * 70)

    if not args.core_only:
        repos = [
            os.path.join(parent_dir, d)
            for d in os.listdir(parent_dir)
            if d.startswith("stratum-") and os.path.isdir(os.path.join(parent_dir, d))
        ]
        for repo in sorted(repos):
            name = os.path.basename(repo)
            v = ComposeValidator(repo, is_workload=(name in workload_names))
            if not v.validate():
                all_passed = False

        tunnel_dir = os.path.join(parent_dir, "stratum-org", "tunnel")
        if os.path.exists(os.path.join(tunnel_dir, "docker-compose.yml")):
            v = ComposeValidator(tunnel_dir, is_workload=False, label="tunnel")
            if not v.validate():
                all_passed = False

    core_dir = os.path.dirname(root_dir)
    if not os.path.isdir(os.path.join(core_dir, "dmz")):
        core_dir = os.path.join(parent_dir, "stratum-core")
    if os.path.isdir(core_dir):
        for sub in ["dmz", "gateway", "database"]:
            sub_path = os.path.join(core_dir, sub)
            if os.path.exists(os.path.join(sub_path, "docker-compose.yml")):
                v = ComposeValidator(sub_path, is_workload=False)
                if not v.validate():
                    all_passed = False

    print("=" * 70)
    if all_passed:
        print("[SUCCESS] ALL SPECIFICATIONS VALIDATED SUCCESSFULLY!")
        sys.exit(0)
    print("[FAILURE] SOME SPECIFICATIONS FAILED VALIDATION.")
    sys.exit(1)


if __name__ == "__main__":
    main()
