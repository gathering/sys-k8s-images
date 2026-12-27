#!/bin/sh
# The tools run as the runner's user, and the runner itself still starts.
# Usage: test.sh <image>
set -eu

image=$1

docker run --rm -i "$image" bash -eu <<'SH'
fail() { echo "FAIL: $1" >&2; exit 1; }
check() { "$@" >/dev/null 2>&1 || fail "$*"; echo "ok: $*"; }

[ "$(id -un)" = runner ] || fail "the user is $(id -un), not runner"

check make --version
check gcc --version
check gh --version
check ssh -V
check pipx --version
check pip3 --version
check rsync --version
check shellcheck --version
check wget --version
check xz --version
check zip -v
check zstd --version
check /usr/local/bin/node --version
check npm --version
check npx --version
check go version
check yq --version
check docker --version
check docker buildx version
check docker compose version

check python3 -m venv /tmp/venv
check /tmp/venv/bin/pip --version
check sudo -n true

printf 'package main\nfunc main() { println("ok") }\n' > /tmp/main.go
check go run /tmp/main.go

# What ARC starts, and copies to the Docker sidecar.
[ -x /home/runner/run.sh ] || fail "no run.sh"
[ -d /home/runner/externals ] || fail "no externals"
check /home/runner/bin/Runner.Listener --version
SH
