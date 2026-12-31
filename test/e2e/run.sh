#!/usr/bin/env bash
# Usage: make e2e [BOX=debian13]. KEEP=1 leaves test guests for inspection.
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
list_only=false
if [[ ${1:-} == --list ]]; then
  list_only=true
  shift
fi
destroy_only=false
if [[ ${1:-} == --destroy ]]; then
  destroy_only=true
  shift
fi
TARGET=${1:-all}
if [[ -z ${VAGRANT_DEFAULT_PROVIDER:-} ]]; then
  if [[ $(uname -s) == Linux ]] && ! command -v VBoxManage >/dev/null; then
    export VAGRANT_DEFAULT_PROVIDER=libvirt
  else
    export VAGRANT_DEFAULT_PROVIDER=virtualbox
  fi
fi
if [[ $VAGRANT_DEFAULT_PROVIDER == orbstack ]]; then
  echo "Use make e2e or make e2e-plan for OrbStack." >&2
  exit 2
fi
boxes=$(bash matrix.sh "$VAGRANT_DEFAULT_PROVIDER" "$TARGET")
if "$list_only"; then
  printf '%s\n' "$boxes"
  exit 0
fi

if [[ $VAGRANT_DEFAULT_PROVIDER == talos ]]; then
  [[ $boxes == "$TARGET" ]] || { echo "Select one explicit Talos BOX per run" >&2; exit 2; }
  : "${TALOS_TEST_ID:?Set a unique disposable guest suffix}"
  [[ $TALOS_TEST_ID =~ ^[a-z0-9-]{1,32}$ ]] || { echo "Invalid TALOS_TEST_ID" >&2; exit 2; }
  export TALOS_TEST_BOX="$TARGET" VAGRANT_CWD="$PWD" VAGRANT_VAGRANTFILE=Vagrantfile
  export VAGRANT_DOTFILE_PATH="$PWD/.vagrant/talos-e2e-$TALOS_TEST_ID"
  talos_cleanup() {
    [[ -s $VAGRANT_DOTFILE_PATH/machines/$TARGET/talos/id ]] || {
      echo "No owned test guest for this BOX and TALOS_TEST_ID" >&2
      return 1
    }
    vagrant halt "$TARGET" && vagrant destroy -f "$TARGET"
  }
  if "$destroy_only"; then
    talos_cleanup
    exit 0
  fi
  # Claim the ID atomically before Vagrant can reuse an existing guest.
  mkdir -p .vagrant
  mkdir -m 700 "$VAGRANT_DOTFILE_PATH" || {
    echo "Use a fresh TALOS_TEST_ID for each run" >&2
    exit 1
  }
  vagrant talos-plan "$TARGET"
elif "$destroy_only"; then
  echo "Use make e2e-destroy for this provider" >&2
  exit 2
fi

# Talos reports running before the SSH identity and cloud-init are ready.
wait_for_guest() {
  [[ $VAGRANT_DEFAULT_PROVIDER == talos ]] || return 0
  local deadline=$((SECONDS + 180))
  until vagrant ssh "$1" -c 'true' </dev/null; do
    if (( SECONDS >= deadline )); then
      echo "Timed out waiting for verified guest SSH" >&2
      return 1
    fi
    sleep 4
  done
  local status=0
  vagrant ssh "$1" -c 'timeout 180 cloud-init status --wait' || status=$?
  if (( status != 0 )); then
    # Fedora may report an early hostname failure even after setting it.
    [[ $status == 2 && $1 == fedora* ]] || return 1
    local expected="nft-e2e-$TALOS_TEST_ID"
    [[ $(vagrant ssh "$1" -c hostname) == "$expected" ]] || return 1
    vagrant ssh "$1" -c 'cloud-init status --format json; test $? -eq 2' |
      ruby -rjson -e '
        data = JSON.parse(STDIN.read)
        warnings = data.fetch("recoverable_errors")
        name = ARGV.fetch(0)
        abort unless data["status"] == "done" && data["errors"] == []
        abort unless warnings.keys == ["WARNING"] &&
          warnings["WARNING"].uniq == ["Failed to set the hostname to #{name} (#{name})"]
      ' "$expected" || return 1
    echo "Verified hostname despite cloud-init hostname warning"
  fi
  local current_boot
  current_boot=$(vagrant ssh "$1" -c 'cat /proc/sys/kernel/random/boot_id') || return 1
  if [[ ! $current_boot =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ || $current_boot == "${first_boot:-}" ]]; then
    echo "Expected a distinct Linux boot ID" >&2
    return 1
  fi
  first_boot=$current_boot
}

# Send only the packages, fixtures and test scripts. Minimal cloud guests
# may lack rsync or even a configured package repository on first boot.
# Independent runners can target different guests concurrently. Never tar a
# shared executable that another Go build could replace during the read.
payload_dir=$(mktemp -d)
trap 'rm -rf "$payload_dir"' EXIT
payload="$payload_dir/guest.tar"
(
  cd "$REPO"
  mkdir "$payload_dir/bin"
  CGO_ENABLED=0 GOOS=linux GOARCH=amd64 "${GO:-go}" build -o "$payload_dir/bin/feedserver-linux" ./test/e2e/feedserver
  tar -cf "$payload" -C "$payload_dir" bin/feedserver-linux -C "$REPO" \
    test/fixtures/feeds test/e2e/{vm-test,provision}.sh \
    dist/nft-blocklist_*.deb dist/nft-blocklist-*.rpm
)

overall=0
for box in $boxes; do
  echo "=== $box ==================================================="
  if [[ $box == debian14 && $VAGRANT_DEFAULT_PROVIDER == libvirt ]]; then
    # libvirt can take ownership of the CD file. Keep its directory under
    # our ownership so cleanup works even on a sticky /tmp filesystem.
    seed_dir=$(mktemp -d)
    chmod 711 "$seed_dir"
    export FORKY_SEED="$seed_dir/seed.iso"
    bash prepare-forky.sh
  fi
  if vagrant up "$box" &&
     wait_for_guest "$box" &&
     vagrant upload "$payload" /tmp/nft-blocklist.tar "$box" &&
     vagrant ssh "$box" -c "sudo mkdir -p /repo && sudo tar -xf /tmp/nft-blocklist.tar -C /repo && sudo bash /repo/test/e2e/provision.sh $box && sudo bash /repo/test/e2e/vm-test.sh phase1" &&
     vagrant reload "$box" &&
     wait_for_guest "$box" &&
     vagrant ssh "$box" -c "sudo bash /repo/test/e2e/vm-test.sh phase2"; then
    echo "=== $box PASSED"
  else
    echo "=== $box FAILED"
    overall=1
  fi
  if [[ ${KEEP:-0} != 1 ]]; then
    if [[ $VAGRANT_DEFAULT_PROVIDER == talos ]]; then
      talos_cleanup
    else
      vagrant destroy -f "$box"
    fi
    if [[ $box == debian14 && $VAGRANT_DEFAULT_PROVIDER == libvirt ]]; then
      rm -f "$FORKY_SEED"
      rmdir "$seed_dir"
    fi
  fi
done
exit "$overall"
