#!/usr/bin/env python3
"""Call the IOSetu parse, validate, or generate API with the standard library."""
import json
import os
import pathlib
import ssl
import tempfile
import sys
import urllib.error
import urllib.request

base = os.environ.get("IOSETU_URL", "http://localhost:8080").rstrip("/")
operation = os.environ.get("IOSETU_OPERATION", "parse")
formats = {"application/json": ".json", "application/x-ndjson": ".ndjson",
           "text/csv": ".csv", "application/x-parquet": ".parquet"}
if operation not in ("parse", "validate", "generate"):
    sys.exit("IOSETU_OPERATION must be parse, validate, or generate")
accept = os.environ.get("IOSETU_ACCEPT", "application/json")
if operation == "parse" and accept not in formats:
    sys.exit("Unsupported IOSETU_ACCEPT")
source = pathlib.Path(os.environ.get("IOSETU_REQUEST_JSON", "generate-request.json") if operation == "generate"
                      else os.environ.get("AL3_FILE", "policy.AL3"))
if not source.is_file():
    sys.exit(f"Input file does not exist: {source}")
request = urllib.request.Request(
    f"{base}/v1/{operation}", data=source.read_bytes(),
    headers={"Content-Type": "application/json" if operation == "generate" else "application/octet-stream",
             "Accept": accept if operation == "parse" else "application/json"}, method="POST")
try:
    ca_bundle = os.environ.get("IOSETU_CA_BUNDLE")
    tls_context = None
    if ca_bundle:
        tls_context = ssl.create_default_context()
        tls_context.load_verify_locations(cafile=ca_bundle)
    try:
        response = urllib.request.urlopen(request, timeout=60, context=tls_context)
    except urllib.error.HTTPError as error:
        if operation != "generate" or error.code != 422:
            sys.exit(f"IOSetu returned HTTP {error.code}; response body omitted to avoid logging sensitive details")
        response = error
    with response:
        status, body, headers = response.status, response.read(), response.headers
except (urllib.error.URLError, TimeoutError) as error:
    sys.exit(f"Could not reach IOSetu: {error}")
if status != 200 and not (operation == "generate" and status == 422):
    sys.exit(f"Unexpected response: HTTP {status}")
summary = f"HTTP {status}"
generation_response = body if operation == "generate" and status == 200 else None
if operation == "parse":
    validation = headers.get("X-IOSetu-Validation-Status")
    errors = headers.get("X-IOSetu-Error-Count")
    warnings = headers.get("X-IOSetu-Warning-Count")
    if not validation or not errors or not warnings:
        sys.exit("Validation headers missing or incomplete")
    if validation.lower() != "true":
        sys.exit(f"Input failed validation: errors={errors}; warnings={warnings}; use /v1/validate for details")
    summary += f"; validation={validation.lower()}; errors={errors}; warnings={warnings}"
    default_out = source.stem + formats[accept]
    if accept == "application/json":
        try:
            json.loads(body, parse_constant=lambda value: (_ for _ in ()).throw(ValueError(value)))
        except (ValueError, UnicodeDecodeError):
            sys.exit("Invalid JSON parse response; output not published")
elif operation == "generate":
    default_out = source.stem + ".AL3"
    if status == 200:
        try:
            result = json.loads(body, parse_constant=lambda value: (_ for _ in ()).throw(ValueError(value)))
            if not isinstance(result, dict) or not isinstance(result.get("validation"), dict) or result["validation"].get("valid") is not True or not isinstance(result.get("data"), str):
                raise ValueError("missing valid output")
            body = result["data"].encode("utf-8")
        except (ValueError, UnicodeDecodeError):
            sys.exit("Invalid or unsuccessful generation response; output not published")
else:
    default_out = source.stem + ".validate-response.json"
out = pathlib.Path(os.environ.get("IOSETU_OUTPUT", default_out))
if status == 422:
    out = pathlib.Path(str(out) + ".generate-error.json")
def same_file(first, second):
    return first.resolve() == second.resolve() or (first.exists() and second.exists() and os.path.samefile(first, second))

report = pathlib.Path(str(out) + ".generate-response.json") if generation_response is not None else None
if same_file(out, source) or (report is not None and (same_file(report, source) or same_file(report, out))):
    sys.exit("Output and response report must differ from the input and each other")

def publish(path, contents):
    fd, temporary_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=path.parent)
    tmp = pathlib.Path(temporary_name)
    try:
        with os.fdopen(fd, "wb") as temporary:
            temporary.write(contents)
        tmp.replace(path)
    except Exception:
        tmp.unlink(missing_ok=True)
        raise

if report is not None:
    publish(report, generation_response)
    print(f"Wrote generation response {report}; inspect warnings")
publish(out, body)
print(f"{summary}; wrote {out}")
if status == 422:
    sys.exit("Generation was rejected; inspect the saved validation response")
