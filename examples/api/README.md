# API parse examples

Prerequisites: IOSetu API is reachable, you have a permitted AL3 file, and the chosen deployment has the required license and output entitlement. Examples use JSON output by default.

```sh
export IOSETU_URL=https://iosetu-api.example.com
export AL3_FILE=/path/to/policy.AL3
python3 parse.py
```

HTTPS clients verify the server certificate and hostname using system trust by default. For an organization/private CA, set `IOSETU_CA_BUNDLE=/secure/path/company-ca.pem` to add a PEM CA bundle while retaining system roots. Do not disable verification. `http://localhost:8080` is suitable only for local loopback development; use an HTTPS endpoint for deployed environments.

Expected: `policy.AL3.json` next to the current directory and a summary like `HTTP 200; validation=true; errors=0; warnings=0`. Counts may differ for your file. Invalid validation, missing headers, or a non-200 status exits nonzero and does not publish the output file.

The Python and Go examples create output files with owner-only permissions on POSIX systems. Java requests owner-read/write permissions for its temporary output; on a filesystem that does not support POSIX attributes (such as Windows), it uses the filesystem provider's temporary-file ACL/default permissions. On non-POSIX systems, run in a private user directory and confirm your platform's temp-file permissions meet your handling requirements.

Go:

```sh
go run parse.go
```

Java:

```sh
javac Parse.java && java Parse
```

Set the same `IOSETU_URL` and `AL3_FILE` variables before running. Outputs use the filename stem plus `.json`. No credentials or license key are included in these examples.
