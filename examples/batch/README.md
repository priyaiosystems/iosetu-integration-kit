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

## Configure processing and workers

Compose passes through the optional variables below from your shell. When a variable is unset, IOSetu uses its own default. For example, set `export IOSETU_WORKER_POOL_SIZE=4` before starting Compose to process up to four files concurrently **inside this container**. The default is twice `runtime.NumCPU()`, the CPU count detected by the IOSetu process, which may differ from allocated ECS vCPUs. Set an explicit size for deterministic concurrency. Size CPU, memory, and the pool together for your workload; the parser buffers input, and an I/O-bound workload can benefit from more workers. The worker pool is distinct from the number of ECS task replicas in a service.

| Variable | Default | Purpose |
| --- | --- | --- |
| `IOSETU_WORKER_POOL_SIZE` | 2 × `runtime.NumCPU()` | Positive number of concurrent workers per container. |
| `IOSETU_WORKER_TIMEOUT` | `5m` | Cooperative processing deadline; duration or seconds. |
| `IOSETU_RETRY_ATTEMPTS` | `3` | Transient retries; `0` disables retries. |
| `IOSETU_RETRY_BACKOFF` | `1s` | Base delay for exponential retry backoff. |
| `IOSETU_PIPELINE_MAX_FILE_SIZE` | `104857600` | Maximum input size in bytes. |
| `IOSETU_PIPELINE_FILE_EXTENSIONS` | `.al3` | Comma-separated input extensions. |
| `IOSETU_PIPELINE_VALIDATION_POLICY` | `allow` | `allow` publishes readable invalid input; `quarantine` routes invalid input to error. |
| `IOSETU_PIPELINE_ENABLE_VALIDATION_REPORT` | `false` | Write validation reports for successful files when the destination is local. |
| `IOSETU_FILENAME_STRATEGY` | `checksum` | `checksum` reduces name collisions; `preserve` keeps the input name and can overwrite. |
| `IOSETU_OUTPUT_FORMAT` | `json` | Comma-separated `json`, `ndjson`, `csv`, and `parquet`; the license must permit each format. |
| `IOSETU_PIPELINE_SHUTDOWN_TIMEOUT` | `30s` | Time to drain work before cancellation; cooperative shutdown can take longer. |
| `IOSETU_PIPELINE_COMPLETION_MANIFEST` | `false` | Enable the completion manifest protocol described below. |
| `IOSETU_PIPELINE_IDENTITY_NAMESPACE` | unset | Stable unique pipeline name, required when completion manifests are enabled. |

Restart the container after changing environment variables. The example binds health and metrics to port 9091; `IOSETU_PORT` configures the container port in other deployments. The Compose example fixes source, destination, and error to local mounts. To use another backend, adapt those settings and mounts, and use an IAM role for AWS credentials in production. `IOSETU_S3_ENDPOINT` is an optional endpoint override; leave it unset for AWS S3.

Compose allows `IOSETU_CONTAINER_STOP_GRACE_PERIOD` to set the container stop grace period; it defaults to `120s`. Set the container or orchestrator grace period above `IOSETU_PIPELINE_SHUTDOWN_TIMEOUT` (default `30s`) plus time for worker cancellation. Cancellation is cooperative and can take longer than the drain timeout.

## Storage and recovery

The product supports these source and destination pairs. Local paths in ECS need persistent storage such as a suitable EFS mount; task-local storage is ephemeral. Configure `IOSETU_PIPELINE_SOURCE`, `IOSETU_PIPELINE_DEST`, and optionally `IOSETU_PIPELINE_ERROR` with local container paths or `s3://bucket/prefix` URIs as appropriate.

| Source | Destination | Example source → destination |
| --- | --- | --- |
| Local/EFS | Local/EFS | `/data/input` → `/data/output` |
| Local/EFS | S3 | `/data/input` → `s3://output-bucket/processed/` |
| S3 | Local/EFS | `s3://input-bucket/incoming/` → `/data/output` |
| S3 | S3 | `s3://input-bucket/incoming/` → `s3://output-bucket/processed/` |

Local source and destination directories must not overlap, including via symlinks; symbolic-link inputs are rejected. Publish complete local inputs by atomic rename, and do not modify them during processing. The filesystem must support advisory locks, atomic hard links, and directory synchronization across hosts when shared. Restrict access to input, output, error, and temporary storage.

For S3 sources, enable bucket versioning and use unique immutable keys for each input version; IOSetu requires a non-null version ID. The task role needs `s3:GetObject`, `s3:GetObjectVersion`, `s3:DeleteObject`, `s3:ListBucket`, and `s3:PutObject` for claim keys. An S3 destination needs `s3:PutObject`, `s3:GetObject`, and sufficient `s3:ListBucket` access; grant consumers read access to manifests and artifacts and any necessary KMS permissions. S3-compatible storage must support conditional creates and deletes and strongly consistent reads of manifest writes. Keep source and destination prefixes non-overlapping when they share a bucket. S3 input is staged as plaintext in private temporary storage: use encrypted, access-controlled storage and clean abandoned staging directories only after confirming no worker uses them.

By default, Pipeline uses legacy direct output and recovery is at least once: publication or notifications can repeat. With `IOSETU_PIPELINE_COMPLETION_MANIFEST=true`, set a stable `IOSETU_PIPELINE_IDENTITY_NAMESPACE`; all workers in that pipeline must share the same namespace, source, destination, and configuration. Never reuse an input path or key for another version. Consumers discover committed manifests, read their listed artifacts, and durably deduplicate by job ID. For horizontal scaling, partition work into disjoint source prefixes; follow the manifest protocol and storage requirements for any workers sharing a pipeline. S3 claims do not expire: after a crash, stop all possible owners before following the product's manual claim recovery procedure. Consult the [Pipeline guide](https://priyaiosystems.com/iosetu/docs/pipeline_guide/) for full configuration, shutdown, manifest, and recovery procedures.

## Health and metrics

The Compose example binds the Pipeline health and Prometheus metrics server to `127.0.0.1:9091` on the host. Check health and scrape metrics with:

```sh
curl -fsS http://127.0.0.1:9091/health
curl -fsS http://127.0.0.1:9091/metrics
```

Pipeline mode does not expose Swagger UI, OpenAPI documents, or per-file submit/status routes. Keep the metrics port reachable only by trusted monitoring clients when adapting this example for a shared host.

Stop with `docker compose -f compose.yaml down`. Remove the external license file with `rm -f "$IOSETU_LICENSE_PATH"` when it is no longer needed. Keep it outside the checkout and out of backups that are not approved for license material. The read-only mount prevents the container from changing the host file; it does not hide the file from host or Docker administrators.

For end-to-end verification from the root of a standalone integration-kit checkout, set `AL3_FILE` to a readable AL3 file and set `IOSETU_PIPELINE_ROOT` to the host directory containing this Compose example's `input/`, `output/`, and `error/` directories. The verifier accepts these names or the `in_1/`, `out/`, and `error/` layout used by some local harnesses. Follow the E2E target instructions in the repository root README.
