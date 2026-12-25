#!/usr/bin/env bash
# Run a command against a disposable Bazarr container.
#
# Starts the image pinned in versions.env (by digest), bound to 127.0.0.1 on a
# random port, with a random API key and no volumes. Once the API answers, runs
# the given command with these variables exported:
#
#   BAZARR_URL      base URL without the /api prefix, e.g. http://127.0.0.1:49153
#   BAZARR_API_KEY  the container's API key
#   BAZARR_VERSION  the Bazarr version from versions.env
#
# The container is removed when the command exits, whatever its status.
# Uses $CONTAINER_ENGINE if set, else docker, else podman.
#
# Usage: with-bazarr.sh <command> [args...]
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"

# shellcheck source=versions.env
source "$here/versions.env"

if [ "$#" -eq 0 ]; then
  echo "usage: $0 <command> [args...]" >&2
  exit 2
fi

engine="${CONTAINER_ENGINE:-}"
if [ -z "$engine" ]; then
  if command -v docker >/dev/null; then
    engine=docker
  elif command -v podman >/dev/null; then
    engine=podman
  else
    echo "with-bazarr: neither docker nor podman is available" >&2
    exit 1
  fi
fi

image="lscr.io/linuxserver/bazarr:${BAZARR_VERSION}@${BAZARR_DIGEST}"
name="bazarr-py-$$"
api_key="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"

cleanup() {
  "$engine" rm -f "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Bazarr reads DYNACONF_<SECTION>__<KEY> over its config file. "@json" keeps an
# all-digit key a string.
"$engine" pull -q "$image" >/dev/null
"$engine" run -d --rm --name "$name" \
  -p 127.0.0.1::6767 \
  -e "DYNACONF_AUTH__APIKEY=@json \"${api_key}\"" \
  "$image" >/dev/null

address="$("$engine" port "$name" 6767/tcp | head -n1)"
url="http://${address}"

ready=false
for _ in $(seq 1 90); do
  if curl -sf -o /dev/null -H "X-API-KEY: ${api_key}" "${url}/api/system/status"; then
    ready=true
    break
  fi
  sleep 2
done

if [ "$ready" != true ]; then
  echo "with-bazarr: Bazarr did not become ready at ${url}" >&2
  "$engine" logs "$name" >&2 || true
  exit 1
fi

export BAZARR_URL="$url" BAZARR_API_KEY="$api_key" BAZARR_VERSION
"$@"
