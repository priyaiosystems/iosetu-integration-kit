# IOSetu Integration Kit (starter)




This kit gives you runnable starting points for the IOSetu API, the file-driven Pipeline, and an AWS ECS task definition. Start with the path that matches how your application sends work:




| Workflow | Choose it when | Guide |
| --- | --- | --- |
| Container API | Your application needs to submit one file and receive a response | [Container API steps](#1-container-api) |
| File-driven batch | IOSetu should watch configured folders and process files continuously | [Batch steps](#2-file-driven-batch) |
| AWS | You want a task definition to incorporate into an existing ECS deployment | [CloudFormation](#3-aws-cloudformation) or [Terraform](#4-aws-terraform) |




The API has `POST /v1/parse` for a file request. Pipeline mode is configured with source/destination locations; it has no per-file submit or status API. The AWS task templates define only an ECS task definition. Separate optional listener examples show how to add HTTPS to an existing ALB and target group.


In API mode, the HTTP server also serves health, Prometheus metrics, and API documentation from the configured API port (8080 in these examples). Pipeline mode serves health and Prometheus metrics on its configured `IOSETU_PORT` (9091 in the batch example); it does not expose the API routes or Swagger UI. See the API endpoint reference below and the [batch monitoring endpoints](examples/batch/README.md#health-and-metrics).




## Compatibility and availability




The examples target the container/API 1.1.0 interface. **Version 1.1.0 is upcoming.** Do not assume its image is published or accessible yet. Use an actually published image tag your account can pull, then pin that verified tag in production. Marketplace availability, registry access, licensed operations, and output formats depend on your purchase and deployment. This kit does not include an IOSetu product license.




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




All clients read `IOSETU_URL` and `AL3_FILE`, send raw bytes to `/v1/parse`, require HTTP 200 and all three validation headers, and write a `.json` output only when validation is true. Error responses are not copied to output. Counts vary by input. Source and expected behavior are detailed in [`examples/api/README.md`](examples/api/README.md).
