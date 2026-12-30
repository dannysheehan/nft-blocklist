#!/usr/bin/env bash
# Cross-build once in an isolated native Debian machine, even on a Mac without Go.
set -euo pipefail
cd /repo
export DEBIAN_FRONTEND=noninteractive GOTOOLCHAIN=auto CGO_ENABLED=0
apt-get -qq update
apt-get install -y --no-install-recommends ca-certificates golang-go make >/dev/null
GOBIN=/usr/local/bin go install github.com/goreleaser/nfpm/v2/cmd/nfpm@v2.47.0
export GOOS=linux GOARCH=amd64
make package VERSION=0.0.0.orbstack
go build -o bin/feedserver-linux ./test/e2e/feedserver
