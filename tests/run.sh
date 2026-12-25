#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [ $# -ne 1 ]; then
  echo 'usage: tests/run.sh <image>' >&2
  exit 1
fi

name="ntp-test-${1//:/-}"

docker build -t "$name" --build-arg "IMAGE=$1" tests
container=$(docker create --name "$name" --privileged --tmpfs /run --tmpfs /run/lock -v "$PWD:/role:ro" "$name")
trap 'docker rm -f "$container"' EXIT
docker start "$container"
docker exec -e GITHUB_ACTIONS "$container" /role/tests/cases.sh
