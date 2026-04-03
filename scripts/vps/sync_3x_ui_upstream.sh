#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]}"
REPO_ROOT="$(cd "$(dirname "${SCRIPT_PATH}")/../.." && pwd)"

sync_upstream() {
  python3 - <<'PY'
import json
import urllib.request
import os

repo_root = os.environ["REPO_ROOT"]
version_file = os.path.join(repo_root, "scripts", "vps", "upstream.version")

with open(version_file, "r") as f:
    current_version = f.read().strip()

print(f"Current version: {current_version}")

url = "https://api.github.com/repos/MHSanaei/3x-ui/releases/latest"
try:
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'})
    with urllib.request.urlopen(req) as response:
        data = json.loads(response.read().decode())
        latest_version = data.get("tag_name")
except Exception as e:
    print(f"ERROR fetching latest version: {e}")
    import sys
    sys.exit(1)

if not latest_version:
    print("Could not parse tag_name from GitHub API.")
    import sys
    sys.exit(1)

if latest_version == current_version:
    print("Already up to date.")
else:
    print(f"Updating to latest version: {latest_version}")
    with open(version_file, "w") as f:
        f.write(latest_version + "\n")
    print(f"{current_version} -> {latest_version}")
PY
}

main() {
  export REPO_ROOT
  sync_upstream
}

main "$@"
