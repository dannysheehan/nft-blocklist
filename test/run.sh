#!/usr/bin/env bash
# Choose the test backend before doing any host-specific build or VM work.
set -euo pipefail
cd "$(dirname "$0")/.."
host=$(uname -s)
cpu=$(uname -m)
case $cpu in
  x86_64) native=amd64 ;;
  arm64|aarch64) native=arm64 ;;
  *) native=$cpu ;;
esac
action=${1:?expected test, integration or e2e}
case $action in
  test|test-plan)
    provider=${PROVIDER:-local}
    if [[ -z ${PROVIDER:-} && $host:$native == Darwin:arm64 && ${GO:-go} == go ]] && ! command -v go >/dev/null; then
      echo "Go is missing on this Mac. Using an isolated Ubuntu guest for unit tests."
      provider=orbstack
    fi
    if [[ $provider == local ]]; then
      command -v "${GO:-go}" >/dev/null || { echo "Missing Go toolchain: ${GO:-go}" >&2; exit 1; }
      echo "test: local $host/$native"
      [[ $action == test-plan ]] && exit 0
      exec "${GO:-go}" test ./...
    fi
    [[ $provider == orbstack ]] || { echo "Unit tests require local Go or OrbStack" >&2; exit 2; }
    arch=arm64
    box=unit ;;
  integration|integration-plan)
    provider=${PROVIDER:-local}
    if [[ $host == Darwin ]]; then provider=${PROVIDER:-orbstack}; fi
    arch=${ARCH:-$native}
    box=${BOX:-ubuntu2604}
    [[ $box != unit ]] || { echo "Use make test for unit tests" >&2; exit 2; }
    if [[ $provider == local ]]; then
      [[ $host == Linux && $arch == "$native" && -z ${BOX:-} ]] || {
        echo "Local integration uses the native Linux host without BOX" >&2; exit 2
      }
      echo "integration: local Linux/$arch, private network namespace"
      if [[ $action == integration-plan ]]; then exec test/integration/run.sh --plan; fi
      exec make integration-local
    fi
    [[ $provider == orbstack && $arch == arm64 ]] || {
      echo "Integration requires local Linux or OrbStack arm64" >&2; exit 2
    } ;;
  e2e|e2e-plan|e2e-destroy)
    provider=${PROVIDER:-${VAGRANT_DEFAULT_PROVIDER:-}}
    if [[ -z $provider ]]; then
      case "$host:$native" in
        Darwin:arm64) provider=orbstack ;;
        Linux:*) provider=libvirt
          if command -v VBoxManage >/dev/null; then provider=virtualbox; fi ;;
        Darwin:amd64) provider=virtualbox ;;
        *) echo "Unsupported host: $host/$native" >&2; exit 2 ;;
      esac
    fi
    arch=${ARCH:-amd64}
    box=${BOX:-all}
    [[ $arch == amd64 ]] || { echo "E2E packages require ARCH=amd64. Use make integration for ARM64." >&2; exit 2; }
    if [[ $provider != orbstack ]]; then
      boxes=$(bash test/e2e/matrix.sh "$provider" "$box")
      echo "e2e: $provider Linux/$arch"
      printf '%s\n' "$boxes"
      [[ $action == e2e-plan ]] && exit 0
      export VAGRANT_DEFAULT_PROVIDER=$provider
      command -v vagrant >/dev/null || { echo 'Missing vagrant' >&2; exit 1; }
      if [[ $provider == talos ]]; then
        [[ $boxes == "$box" ]] || { echo "Select one explicit Talos BOX per run" >&2; exit 2; }
        if [[ $action == e2e-destroy ]]; then
          exec bash test/e2e/run.sh --destroy "$box"
        fi
      fi
      if [[ $action == e2e-destroy ]]; then
        cd test/e2e
        for name in $boxes; do vagrant destroy -f "$name"; done
        exit 0
      fi
      make package GOOS=linux GOARCH=amd64
      exec bash test/e2e/run.sh "$box"
    fi ;;
  *) echo "Unknown test action: $action" >&2; exit 2 ;;
esac

if [[ $action == e2e-destroy || ${KEEP:-0} == 1 ]]; then
  echo "OrbStack manages its own temporary guests. KEEP and e2e-destroy are Vagrant-only." >&2
  exit 2
fi
echo "${action%-plan}: orbstack Linux/$arch"
set -- "$arch" "$box"
if [[ $action == *-plan ]]; then set -- "$@" --plan; fi
exec bash test/orbstack/run.sh "$@"
