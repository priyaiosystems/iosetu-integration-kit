#!/usr/bin/env bash

set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
api_dir="$repo_root/examples/api"
fixture=${AL3_FILE:-}
api_url=${IOSETU_URL:-http://127.0.0.1:8080}
while [[ "$api_url" == */ ]]; do
  api_url=${api_url%/}
done

die() {
  echo "verify-api-e2e: $*" >&2
  exit 1
}

for command_name in curl python3 go javac java; do
  command -v "$command_name" >/dev/null 2>&1 || die "required command not found: $command_name"
done
[[ -n "$fixture" ]] || die "set AL3_FILE to a readable AL3 file that you are permitted to process"
[[ -f "$fixture" && -r "$fixture" ]] || die "AL3_FILE is not a readable file: $fixture"
fixture=$(cd -- "$(dirname -- "$fixture")" && printf '%s/%s\n' "$PWD" "$(basename -- "$fixture")")

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/iosetu-api-e2e.XXXXXXXX") || die "could not create a temporary directory"
chmod 0700 -- "$work_dir"
trap 'rm -rf -- "$work_dir"' EXIT
mkdir -m 0700 -- "$work_dir/python" "$work_dir/go" "$work_dir/java"

health_file="$work_dir/health.json"
if ! curl --fail --silent --show-error --max-time 5 "$api_url/health" --output "$health_file"; then
  die "API health check failed at $api_url/health; start the API and wait until it is healthy"
fi
if ! python3 - "$health_file" <<'PY'
import json
import pathlib
import sys

try:
    health = json.loads(pathlib.Path(sys.argv[1]).read_text())
except (OSError, json.JSONDecodeError) as error:
    raise SystemExit(f"invalid health response: {error}")
if health.get("status") != "healthy":
    raise SystemExit("API health response does not report status=healthy")
PY
then
  die "API is not healthy at $api_url/health"
fi

echo "Running Python client against $api_url"
(cd "$work_dir/python" && IOSETU_URL="$api_url" AL3_FILE="$fixture" python3 "$api_dir/parse.py")

echo "Running Go client against $api_url"
(cd "$work_dir/go" && IOSETU_URL="$api_url" AL3_FILE="$fixture" go run "$api_dir/parse.go")

echo "Compiling and running Java client against $api_url"
javac -d "$work_dir/java" "$api_dir/Parse.java"
(cd "$work_dir/java" && IOSETU_URL="$api_url" AL3_FILE="$fixture" java -cp "$work_dir/java" Parse)

fixture_stem=$(basename -- "$fixture")
fixture_stem=${fixture_stem%.*}
python3 - "$work_dir" "$fixture_stem" <<'PY'
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
stem = sys.argv[2]
outputs = [root / language / f"{stem}.json" for language in ("python", "go", "java")]
documents = []
for output in outputs:
    try:
        document = json.loads(output.read_text())
    except (OSError, json.JSONDecodeError) as error:
        raise SystemExit(f"invalid JSON output from {output.parent.name}: {error}")
    if not isinstance(document, dict) or "schemaVersion" not in document or "data" not in document:
        raise SystemExit(f"output from {output.parent.name} is missing schemaVersion or data")
    documents.append(document)

expected = (documents[0]["schemaVersion"], documents[0]["data"])
for language, document in zip(("go", "java"), documents[1:]):
    if (document["schemaVersion"], document["data"]) != expected:
        raise SystemExit(f"{language} output differs from Python in schemaVersion or data")
print("Python, Go, and Java outputs match in schemaVersion and data.")
PY

echo "API client E2E verification passed. Temporary outputs were removed."
