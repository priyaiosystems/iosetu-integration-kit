#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")"
python3 -c 'import ast, pathlib; ast.parse(pathlib.Path("examples/api/parse.py").read_text())'
if command -v go >/dev/null 2>&1; then (cd examples/api && GO111MODULE=off go test ./...); else echo 'SKIP Go: go not installed'; fi
if command -v javac >/dev/null 2>&1; then (cd examples/api && javac Parse.java && rm -f Parse.class); else echo 'SKIP Java: javac not installed'; fi
if command -v docker >/dev/null 2>&1; then IOSETU_IMAGE=example.invalid/iosetu:1.1.0 IOSETU_LICENSE_PATH=/tmp/iosetu-license-check IOSETU_CONTAINER_UID=65532 IOSETU_CONTAINER_GID=65532 docker compose -f examples/batch/compose.yaml config --quiet; else echo 'SKIP Compose: docker not installed'; fi
if command -v cfn-lint >/dev/null 2>&1; then cfn-lint deploy/aws/ecs-task-definition.yaml deploy/aws/listener/https-listener.yaml; else echo 'SKIP CloudFormation: cfn-lint not installed'; fi
if command -v terraform >/dev/null 2>&1; then
  terraform -chdir=deploy/aws fmt -check
  terraform -chdir=deploy/aws/listener fmt -check
  terraform_tmp=$(mktemp -d "${TMPDIR:-/tmp}/iosetu-terraform-check.XXXXXX")
  listener_tmp=""
  cleanup() {
    [ -z "$terraform_tmp" ] || rm -rf "$terraform_tmp"
    [ -z "$listener_tmp" ] || rm -rf "$listener_tmp"
  }
  trap cleanup EXIT HUP INT TERM
  cp deploy/aws/*.tf "$terraform_tmp/"
  terraform -chdir="$terraform_tmp" init -backend=false
  terraform -chdir="$terraform_tmp" validate
  listener_tmp=$(mktemp -d "${TMPDIR:-/tmp}/iosetu-listener-check.XXXXXX")
  cp deploy/aws/listener/*.tf "$listener_tmp/"
  terraform -chdir="$listener_tmp" init -backend=false
  terraform -chdir="$listener_tmp" validate
  cleanup
  trap - EXIT HUP INT TERM
else
  echo 'SKIP Terraform: terraform not installed'
fi
