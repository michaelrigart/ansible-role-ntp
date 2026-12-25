#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [ $# -ne 1 ]; then
  echo 'usage: tests/run.sh <image>' >&2
  exit 1
fi

name="ntp-test-${1//:/-}"

docker build -t "$name" --build-arg "IMAGE=$1" tests
trap 'docker rm -f "$name"' EXIT
docker run -d --name "$name" --privileged --tmpfs /run --tmpfs /run/lock -v "$PWD:/role:ro" "$name"
docker exec -e GITHUB_ACTIONS "$name" /role/tests/cases.sh
