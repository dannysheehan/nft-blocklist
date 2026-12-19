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
TARGET=${1:-all}
if [[ -z ${VAGRANT_DEFAULT_PROVIDER:-} ]]; then
  if [[ $(uname -s) == Linux ]] && ! command -v VBoxManage >/dev/null; then
    export VAGRANT_DEFAULT_PROVIDER=libvirt
  else
    export VAGRANT_DEFAULT_PROVIDER=virtualbox
  fi
fi
# These are selectable suites. Scheduling is left to the caller.
weekly=(ubuntu2404 debian13 rocky9 fedora45)
release=(ubuntu2204 ubuntu2404 ubuntu2604 debian12 debian13 rocky9 rocky10
         alma8 alma9 alma10 al2023 fedora44 fedora45)
monthly=(leap156)
case "$VAGRANT_DEFAULT_PROVIDER" in
  libvirt)
    weekly+=(leap161)
    release+=(leap161)
    monthly+=(debian14)
    ;;
  virtualbox) ;;
  *) echo "Use libvirt or virtualbox" >&2; exit 1 ;;
esac
all=("${release[@]}" "${monthly[@]}")
case "$TARGET" in
  all) BOXES=("${all[@]}") ;;
  weekly) BOXES=("${weekly[@]}") ;;
  release) BOXES=("${release[@]}") ;;
  monthly) BOXES=("${monthly[@]}") ;;
  *)
    if [[ ! $TARGET =~ ^[a-z0-9]+$ || " ${all[*]} " != *" $TARGET "* ]]; then
      echo "Choose all, weekly, release, monthly or one of: ${all[*]}" >&2
      exit 1
    fi
    BOXES=("$TARGET")
    ;;
esac

if "$list_only"; then
  printf '%s\n' "${BOXES[@]}"
  exit 0
fi

# Send only the packages, fixtures and test scripts. Minimal cloud guests
# may lack rsync or even a configured package repository on first boot.
payload=$(mktemp)
trap 'rm -f "$payload"' EXIT
(
  cd "$REPO"
  CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o bin/feedserver-linux ./test/e2e/feedserver
  tar -cf "$payload" bin/feedserver-linux test/fixtures/feeds test/e2e/{vm-test,provision}.sh \
    dist/nft-blocklist_*.deb dist/nft-blocklist-*.rpm
)

overall=0
for box in "${BOXES[@]}"; do
  echo "=== $box ==================================================="
  if [[ $box == debian14 ]]; then
    # libvirt can take ownership of the CD file. Keep its directory under
    # our ownership so cleanup works even on a sticky /tmp filesystem.
    seed_dir=$(mktemp -d)
    chmod 711 "$seed_dir"
    export FORKY_SEED="$seed_dir/seed.iso"
    bash prepare-forky.sh
  fi
  if vagrant up "$box" &&
     vagrant upload "$payload" /tmp/nft-blocklist.tar "$box" &&
     vagrant ssh "$box" -c "sudo mkdir -p /repo && sudo tar -xf /tmp/nft-blocklist.tar -C /repo && sudo bash /repo/test/e2e/provision.sh $box && sudo bash /repo/test/e2e/vm-test.sh phase1" &&
     vagrant reload "$box" &&
     vagrant ssh "$box" -c "sudo bash /repo/test/e2e/vm-test.sh phase2"; then
    echo "=== $box PASSED"
  else
    echo "=== $box FAILED"
    overall=1
  fi
  if [[ ${KEEP:-0} != 1 ]]; then
    vagrant destroy -f "$box"
    if [[ $box == debian14 ]]; then
      rm -f "$FORKY_SEED"
      rmdir "$seed_dir"
    fi
  fi
done
exit "$overall"
