# API integration examples

The Python, Go, and Java examples support parsing, validation, and generation using the same environment variables. They require a reachable IOSetu API, an appropriate license, and input you are permitted to process. The examples target the documented 1.1.0 interface; check the deployed service's `/v1/openapi.yaml` for its exact contract.

| Operation | Input | Response | Minimum plan |
| --- | --- | --- | --- |
| `parse` (default) | AL3 bytes | JSON, NDJSON, CSV, or Parquet | Starter for JSON; Pro for other formats |
| `validate` | AL3 bytes | JSON validation report | Starter |
| `generate` | JSON request with `policies` | JSON response containing AL3 and validation | Pro |

Set the common variables and run one client from this directory:

```sh
export IOSETU_URL=http://localhost:8080
export AL3_FILE=/path/to/policy.AL3
python3 parse.py
# or: go run parse.go
# or: javac Parse.java && java Parse
```

The default writes `policy.json` in the current directory, after checking HTTP 200 and the three validation headers. A false or missing validation status prevents publication; an HTTP 200 alone does not imply valid AL3. Inspect warnings and use the validate operation for details. Outputs are created with owner-only permissions on POSIX systems. Java uses its filesystem provider's temporary-file ACL/default permissions if POSIX attributes are unavailable; use a private directory and check your platform's permissions.

## Parse output formats

Set `IOSETU_OPERATION=parse` and choose the desired `IOSETU_ACCEPT` before running any of the commands above:

| Format | `IOSETU_ACCEPT` | Default extension |
| --- | --- | --- |
| JSON | `application/json` | `.json` |
| NDJSON | `application/x-ndjson` | `.ndjson` |
| CSV | `text/csv` | `.csv` |
| Parquet | `application/x-parquet` | `.parquet` |

For example, `IOSETU_ACCEPT=text/csv python3 parse.py` requests CSV. Set `IOSETU_OUTPUT` to choose a different destination, which must differ from the input. IOSetu may stream parse output; a failed transfer is an error even after HTTP 200. These examples wait for the transfer to finish before replacing the output and check JSON syntax for JSON parse responses. NDJSON, CSV, and Parquet content is not validated; no format check detects every possible truncated response. Check the output against the deployed schema and your application requirements before using it.

The API also accepts `text/plain` AL3 or multipart form data in a `file` field. For example:

```sh
curl -sS -D response.headers -o response.body \
  -F "file=@${AL3_FILE}" "$IOSETU_URL/v1/parse"
```

Protect response files, check the HTTP status and validation headers, and validate the downloaded format before publishing it.

## Validate AL3

```sh
export IOSETU_OPERATION=validate
python3 parse.py
# or: go run parse.go
# or: java Parse
```

The client writes `policy.validate-response.json` containing the server's JSON report. HTTP 200 reports that the request completed; inspect the report's `valid`, `errors`, and `warnings` values to decide whether the input is acceptable. `IOSETU_OUTPUT` overrides the destination.

## Generate AL3

Prepare a JSON request for your transaction and set `IOSETU_REQUEST_JSON` to its path:

```sh
export IOSETU_OPERATION=generate
export IOSETU_REQUEST_JSON=/secure/path/generate-request.json
python3 parse.py
# or: go run parse.go
# or: java Parse
```

The request has a top-level `policies` array of AL3 groups. Groups have `code` and `dataElements` keyed by AL3 field description, and may have `children`, `level`, `processingLevel`, and `iteration`. [`generate-request.json`](generate-request.json) shows the shape only: its empty data elements do not represent a complete transaction and the server may reject it. Use the deployed schema and your trading partner's requirements to construct real requests; parse output is not necessarily a generation request.

Set `requireEnvelope` to `true` to require a top-level 1MHG first and 3MTG last, without extra or nested message headers/trailers or trailer children. The default accepts fragments. This checks minimum framing; apply your transaction and partner validation separately. Unknown request and group properties are ignored and reported as warnings.

For HTTP 200, clients parse the JSON response, require `validation.valid` to be the boolean `true`, and write the `data` string as UTF-8 AL3 to `generate-request.AL3`, or to `IOSETU_OUTPUT` if supplied. A missing or invalid response, or unsuccessful validation, prevents publication. The full response, including warnings about ignored fields, is saved privately alongside the AL3 as `<output>.generate-response.json`. Inspect the warnings before using the generated file. The report is written first, so it can remain if writing the AL3 subsequently fails. A 422 response is saved separately as `<output>.generate-error.json` and the client exits nonzero. Other non-200 responses exit nonzero without saving their bodies. Check the deployed OpenAPI contract for version-specific response fields.

## Limits, TLS, and operations

Parse and validate accept AL3 up to 10 MiB, with up to 64 KiB multipart overhead; generate accepts JSON up to 10 MiB. Malformed requests return 400 and oversized requests return 413. A 403 indicates the license lacks an operation or format entitlement; 503 indicates a license verification or grace-period problem. Check the deployed contract for version-specific behavior.

HTTPS clients verify the server certificate and hostname using system trust by default. For an organization/private CA, set `IOSETU_CA_BUNDLE=/secure/path/company-ca.pem` to add PEM CA certificates while retaining system roots. Java may instead use a configured JVM trust store. Use HTTPS for deployed environments; loopback HTTP is for local development. No credentials or license key are included in these examples.
