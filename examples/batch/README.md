# File-driven Pipeline quickstart

Prerequisites: Bash, Docker Compose v2 on a Linux host, an IOSetu image accessible to your account, a current license appropriate for the processing/format, and AL3 files you are permitted to process. The license-entry command uses Bash `read -rsp` and is not portable to a generic POSIX shell. The 1.1.0 image is upcoming: use an actually published tag, not an assumed 1.1.0 tag. This example is local-directory based and does not provide a job submission or job status API. It runs the container as the current host UID/GID so a mode-600 host license file remains readable without widening permissions. Docker administrators and host administrators can still inspect the host file or container. Docker Desktop permission translation is not covered by this example.

1. Create the directories and set the image and license in the current shell (do not save the license in this repository):

```sh
mkdir -p input output error
export IOSETU_IMAGE='your-accessible-registry/iosetu:<published-tag>'
export IOSETU_CONTAINER_UID="$(id -u)"
export IOSETU_CONTAINER_GID="$(id -g)"
read -rsp 'IOSetu license key: ' LICENSE_VALUE; echo
umask 077
LICENSE_PATH=$(mktemp "${TMPDIR:-/tmp}/iosetu-license.XXXXXX")
printf '%s' "$LICENSE_VALUE" > "$LICENSE_PATH"
unset LICENSE_VALUE
chmod 600 "$LICENSE_PATH"
export IOSETU_LICENSE_PATH="$LICENSE_PATH"
```

2. Start the configured Pipeline process:

```sh
docker compose -f compose.yaml up -d
docker compose -f compose.yaml ps
```

3. Copy one or more `.AL3`/`.al3` files into `input/`. Pipeline watches `/data/input` (mounted from `./input`) and writes results under `output/`; failures are routed to `error/` according to the image’s pipeline behavior. The directories are created by the current host user and the container runs with that UID/GID so it can read/write them. Check container logs and those directories to observe processing:

```sh
docker compose -f compose.yaml logs --follow
find output error -maxdepth 2 -type f -print
```

JSON output uses a versioned envelope with the parsed hierarchy under `data` and selected verified-license provenance under `provenance`. Use the IOSetu JSON output schema published with the documentation for the deployed version.

There is no API request ID to poll and no `/status` operation for individual files. This flow is configuration-driven file pickup. Do not infer success from container health alone; inspect output and errors and apply your organization’s validation policy. Use the API examples when your application needs a synchronous per-file HTTP response and validation headers.

## Health and metrics

The Compose example binds the Pipeline health and Prometheus metrics server to `127.0.0.1:9091` on the host. Check health and scrape metrics with:

```sh
curl -fsS http://127.0.0.1:9091/health
curl -fsS http://127.0.0.1:9091/metrics
```

Pipeline mode does not expose Swagger UI, OpenAPI documents, or per-file submit/status routes. Keep the metrics port reachable only by trusted monitoring clients when adapting this example for a shared host.

Stop with `docker compose -f compose.yaml down`. Remove the external license file with `rm -f "$IOSETU_LICENSE_PATH"` when it is no longer needed. Keep it outside the checkout and out of backups that are not approved for license material. The read-only mount prevents the container from changing the host file; it does not hide the file from host or Docker administrators.

For end-to-end verification from the root of a standalone integration-kit checkout, set `AL3_FILE` to a readable AL3 file and set `IOSETU_PIPELINE_ROOT` to the host directory containing this Compose example's `input/`, `output/`, and `error/` directories. The verifier accepts these names or the `in_1/`, `out/`, and `error/` layout used by some local harnesses. Follow the E2E target instructions in the repository root README.
