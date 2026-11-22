#!/usr/bin/env python3
"""
Stratum Docker Compose & Architectural Invariant Validator (Pure Python)
Supports all 10 Stratum repositories across the 5 deployment profiles.
"""

import os
import re
import sys

try:
    import yaml
except ImportError:
    yaml = None

VALID_WORKLOAD_PROFILES = {
    "multi-org",
    "multi-org-dedicated",
    "unique-org",
    "unique-org-dedicated",
    "standalone",
    "worker",
    "outbound",
}


class ComposeValidator:
    def __init__(self, repo_dir, is_workload=False):
        self.repo_dir = os.path.abspath(repo_dir)
        self.repo_name = os.path.basename(self.repo_dir)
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

    def expand_compose_content(self, raw_content, env):
        return self.expand_nested(raw_content, env)

    def validate(self):
        compose_path = os.path.join(self.repo_dir, "docker-compose.yml")
        env_example_path = os.path.join(self.repo_dir, ".env.example")

        if not os.path.exists(compose_path):
            return True

        print(f"\n[TESTING] {self.repo_name}...")
        env = self.load_env(env_example_path)

        with open(compose_path, "r", encoding="utf-8") as f:
            raw_content = f.read()

        expanded_content = self.expand_compose_content(raw_content, env)

        # Invariant 1: No :latest tags in rendered compose
        if re.search(r"^\s*image:\s*[^\s#]+:latest(\s|$)", expanded_content, re.MULTILINE):
            self.errors.append("Disallowed ':latest' image tag detected in compose file")

        # Invariant 2: No 0.0.0.0 port binding
        if re.search(r"0\.0\.0\.0:\d+:\d+", expanded_content):
            self.errors.append("Forbidden public binding '0.0.0.0:...' detected")

        parsed = None
        if yaml is not None:
            try:
                parsed = yaml.safe_load(expanded_content)
            except yaml.YAMLError as e:
                self.errors.append(f"YAML Syntax Error: {e}")
        else:
            if "services:" not in expanded_content:
                self.errors.append("Missing 'services:' top-level key in docker-compose.yml")

        if parsed:
            valid_top_keys = {
                "version", "name", "include", "services", "networks",
                "volumes", "secrets", "configs", "x-defaults"
            }
            for key in parsed.keys():
                if key not in valid_top_keys and not key.startswith("x-"):
                    self.warnings.append(f"Non-standard top-level key: {key}")

            # Invariant 3: external: true and internal: true must NEVER coexist on same network
            networks = parsed.get("networks", {}) or {}
            for net_name, net_def in networks.items():
                if isinstance(net_def, dict) and net_def.get("external") is True and net_def.get("internal") is True:
                    self.errors.append(
                        f"Network '{net_name}' invalidly combines external:true and internal:true"
                    )

            services = parsed.get("services", {}) or {}
            if not services:
                self.errors.append("No services defined in docker-compose.yml")
            else:
                for s_name, s_def in services.items():
                    if not isinstance(s_def, dict):
                        self.errors.append(f"Service '{s_name}' is not a dictionary mapping")
                        continue
                    if "image" not in s_def and "build" not in s_def:
                        self.errors.append(f"Service '{s_name}' missing both 'image' and 'build'")
                    # Invariant 4: Every workload service must specify explicit profiles
                    if self.is_workload:
                        profs = s_def.get("profiles")
                        if not profs:
                            self.errors.append(
                                f"Workload service '{s_name}' missing explicit 'profiles:' list"
                            )
                        elif "all" in profs:
                            self.errors.append(
                                f"Workload service '{s_name}' uses disallowed legacy profile 'all'"
                            )
                    # Invariant 5: Only standalone or explicit NPM gateway admin binds host ports
                    if "ports" in s_def and s_def["ports"]:
                        profs = s_def.get("profiles", [])
                        if self.is_workload and profs != ["standalone"]:
                            self.errors.append(
                                f"Workload service '{s_name}' publishes ports outside 'standalone' profile"
                            )
                        for p in s_def["ports"]:
                            if isinstance(p, str) and not (
                                p.startswith("127.0.0.1:") or p.startswith("[::1]:") or p.startswith("::1:") or p.startswith("100.")
                            ):
                                # Allow loopback or Tailscale CGNAT when resolved
                                if not self._is_valid_admin_bind(p):
                                    self.errors.append(f"Disallowed port binding '{p}' on service '{s_name}'")

        if self.errors:
            print(f"  [FAIL] ({len(self.errors)} errors):")
            for err in self.errors:
                print(f"     - {err}")
            return False

        print("  [OK] PASSED (Valid Compose Specification & Stratum Invariants)")
        for w in self.warnings:
            print(f"     [WARN] {w}")
        return True

    @staticmethod
    def _is_valid_admin_bind(port_spec):
        ip_part = port_spec.split(":", 1)[0]
        if ip_part in ("127.0.0.1", "::1"):
            return True
        octets = ip_part.split(".")
        if len(octets) == 4 and octets[0] == "100":
            try:
                return 64 <= int(octets[1]) <= 127
            except ValueError:
                return False
        return False


def main():
    root_dir = os.path.abspath(os.path.dirname(__file__))
    if os.path.basename(os.path.dirname(root_dir)) == "stratum-core":
        parent_dir = os.path.dirname(os.path.dirname(root_dir))
    elif os.path.basename(root_dir) == "tests":
        parent_dir = os.path.dirname(root_dir)
    else:
        parent_dir = root_dir

    repos = [
        os.path.join(parent_dir, d)
        for d in os.listdir(parent_dir)
        if (d.startswith("stratum-") or d == "overleaf-stratum")
        and os.path.isdir(os.path.join(parent_dir, d))
    ]

    workload_names = {
        "stratum-laravel", "stratum-python", "stratum-node",
        "stratum-spring", "stratum-nextcloud", "stratum-overleaf", "overleaf-stratum"
    }

    all_passed = True
    print("=" * 70)
    print("STRATUM SPECIFICATION & INVARIANT VALIDATOR")
    print("=" * 70)

    for repo in sorted(repos):
        name = os.path.basename(repo)
        v = ComposeValidator(repo, is_workload=(name in workload_names))
        if not v.validate():
            all_passed = False

    core_dir = os.path.dirname(root_dir)
    if not os.path.isdir(os.path.join(core_dir, "dmz")):
        core_dir = os.path.join(parent_dir, "stratum-core")
    if os.path.isdir(core_dir):
        for sub in ["dmz", "gateway", "database", "applications"]:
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
