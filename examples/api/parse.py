#!/usr/bin/env python3
"""Parse one AL3 file with Python's standard library."""
import os
import pathlib
import ssl
import tempfile
import sys
import urllib.error
import urllib.request

base = os.environ.get("IOSETU_URL", "http://localhost:8080").rstrip("/")
source = pathlib.Path(os.environ.get("AL3_FILE", "policy.AL3"))
if not source.is_file():
    sys.exit(f"AL3_FILE does not exist: {source}")
request = urllib.request.Request(
    f"{base}/v1/parse",
    data=source.read_bytes(),
    headers={"Content-Type": "application/octet-stream", "Accept": "application/json"},
    method="POST",
)
try:
    ca_bundle = os.environ.get("IOSETU_CA_BUNDLE")
    tls_context = None
    if ca_bundle:
        tls_context = ssl.create_default_context()
        tls_context.load_verify_locations(cafile=ca_bundle)
    with urllib.request.urlopen(request, timeout=60, context=tls_context) as response:
        status = response.status
        body = response.read()
        headers = response.headers
except urllib.error.HTTPError as error:
    sys.exit(f"IOSetu returned HTTP {error.code}; response body omitted to avoid logging sensitive details")
except (urllib.error.URLError, TimeoutError) as error:
    sys.exit(f"Could not reach IOSetu: {error}")
validation = headers.get("X-IOSetu-Validation-Status")
errors = headers.get("X-IOSetu-Error-Count")
warnings = headers.get("X-IOSetu-Warning-Count")
if status != 200 or validation is None or errors is None or warnings is None:
    sys.exit(f"Unexpected response: HTTP {status}; validation headers missing or incomplete")
if validation.lower() != "true":
    sys.exit(f"Input failed validation: errors={errors}; warnings={warnings}; use /v1/validate for details")
out = pathlib.Path(f"{source.stem}.json")
fd, temporary_name = tempfile.mkstemp(prefix=f".{out.name}.", suffix=".tmp", dir=out.parent)
tmp = pathlib.Path(temporary_name)
try:
    with os.fdopen(fd, "wb") as temporary:
        temporary.write(body)
    tmp.replace(out)
except Exception:
    tmp.unlink(missing_ok=True)
    raise
print(f"HTTP {status}; validation={validation.lower()}; errors={errors}; warnings={warnings}; wrote {out}")
