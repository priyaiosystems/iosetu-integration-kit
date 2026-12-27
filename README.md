# IOSetu Integration Kit

This kit gives you runnable starting points for the IOSetu API, the file-driven Pipeline, and an AWS ECS task definition. Start with the path that matches how your application sends work:

| Workflow | Choose it when | Guide |
| --- | --- | --- |
| Container API | Your application needs to submit one file and receive a response | [Container API steps](#1-container-api) |
| File-driven batch | IOSetu should watch configured folders and process files continuously | [Batch steps](#2-file-driven-batch) |
| AWS | You want a task definition to incorporate into an existing ECS deployment | [CloudFormation](#3-aws-cloudformation) or [Terraform](#4-aws-terraform) |

The API supports `POST /v1/parse`, `POST /v1/validate`, and `POST /v1/generate`. Pipeline mode is configured with source/destination locations; it has no per-file submit or status API. The AWS task templates define only an ECS task definition. Separate optional listener examples show how to add HTTPS to an existing ALB and target group.

In API mode, the HTTP server also serves health, Prometheus metrics, and API documentation from the configured API port (8080 in these examples). Pipeline mode serves health and Prometheus metrics on its configured `IOSETU_PORT` (9091 in the batch example); it does not expose the API routes or Swagger UI. See the API endpoint reference below and the [batch monitoring endpoints](examples/batch/README.md#health-and-metrics).

## Compatibility and availability

The examples target the container/API 1.1.0 interface. **Version 1.1.0 is upcoming.** Do not assume its image is published or accessible yet. Use an actually published image tag your account can pull, then pin that verified tag in production. Marketplace availability, registry access, licensed operations, and output formats depend on your purchase and deployment. This kit does not include an IOSetu product license.

## Feature and entitlement overview

| Capability | Interface | Minimum plan |
| --- | --- | --- |
| Parse AL3 to JSON, validate AL3 | API `/v1/parse`, `/v1/validate` | Starter |
| Parse to NDJSON, CSV, or Parquet | API `/v1/parse` with the corresponding `Accept` header | Pro |
| Generate AL3 from JSON | API `/v1/generate` | Pro |
| File-driven processing | Pipeline mode | Pro |
| Health, metrics, and interactive API documentation | `/health`, `/metrics`, `/swagger/index.html`, `/v1/openapi.yaml` | Check your deployment |

Entitlements are checked from the signed license and its permitted formats on each protected request. The [API examples](examples/api/README.md) cover each operation and output format. See the official [API guide](https://priyaiosystems.com/iosetu/docs/api_guide/), and [documentation home](https://priyaiosystems.com/iosetu/docs/) for deployment, telemetry, output schemas, and version-specific capabilities. The running service's `/v1/openapi.yaml` is the canonical contract for that deployment.

## License and secret handling

The container accepts `IOSETU_LICENSE_KEY` or `IOSETU_LICENSE_FILE`. These examples use a file or secret reference where practical. Never commit a license key, put it in a template parameter, or put it in shell command arguments. Restrict access to the source file/secret and avoid printing environment variables. A read-only container mount does not conceal a file from host or Docker administrators.

## 1. Container API

### Prerequisites

- Docker Engine and access to a published IOSetu image.
- A current license key for the operation and output format you plan to use.
- An AL3 file that you are permitted to process.
- `curl` for the request check; Python 3, Go, or Java 11+ only if you run the matching client sample.

### Start the API container

Set a published image and prepare a private license file outside this checkout. The following commands require Bash on Linux; `mktemp` creates the file with private permissions:

```sh
export IOSETU_IMAGE='your-accessible-registry/iosetu:<published-tag>'
umask 077
LICENSE_PATH=$(mktemp "${TMPDIR:-/tmp}/iosetu-license.XXXXXX")
read -rsp 'IOSetu license key: ' LICENSE_VALUE; echo
printf '%s' "$LICENSE_VALUE" > "$LICENSE_PATH"
unset LICENSE_VALUE
chmod 600 "$LICENSE_PATH"
```

Start the API container and wait for its health endpoint:

```sh
docker run -d --name iosetu-api \
  --user "$(id -u):$(id -g)" \
  -p 8080:8080 \
  -e IOSETU_MODE=api \
  -e IOSETU_PORT=8080 \
  -e IOSETU_LICENSE_FILE=/run/secrets/iosetu-license \
  -v "$LICENSE_PATH:/run/secrets/iosetu-license:ro" \
  "$IOSETU_IMAGE"
curl -fsS http://localhost:8080/health
```

The container is run as the current Linux host UID/GID so it can read the mode-600 file. The key is supplied as a read-only mount. Host and Docker administrators can still inspect it. Docker Desktop permission translation is not covered by this command. Stop the container and remove the external file when finished:

```sh
docker rm -f iosetu-api
rm -f "$LICENSE_PATH"
```

### Health, metrics, and API documentation

With the API container running on port 8080, these endpoints are available:

| Method and path | Purpose |
| --- | --- |
| `GET /health` | Health check used by container and deployment probes. |
| `GET /metrics` | Prometheus exposition endpoint. |
| `GET /swagger/index.html` | Interactive Swagger UI. |
| `GET /v1/openapi.yaml` | Canonical OpenAPI 3 YAML specification. |
| `GET /openapi.yaml` | Legacy compatibility URL; redirects to `/swagger/doc.json` (Swagger 2 JSON). |

Examples:

```sh
curl -fsS http://localhost:8080/health
curl -fsS http://localhost:8080/metrics
curl -fsS http://localhost:8080/v1/openapi.yaml -o openapi.yaml
```

Open `http://localhost:8080/swagger/index.html` in a browser for the interactive API reference. In a deployed environment, use the service's HTTPS URL and make metrics access available only to the monitoring systems that need it.

### Run a direct API request

```sh
export IOSETU_URL=http://localhost:8080
export AL3_FILE=/path/to/policy.AL3
umask 077
curl --fail -sS -D response.headers -o response.json \
  -H 'Content-Type: application/octet-stream' -H 'Accept: application/json' \
  --data-binary "@$AL3_FILE" "$IOSETU_URL/v1/parse"
cat response.headers
```

Check `X-IOSetu-Validation-Status`, `X-IOSetu-Error-Count`, and `X-IOSetu-Warning-Count`. HTTP 200 means parse output was returned; validation can still be false. Treat missing validation headers as unknown/failure. Call `/v1/validate` with the same input for detailed validation results. Do not publish output when validation is false unless your application explicitly allows it.

### Run a language client

All clients default to parsing `AL3_FILE` as JSON, require HTTP 200 and all three validation headers, and publish output only when validation is true. They also support validation, generation, and all parse formats through environment variables; see the [API examples](examples/api/README.md) for commands, response handling, and format limits. Error responses are not copied to parse output.

Python 3, standard library only:

```sh
cd examples/api
export IOSETU_URL=http://localhost:8080
export AL3_FILE=/path/to/policy.AL3
python3 parse.py
```

Go, standard library only:

```sh
cd examples/api
export IOSETU_URL=http://localhost:8080
export AL3_FILE=/path/to/policy.AL3
go run parse.go
```

Java 11 or newer, standard library only:

```sh
cd examples/api
export IOSETU_URL=http://localhost:8080
export AL3_FILE=/path/to/policy.AL3
javac Parse.java
java Parse
```

### TLS for API clients

For a deployed API, set `IOSETU_URL` to its HTTPS endpoint, for example `https://iosetu-api.example.com`. Python, Go, and Java verify the certificate chain and hostname using the platform's normal trust configuration. Do not disable certificate checks. Local Docker examples use plain HTTP on loopback only.

If the endpoint uses an organization/private CA, provide a PEM file containing the CA certificate(s) to each client with `IOSETU_CA_BUNDLE=/secure/path/company-ca.pem`. The samples add this CA to the platform's usual trusted roots and keep hostname checks enabled. Protect the CA file from unauthorized changes. A certificate for a different hostname or an untrusted issuer must fail the TLS handshake. For Java deployments that centrally manage trust, the normal JVM trust store (`javax.net.ssl.trustStore`) may be configured instead.

```sh
export IOSETU_URL=https://iosetu-api.example.com
export IOSETU_CA_BUNDLE=/secure/path/company-ca.pem # omit for public/system-trusted certificates
export AL3_FILE=/path/to/policy.AL3
```

### TLS termination with an existing AWS ALB

The task-definition templates default to container port 8080. Configure HTTPS at an existing Application Load Balancer (ALB): the separate listener examples attach an ACM certificate to port 443 and forward to an existing target group. The ACM certificate must cover the DNS name clients use and must be in the same AWS region as the ALB. The caller remains responsible for DNS, ALB and target-group setup, health checks, security groups, and restricting task ingress to the ALB. Do not expose the task port publicly.

CloudFormation listener example (requires the existing ALB, target group, and certificate ARN):

```sh
aws cloudformation deploy \
  --template-file deploy/aws/listener/https-listener.yaml \
  --stack-name iosetu-api-https-listener \
  --parameter-overrides \
    LoadBalancerArn="$LOAD_BALANCER_ARN" \
    TargetGroupArn="$TARGET_GROUP_ARN" \
    CertificateArn="$ACM_CERTIFICATE_ARN"
```

Terraform listener example:

```sh
cd deploy/aws/listener
terraform init
terraform validate
terraform apply \
  -var="load_balancer_arn=$LOAD_BALANCER_ARN" \
  -var="target_group_arn=$TARGET_GROUP_ARN" \
  -var="certificate_arn=$ACM_CERTIFICATE_ARN"
```

The listener snippets do not create an ALB, target group, ECS service, network, or security groups. See [`deploy/aws/listener/https-listener.yaml`](deploy/aws/listener/https-listener.yaml) and [`deploy/aws/listener/https-listener.tf`](deploy/aws/listener/https-listener.tf).

Expected: `policy.json` in the current directory and a summary like `HTTP 200; validation=true; errors=0; warnings=0; wrote policy.json`. Invalid input or missing headers exits nonzero without publishing output. Python/Go create owner-only POSIX files. Java requests owner-read/write permissions for its temporary output on POSIX filesystems; on non-POSIX systems it uses provider defaults. It falls back from atomic rename when the filesystem does not support it. Use a private working directory and confirm platform permissions for non-POSIX filesystems.

## 2. File-driven batch

Prerequisites and exact steps are in [`examples/batch/README.md`](examples/batch/README.md). That guide uses Docker Compose v2, a published accessible image, an external license file, and local input/output/error directories. The Compose configuration sets `IOSETU_PIPELINE_SOURCE`, `IOSETU_PIPELINE_DEST`, and `IOSETU_PIPELINE_ERROR`; copy files into the configured input directory and inspect output/error directories and logs. There is no submit endpoint, request ID, or per-file status API.

The guide covers local/EFS and S3 source and destination combinations, format and validation options, worker tuning, completion manifests, and recovery. `IOSETU_WORKER_POOL_SIZE` controls concurrent files within one task and defaults to twice `runtime.NumCPU()`, the CPU count detected by IOSetu, which may differ from allocated ECS vCPUs. Set it explicitly for deterministic concurrency. Your ECS service's desired count controls the number of tasks; scale Pipeline using disjoint input prefixes or the documented shared-pipeline manifest protocol.

## 3. AWS CloudFormation

This template registers an API or Pipeline ECS Fargate task definition. It does not create a VPC, ECS cluster, service, load balancer, security groups, IAM roles, autoscaling, or CloudWatch log group. You must already have those resources and wire this task definition into a service yourself. API mode is the default.

Prerequisites: AWS CLI configured for the target account/region, permission to create a task definition and CloudFormation stack, an accessible published image URI, a Secrets Manager secret whose `SecretString` is the license key, execution/task role ARNs, and an existing CloudWatch log group. The execution role must be able to pull the image, write logs, and read the secret (plus `kms:Decrypt` if applicable).

1. Set deployment-specific values. Do not set the license value in this command; pass only the secret ARN.
2. Validate and create the task-definition stack:

```sh
aws cloudformation validate-template --template-body file://deploy/aws/ecs-task-definition.yaml
aws cloudformation deploy \
  --template-file deploy/aws/ecs-task-definition.yaml \
  --stack-name iosetu-api-task \
  --parameter-overrides \
    ImageUri="$IOSETU_IMAGE" \
    ExecutionRoleArn="$EXECUTION_ROLE_ARN" \
    TaskRoleArn="$TASK_ROLE_ARN" \
    LicenseSecretArn="$LICENSE_SECRET_ARN" \
    LogGroupName="$LOG_GROUP_NAME"
```

Use a single-token stack name such as `iosetu-api-task` (without spaces). Expected: CloudFormation creates a task definition and outputs its ARN. No API endpoint is created; your existing ECS service/networking must run the task and expose port 8080. Template source: [`deploy/aws/ecs-task-definition.yaml`](deploy/aws/ecs-task-definition.yaml).

For a Pipeline task using S3 input and output, replace the mode-specific parameters in the same deploy command with:

```sh
Mode=pipeline PipelineSource=s3://input-bucket/incoming/ \
PipelineDest=s3://output-bucket/processed/ WorkerPoolSize=4 \
PipelineCompletionManifest=true PipelineIdentityNamespace=claims-pipeline
```

Supply those as additional values after `--parameter-overrides`; use your own buckets and a stable pipeline namespace. `WorkerPoolSize` is optional; omitting it leaves the per-task IOSetu default. For local paths, configure the existing EFS filesystem and access point using `EfsFileSystemId`, `EfsAccessPointId`, and `EfsMountPath`, then use paths under that mount. The EFS access point, task role permissions, networking, storage semantics, and directories must already be in place. See [storage and recovery](examples/batch/README.md#storage-and-recovery) for S3 IAM, versioning, worker coordination, and replay requirements.

## 4. AWS Terraform

Terraform defines the same task-definition-only resource. Prerequisites are the same as CloudFormation, plus Terraform 1.5+ and AWS provider 5+ configured for the target account/region. The log group and roles must already exist. The secret ARN is safe to pass as a variable; never pass the secret contents.

```sh
cd deploy/aws
terraform init
terraform validate
terraform plan \
  -var="image_uri=$IOSETU_IMAGE" \
  -var="execution_role_arn=$EXECUTION_ROLE_ARN" \
  -var="task_role_arn=$TASK_ROLE_ARN" \
  -var="license_secret_arn=$LICENSE_SECRET_ARN" \
  -var="log_group_name=$LOG_GROUP_NAME"
terraform apply \
  -var="image_uri=$IOSETU_IMAGE" \
  -var="execution_role_arn=$EXECUTION_ROLE_ARN" \
  -var="task_role_arn=$TASK_ROLE_ARN" \
  -var="license_secret_arn=$LICENSE_SECRET_ARN" \
  -var="log_group_name=$LOG_GROUP_NAME"
```

Expected: Terraform registers an ECS task definition and prints its ARN. No endpoint or running service is created. Template source: [`deploy/aws/ecs-task-definition.tf`](deploy/aws/ecs-task-definition.tf).

To plan or apply a Pipeline task, add these options to either Terraform command:

```sh
-var='mode=pipeline' \
-var='pipeline_source=s3://input-bucket/incoming/' \
-var='pipeline_dest=s3://output-bucket/processed/' \
-var='worker_pool_size=4' \
-var='pipeline_completion_manifest=true' \
-var='pipeline_identity_namespace=claims-pipeline'
```

For local paths, provide `efs_file_system_id`, `efs_access_point_id`, and `efs_mount_path` for an existing EFS setup and use paths under the mount. The task role needs EFS client permissions and the task must have network access to EFS. These templates define a task, not an ECS service; configure task replica count and networking in your existing service. A separate task definition or service per source prefix gives each shard its own configuration.

### AWS configuration reference

The CloudFormation parameters and Terraform variables expose equivalent settings. `ContainerStopTimeout` (`container_stop_timeout` in Terraform) defaults to 120 seconds, the Fargate maximum. Keep it above the Pipeline shutdown timeout (30 seconds by default) plus time for worker cancellation; cancellation is cooperative and may take longer than the drain timeout. Pipeline environment defaults, format entitlements, and recovery are described in the [batch guide](examples/batch/README.md#configure-processing-and-workers).

For API CORS, `IOSETU_ALLOW_ORIGINS` accepts a comma-separated list and defaults to `*`. Enable tracing with `IOSETU_TELEMETRY_ENABLED`. Leave the OTLP endpoint empty or unset to use IOSetu's exporter default; to override it, supply a full HTTP(S) collector URL such as `https://collector:4318`. Configure your network and collector so the task can reach that endpoint.

For container TLS, supply both `IOSETU_TLS_CERT` and `IOSETU_TLS_KEY` as paths to files inside the container. The templates pass the paths, not the certificate or private key contents. Mount the files and make them readable by the container before starting the task. The optional EFS access-point mount can provide those files; you are responsible for securely provisioning them and protecting the private key. These templates register task definitions only; the ECS service and networking must be configured separately.

| CloudFormation | Terraform | Purpose |
| --- | --- | --- |
| `Mode`, `Port` | `mode`, `port` | API or Pipeline mode and container health/API port. |
| `AllowOrigins` | `allow_origins` | Comma-separated API CORS origins; defaults to `*`. |
| `TlsCertPath`, `TlsKeyPath` | `tls_cert_path`, `tls_key_path` | Paths to the mounted certificate and private key; set both together. |
| `TelemetryEnabled`, `OtlpEndpoint` | `telemetry_enabled`, `otlp_endpoint` | Enable tracing and optionally provide a full HTTP(S) OTLP collector URL. |
| `PipelineSource`, `PipelineDest`, `PipelineError` | `pipeline_source`, `pipeline_dest`, `pipeline_error` | Local/EFS paths or S3 URIs; source and destination are required in Pipeline mode. |
| `WorkerPoolSize`, `WorkerTimeout` | `worker_pool_size`, `worker_timeout` | Per-task concurrency and processing deadline. |
| `RetryAttempts`, `RetryBackoff` | `retry_attempts`, `retry_backoff` | Transient retry policy. |
| `PipelineMaxFileSize`, `PipelineFileExtensions` | `pipeline_max_file_size`, `pipeline_file_extensions` | Input size in bytes and file filter. |
| `PipelineValidationPolicy`, `PipelineEnableValidationReport` | `pipeline_validation_policy`, `pipeline_enable_validation_report` | Validation handling and local reports. |
| `FilenameStrategy`, `OutputFormat` | `filename_strategy`, `output_format` | Output naming and formats. |
| `PipelineShutdownTimeout` | `pipeline_shutdown_timeout` | Grace period for draining Pipeline work. |
| `ContainerStopTimeout` | `container_stop_timeout` | ECS container stop timeout in seconds; maximum 120 on Fargate. |
| `PipelineCompletionManifest`, `PipelineIdentityNamespace` | `pipeline_completion_manifest`, `pipeline_identity_namespace` | Completion protocol and required stable namespace. |
| `S3Endpoint` | `s3_endpoint` | Optional S3 endpoint override. |
| `EfsFileSystemId`, `EfsAccessPointId`, `EfsMountPath` | `efs_file_system_id`, `efs_access_point_id`, `efs_mount_path` | Optional existing EFS access point and container mount. |

## Troubleshooting

- **Container cannot start or pull image:** verify the image URI/tag is published and your account has registry access. Check sanitized container logs and task events.
- **License error or HTTP 403:** check secret value completeness/expiry, secret access permissions, and plan entitlements for the operation/format. Do not copy the key into an issue or logs.
- **HTTP 503:** inspect service health and sanitized logs for license verification or grace-period failure; verify the task can read the configured secret and follow your renewal process.
- **HTTP 200 but validation is false:** parsing succeeded, but data validation failed. Use `/v1/validate` for details and apply your acceptance policy.
- **Validation headers missing:** treat validation as unknown. Check gateways/proxies for stripped headers and verify the server version.
- **HTTP 413:** parse and validate accept AL3 input up to 10 MiB, with up to 64 KiB extra multipart overhead; generate accepts JSON up to 10 MiB. Check the API contract for the deployed version.
- **HTTP 422 on generate:** the request was processed but generated output failed validation. Inspect the saved response and correct the request.
- **Batch does not process a file:** check the configured source/destination mounts, file extension, permissions, and logs. Pipeline has no submit/status endpoint.
- **CloudFormation/Terraform creates a task definition but no endpoint:** this is expected. These starter templates do not create or configure an ECS service, load balancer, VPC, or security groups.
- **AWS task fails to fetch license:** check execution-role access to the secret and KMS key, secret ARN/region, and pre-existing log group.

## License scope

The [Apache-2.0 LICENSE](LICENSE) applies only to files in this directory. It does not grant a license to IOSetu software, a commercial license key, or rights to use the IOSetu name, logo, or other trademarks.

## Local checks

Clone this repository and run all commands from its root; no IOSetu source checkout is needed. `make check` checks Python syntax and Go compilation; if available, it also runs Java compilation, Docker Compose validation, `cfn-lint`, and Terraform formatting/init/validation. It does not deploy resources or call a live IOSetu endpoint. Missing tools are reported as skipped.

### End-to-end checks against a running local deployment

The E2E targets use the clients in this checkout and an AL3 file that you provide. They do not include or download sample/customer data. Set `AL3_FILE` to a file you are permitted to process, and start an API deployment with the required license before running the API check:

```sh
export IOSETU_URL=http://127.0.0.1:8080
export AL3_FILE=/secure/path/to/policy.AL3
make verify-api-e2e
```

The API target runs the Python, Go, and Java clients, then compares their `schemaVersion` and `data` fields. For batch E2E, start a pipeline configured with the same host directories used by the target. The default root is `${XDG_STATE_HOME:-$HOME/.local/state}/iosetu-local-compose/pipeline`; set `IOSETU_PIPELINE_ROOT` to the exact directory containing pipeline input, output, and error folders (`in_1/` or `input/`, `out/` or `output/`, and `error/`), or set `IOSETU_STATE_DIR` to the state directory whose `iosetu-local-compose/pipeline` child contains them:

```sh
export IOSETU_PIPELINE_ROOT=/absolute/path/to/pipeline
export IOSETU_PIPELINE_HEALTH_URL=http://127.0.0.1:9091
make verify-batch-e2e
```

Alternatively, set `IOSETU_STATE_DIR=/absolute/path/to/state` and omit `IOSETU_PIPELINE_ROOT`. The batch target submits a private test copy of `AL3_FILE`, compares pipeline output with the API result, and removes only its own files after success. On failure, it retains its uniquely prefixed files and prints their locations for diagnosis. Run as the regular user that owns and can write to the configured pipeline directories. Both targets require `curl` and `python3`; the API target also requires `go`, `javac`, and `java`. They contact the live endpoints you configure, so they are separate from `make check`.
