#!/usr/bin/env bash

set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
fixture=${AL3_FILE:-}
api_client="$repo_root/examples/api/parse.py"
api_url=${IOSETU_URL:-http://127.0.0.1:8080}
worker_url=${IOSETU_PIPELINE_HEALTH_URL:-http://127.0.0.1:9091}
while [[ "$api_url" == */ ]]; do api_url=${api_url%/}; done
while [[ "$worker_url" == */ ]]; do worker_url=${worker_url%/}; done

die() {
  echo "verify-batch-e2e: $*" >&2
  exit 1
}

for command_name in curl python3; do
  command -v "$command_name" >/dev/null 2>&1 || die "required command not found: $command_name"
done
[[ $(id -u) -ne 0 ]] || die "run this target as the regular user that owns the local pipeline directories"
[[ -n "$fixture" ]] || die "set AL3_FILE to a readable AL3 file that you are permitted to process"
[[ -f "$fixture" && -r "$fixture" ]] || die "AL3_FILE is not a readable file: $fixture"
fixture=$(cd -- "$(dirname -- "$fixture")" && printf '%s/%s\n' "$PWD" "$(basename -- "$fixture")")

if [[ -n ${IOSETU_PIPELINE_ROOT:-} ]]; then
  pipeline_root=$IOSETU_PIPELINE_ROOT
elif [[ -n ${IOSETU_STATE_DIR:-} ]]; then
  pipeline_root="$IOSETU_STATE_DIR/iosetu-local-compose/pipeline"
else
  state_root=${XDG_STATE_HOME:-"${HOME:?HOME must be set}/.local/state"}
  [[ "$state_root" == /* ]] || die "XDG_STATE_HOME must be an absolute path"
  pipeline_root="$state_root/iosetu-local-compose/pipeline"
fi
[[ "$pipeline_root" == /* ]] || die "IOSETU_PIPELINE_ROOT / IOSETU_STATE_DIR must resolve to an absolute path"
if [[ -d "$pipeline_root/in_1" ]]; then
  input_dir="$pipeline_root/in_1"
elif [[ -d "$pipeline_root/input" ]]; then
  input_dir="$pipeline_root/input"
else
  input_dir="$pipeline_root/in_1"
fi
if [[ -d "$pipeline_root/out" ]]; then
  output_dir="$pipeline_root/out"
else
  output_dir="$pipeline_root/output"
fi
error_dir="$pipeline_root/error"
for directory in "$input_dir" "$output_dir" "$error_dir"; do
  [[ -d "$directory" && -O "$directory" && -w "$directory" ]] || die "pipeline directory is missing, not owned by the current user, or not writable: $directory; run the pipeline as the regular user that owns these directories and wait for its worker to become healthy"
done

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/iosetu-batch-e2e.XXXXXXXX") || die "could not create a temporary directory"
chmod 0700 -- "$work_dir"
run_id=""
test_passed=0
cleanup() {
  local exit_code=$?
  trap - EXIT
  if [[ $test_passed -eq 1 && -n "$run_id" ]]; then
    shopt -s nullglob
    local output_files=("$output_dir/${run_id}_"*.json)
    local error_files=("$error_dir/$run_id"*)
    rm -f -- "$input_dir/${run_id}.AL3" "$output_dir/${run_id}.AL3.report.json" "${output_files[@]}" "${error_files[@]}"
  elif [[ -n "$run_id" ]]; then
    echo "Batch test artifacts were retained for diagnosis: prefix $run_id" >&2
    echo "Input: $input_dir/${run_id}.AL3; output: $output_dir; errors: $error_dir" >&2
  fi
  rm -rf -- "$work_dir"
  exit "$exit_code"
}
trap cleanup EXIT
mkdir -m 0700 -- "$work_dir/api"

health_file="$work_dir/api-health.json"
if ! curl --fail --silent --show-error --max-time 5 "$api_url/health" --output "$health_file"; then
  die "API health check failed at $api_url/health"
fi
if ! python3 - "$health_file" <<'PY'
import json
import pathlib
import sys

try:
    health = json.loads(pathlib.Path(sys.argv[1]).read_text())
except (OSError, json.JSONDecodeError) as error:
    raise SystemExit(f"invalid API health response: {error}")
if health.get("status") != "healthy":
    raise SystemExit("API health response does not report status=healthy")
PY
then
  die "API is not healthy at $api_url/health"
fi
if ! curl --fail --silent --show-error --max-time 5 "$worker_url/health" --output /dev/null; then
  die "worker-1 health check failed at $worker_url/health; wait until make docker-status shows worker-1 healthy"
fi

echo "Preparing API baseline from AL3_FILE"
(cd "$work_dir/api" && IOSETU_URL="$api_url" AL3_FILE="$fixture" python3 "$api_client")
fixture_name=$(basename -- "$fixture")
fixture_stem=${fixture_name%.*}
api_output="$work_dir/api/${fixture_stem}.json"
[[ -s "$api_output" ]] || die "API client did not create its expected JSON output"

run_id="iosetu-batch-e2e-$(python3 -c 'import secrets; print(secrets.token_hex(8))')"
input_path="$input_dir/${run_id}.AL3"
report_path="$output_dir/${run_id}.AL3.report.json"
cp -- "$fixture" "$input_path"
chmod 0600 -- "$input_path"
echo "Submitted one sanitized AL3 copy to worker-1; waiting up to 90 seconds for JSON and validation report"

report_is_success() {
  python3 - "$report_path" <<'PY' >/dev/null 2>&1
import json
import pathlib
import sys

try:
    report = json.loads(pathlib.Path(sys.argv[1]).read_text())
except (OSError, json.JSONDecodeError):
    raise SystemExit(1)  # The writer may still be creating the report.
if not isinstance(report, dict) or report.get("status") != "success":
    raise SystemExit(2)  # A complete report says this run did not succeed.
PY
}

output_path=""
for ((second = 0; second < 90; second++)); do
  shopt -s nullglob
  output_files=("$output_dir/${run_id}_"*.json)
  error_files=("$error_dir/$run_id"*)
  if ((${#error_files[@]} > 0)); then
    die "pipeline placed the test input in the error folder; inspect make docker-logs"
  fi
  if ((${#output_files[@]} == 1)) && [[ -s "$report_path" ]]; then
    if report_is_success; then
      output_path=${output_files[0]}
      break
    else
      report_status=$?
      if [[ $report_status -eq 2 ]]; then
        die "pipeline validation report did not report success"
      fi
    fi
  elif ((${#output_files[@]} > 1)); then
    die "pipeline created multiple JSON outputs for prefix $run_id"
  fi
  sleep 1
done
[[ -n "$output_path" ]] || die "timed out waiting for pipeline output/report; check worker license entitlement and make docker-logs"

if ! python3 - "$api_output" "$output_path" "$report_path" <<'PY'
import json
import pathlib
import sys

api_path, batch_path, report_path = map(pathlib.Path, sys.argv[1:])
try:
    api = json.loads(api_path.read_text())
    batch = json.loads(batch_path.read_text())
    report = json.loads(report_path.read_text())
except (OSError, json.JSONDecodeError) as error:
    raise SystemExit(f"invalid API, batch, or report JSON: {error}")
for label, document in (("API", api), ("batch", batch)):
    if not isinstance(document, dict) or "schemaVersion" not in document or "data" not in document:
        raise SystemExit(f"{label} JSON is missing schemaVersion or data")
if report.get("status") != "success":
    raise SystemExit("pipeline validation report did not report success")
if (api["schemaVersion"], api["data"]) != (batch["schemaVersion"], batch["data"]):
    raise SystemExit("batch output differs from API output in schemaVersion or data")
print("Batch output matches API schemaVersion and data; validation report is successful.")
PY
then
  die "batch output comparison failed; test artifacts were retained"
fi

test_passed=1
echo "Batch pipeline E2E verification passed. Test-owned input, output, and report files will be removed."
