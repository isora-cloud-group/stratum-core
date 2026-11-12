#!/usr/bin/env python3
"""
Stratum Docker Compose & Specification Validator (Pure Python)
Simulates 'docker compose config' without requiring Docker installed.
Validates YAML syntax, POSIX parameter expansion, required variables, and schema.
"""

import os
import re
import sys

try:
    import yaml
except ImportError:
    yaml = None

class ComposeValidator:
    def __init__(self, repo_dir):
        self.repo_dir = os.path.abspath(repo_dir)
        self.repo_name = os.path.basename(self.repo_dir)
        self.errors = []
        self.warnings = []

    def load_env(self, env_path):
        env = {}
        if not os.path.exists(env_path):
            return env
        with open(env_path, 'r', encoding='utf-8') as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith('#'):
                    continue
                if '=' in line:
                    k, v = line.split('=', 1)
                    v = v.strip()
                    if v.startswith('"') and v.endswith('"'):
                        v = v[1:-1]
                    elif v.startswith("'") and v.endswith("'"):
                        v = v[1:-1]
                    elif '#' in v:
                        v = v.split('#')[0].strip()
                    env[k.strip()] = v
        return env

    def evaluate_expression(self, expr, env):
        if ':?' in expr:
            var_name, err = expr.split(':?', 1)
            val = env.get(var_name, '')
            if not val:
                self.errors.append(f"Missing required variable '{var_name}': {err}")
                return "ERROR_MISSING"
            return val
        elif '? ' in expr or (('?' in expr) and not expr.startswith('?')):
            parts = expr.split('?', 1)
            var_name, err = parts[0], parts[1]
            if var_name not in env:
                self.errors.append(f"Unset required variable '{var_name}': {err}")
                return "ERROR_UNSET"
            return env[var_name]
        elif ':-' in expr:
            var_name, default_val = expr.split(':-', 1)
            default_val = self.expand_nested(default_val, env)
            val = env.get(var_name, '')
            return val if val else default_val
        elif '-' in expr:
            var_name, default_val = expr.split('-', 1)
            default_val = self.expand_nested(default_val, env)
            return env.get(var_name, default_val)
        else:
            return env.get(expr, '')

    def expand_nested(self, text, env):
        pattern = re.compile(r'\$\{([^{}]+)\}')
        while pattern.search(text):
            text = pattern.sub(lambda m: self.evaluate_expression(m.group(1), env), text)
        return text

    def expand_compose_content(self, raw_content, env):
        pattern = re.compile(r'\$\{([^{}]+)\}')
        prev = ""
        expanded = raw_content
        max_depth = 5
        depth = 0
        while prev != expanded and depth < max_depth:
            prev = expanded
            expanded = pattern.sub(lambda m: self.evaluate_expression(m.group(1), env), prev)
            depth += 1
        return expanded

    def validate(self):
        compose_path = os.path.join(self.repo_dir, 'docker-compose.yml')
        env_example_path = os.path.join(self.repo_dir, '.env.example')

        if not os.path.exists(compose_path):
            return True

        print(f"\n[TESTING] {self.repo_name}...")
        env = self.load_env(env_example_path)

        with open(compose_path, 'r', encoding='utf-8') as f:
            raw_content = f.read()

        expanded_content = self.expand_compose_content(raw_content, env)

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
            valid_top_keys = {'version', 'name', 'services', 'networks', 'volumes', 'secrets', 'configs', 'x-defaults'}
            for key in parsed.keys():
                if key not in valid_top_keys and not key.startswith('x-'):
                    self.warnings.append(f"Non-standard top-level key: {key}")

            services = parsed.get('services', {})
            if not services:
                self.errors.append("No services defined in docker-compose.yml")
            else:
                for s_name, s_def in services.items():
                    if not isinstance(s_def, dict):
                        self.errors.append(f"Service '{s_name}' is not a dictionary mapping")
                        continue
                    if 'image' not in s_def and 'build' not in s_def:
                        self.errors.append(f"Service '{s_name}' missing both 'image' and 'build'")

        if self.errors:
            print(f"  [FAIL] ({len(self.errors)} errors):")
            for err in self.errors:
                print(f"     - {err}")
            return False
        else:
            print(f"  [OK] PASSED (Valid Compose Specification)")
            if self.warnings:
                for w in self.warnings:
                    print(f"     [WARN] {w}")
            return True

def main():
    root_dir = os.path.abspath(os.path.dirname(__file__))
    if os.path.basename(os.path.dirname(root_dir)) == 'stratum-core':
        parent_dir = os.path.dirname(os.path.dirname(root_dir))
    elif os.path.basename(root_dir) == 'tests':
        parent_dir = os.path.dirname(root_dir)
    else:
        parent_dir = root_dir

    repos = [
        os.path.join(parent_dir, d)
        for d in os.listdir(parent_dir)
        if d.startswith('stratum-') and os.path.isdir(os.path.join(parent_dir, d))
    ]

    all_passed = True
    print("=" * 70)
    print("STRATUM LOCAL SPECIFICATION & COMPOSE VALIDATOR (NO DOCKER DAEMON NEEDED)")
    print("=" * 70)

    for repo in sorted(repos):
        v = ComposeValidator(repo)
        if not v.validate():
            all_passed = False

    core_dir = os.path.dirname(root_dir)
    if not os.path.isdir(os.path.join(core_dir, 'dmz')):
        core_dir = os.path.join(parent_dir, 'stratum-core')
    if os.path.isdir(core_dir):
        for sub in ['dmz', 'gateway', 'database']:
            sub_path = os.path.join(core_dir, sub)
            if os.path.exists(os.path.join(sub_path, 'docker-compose.yml')):
                v = ComposeValidator(sub_path)
                if not v.validate():
                    all_passed = False

    print("=" * 70)
    if all_passed:
        print("[SUCCESS] ALL SPECIFICATIONS VALIDATED SUCCESSFULLY!")
        sys.exit(0)
    else:
        print("[FAILURE] SOME SPECIFICATIONS FAILED VALIDATION. SEE DETAILS ABOVE.")
        sys.exit(1)

if __name__ == '__main__':
    main()
