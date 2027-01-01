#!/usr/bin/env bash
# Exercise host gates and guest ownership without starting OrbStack in CI.
set -euo pipefail
cd "$(dirname "$0")/.."
unset PROVIDER VAGRANT_DEFAULT_PROVIDER ARCH BOX KEEP SYSTEM NFTBL_NETNS_MODE NFTBL_IN_NS
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH" LOG="$tmp/log" MOCK_BUILD="$tmp/build"
mkdir -p "$MOCK_BUILD"/{bin,dist,test}
cat > "$tmp/mock" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "${0##*/}:$1" in
  uname:-s) echo "${SYSTEM:-Darwin}" ;;
  uname:-m) echo "${CPU:-arm64}" ;;
  unshare:-r)
    if [[ $3 == true ]]; then
      if [[ -n ${PROBE_ERROR:-} ]]; then echo "$PROBE_ERROR" >&2; exit 1; fi
    else
      echo "unshare $*" >> "$LOG"
      exit "${SUITE_RC:-0}"
    fi ;;
  sudo:*) echo "sudo $*" >> "$LOG" ;;
  vagrant:--version) exit "${VAGRANT_RC:-0}" ;;
  vagrant:plugin) echo "${PLUGIN:-vagrant-orbstack (0.1.0)}" ;;
  vagrant:talos-plan|vagrant:halt|vagrant:up|vagrant:upload|vagrant:ssh|vagrant:reload|vagrant:destroy)
    echo "$VAGRANT_DEFAULT_PROVIDER $1" >> "$LOG"
    if [[ $VAGRANT_DEFAULT_PROVIDER == talos ]]; then
      [[ $VAGRANT_DOTFILE_PATH == "$PWD/.vagrant/talos-e2e-$TALOS_TEST_ID" ]]
      state=$VAGRANT_DOTFILE_PATH/machines/$TALOS_TEST_BOX/talos
      case $1 in
        talos-plan) [[ $2 == "$TALOS_TEST_BOX" ]]; exit "${PLAN_RC:-0}" ;;
        up) mkdir -p "$state"; echo owned > "$state/id" ;;
        reload) touch "$state/reloaded" ;;
        ssh)
          case $4 in
            hostname) echo "nft-e2e-$TALOS_TEST_ID" ;;
            *"cloud-init status --format json"*)
              name=nft-e2e-$TALOS_TEST_ID
              printf '{"status":"done","errors":[],"recoverable_errors":{"WARNING":["Failed to set the hostname to %s (%s)%s"]}}\n' \
                "$name" "$name" "${OTHER_WARNING:-}" ;;
            *cloud-init*) exit "${CLOUD_RC:-0}" ;;
            *boot_id*)
              if [[ -f $state/reloaded && -z ${SAME_BOOT:-} ]]; then
                echo 11111111-2222-3333-4444-555555555555
              else
                echo 00000000-1111-2222-3333-444444444444
              fi ;;
            *phase2*) echo "talos restore" >> "$LOG" ;;
          esac ;;
        halt) [[ -s $state/id ]]; exit "${HALT_RC:-0}" ;;
        destroy) [[ $3 == "$TALOS_TEST_BOX" ]]; rm "$state/id" ;;
      esac
    fi ;;
  go:test) [[ $2 == ./... ]]; exit "${GO_RC:-0}" ;;
  go:build)
    [[ $GOOS == linux && $GOARCH == amd64 ]]
    while [[ $1 != -o ]]; do shift; done
    mkdir -p bin
    touch "$2" ;;
  nfpm:package)
    [[ -f bin/nft-blocklist ]]
    case $5 in
      deb) touch dist/nft-blocklist_mock.deb ;;
      rpm) touch dist/nft-blocklist-mock.rpm ;;
      *) exit 2 ;;
    esac ;;
  orbctl:status) exit "${ORB_RC:-0}" ;;
  orbctl:create)
    if [[ $2 == --help ]]; then
      printf '  debian: bookworm/12, trixie/13 (default)\n  rocky: 9, 10 (default)\n  alma: 10 (default)\n'
      exit 0
    fi
    echo "$*" >> "$LOG"; exit "${CREATE_RC:-0}" ;;
  orbctl:run)
    [[ $2 == -m && $3 == nftbl-* ]]
    if [[ $8 == tar ]]; then
      if [[ $9 == -C ]]; then
        tar -cf - -C "$MOCK_BUILD" bin dist test
      else
        tar -tf - | grep -x Makefile
      fi
    fi
    if [[ $8 == bash ]]; then
      if [[ $9 == -s ]]; then cat >/dev/null; fi
      if [[ $9 == /repo/* ]]; then echo "$3 $9 ${10}" >> "$LOG"; fi
      exit "${GUEST_RC:-0}"
    fi ;;
  orbctl:push)
    [[ $2 == -m && $3 == nftbl-* && -d $4 && -d $5 && -d $6 && $7 == /repo/ ]]
    echo "$3 push" >> "$LOG" ;;
  orbctl:delete)
    echo "$*" >> "$LOG"
    if [[ $3 == "${FAIL_DELETE:-}" ]]; then exit 1; fi ;;
  orbctl:restart)
    echo "$*" >> "$LOG"
    if [[ $2 == "${FAIL_RESTART:-}" ]]; then exit 7; fi ;;
  *) exit 2 ;;
esac
MOCK
chmod +x "$tmp/mock"
for tool in uname vagrant orbctl unshare sudo; do ln -s mock "$tmp/$tool"; done
printf '#!/bin/sh\necho abcdef123456\n' > "$tmp/uuidgen"
chmod +x "$tmp/uuidgen"
runner=(bash test/orbstack/run.sh arm64)
reject() {
  if "$@" > /dev/null 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi
}
reject env SYSTEM=Linux "${runner[@]}"
reject env CPU=x86_64 "${runner[@]}"
reject env VAGRANT_RC=1 "${runner[@]}"
reject env PLUGIN=unrelated "${runner[@]}"
reject env ORB_RC=1 "${runner[@]}"
reject "${runner[@]}" unknown
reject "${runner[@]}" all --typo
"${runner[@]}" all --plan >/dev/null
[[ ! -e $LOG ]]
reject env CREATE_RC=1 "${runner[@]}" ubuntu2604
[[ $(wc -l < "$LOG") -eq 1 ]]
: > "$LOG"
reject env GUEST_RC=1 "${runner[@]}" debian13
grep -qx 'delete -f nftbl-debian13-abcdef123456' "$LOG"
: > "$LOG"
make integration BOX=all >/dev/null
for target in ubuntu2604 debian13 raspios13; do
  image=debian:13
  if [[ $target == ubuntu2604 ]]; then image=ubuntu:26.04; fi
  echo "create --isolated --isolate-network --arch arm64 $image nftbl-$target-abcdef123456"
  echo "delete -f nftbl-$target-abcdef123456"
done | diff -u - "$LOG"
echo 'ARM64 runner checks passed'

rm "$LOG"
runner=(bash test/orbstack/run.sh amd64)
reject "${runner[@]}" fedora45
reject "${runner[@]}" rocky10
reject "${runner[@]}" alma10
"${runner[@]}" weekly --plan >"$tmp/plan" 2>&1
grep -qx 'UNAVAILABLE: fedora45 (fedora:45)' "$tmp/plan"
grep -qx 'rocky9: rocky:9 (amd64)' "$tmp/plan"
[[ ! -e $LOG ]]
make e2e BOX=debian13 >/dev/null
diff -u - "$LOG" <<'EXPECTED'
create --isolated --isolate-network --arch arm64 debian:13 nftbl-builder-abcdef123456
delete -f nftbl-builder-abcdef123456
create --isolated --isolate-network --arch amd64 debian:13 nftbl-debian13-abcdef123456
nftbl-debian13-abcdef123456 push
nftbl-debian13-abcdef123456 /repo/test/e2e/provision.sh debian13
nftbl-debian13-abcdef123456 /repo/test/e2e/vm-test.sh phase1
restart nftbl-debian13-abcdef123456
nftbl-debian13-abcdef123456 /repo/test/e2e/vm-test.sh phase2
delete -f nftbl-debian13-abcdef123456
EXPECTED
# An earlier failure must be visible even after the last guest passes.
if FAIL_RESTART=nftbl-debian12-abcdef123456 "${runner[@]}" all > "$tmp/report" 2>&1; then exit 1; fi
grep -qx 'PASSED: rocky9' "$tmp/report"
grep -q 'UNAVAILABLE: rocky10 .*x86-64-v3' "$tmp/report"
grep -q 'UNAVAILABLE: alma10 .*x86-64-v3' "$tmp/report"
grep -qx 'OrbStack amd64: 2 passed, 1 failed, 13 unavailable' "$tmp/report"
tail -1 "$tmp/report" | grep -x 'FAILED: debian12 (restart, exit 7)' >/dev/null
if FAIL_DELETE=nftbl-debian13-abcdef123456 "${runner[@]}" debian13 > "$tmp/report" 2>&1; then exit 1; fi
grep -q 'FAILED: debian13 (cleanup' "$tmp/report"
if grep -qx 'PASSED: debian13' "$tmp/report"; then exit 1; fi
echo 'AMD64 runner checks passed'

# Exercise the public Make commands with simulated host facts and no VMs.
rm "$LOG"
# Hide any Go installation on the CI host when exercising the Mac fallback.
for tool in bash dirname grep sed; do ln -s "$(command -v "$tool")" "$tmp/$tool"; done
make_bin=$(command -v make)
PATH="$tmp" "$make_bin" test-plan GO=go | grep -x 'unit: ubuntu:26.04 (arm64)'
reject env PATH="$tmp" "$make_bin" test-plan GO=go PROVIDER=local
reject env PATH="$tmp" SYSTEM=Linux "$make_bin" test-plan GO=go
reject make test GO="$tmp/missing-go"
reject make integration BOX=unit
ln -s mock "$tmp/go"
make test GO=go | grep -x 'test: local Darwin/arm64'
reject env GO_RC=1 make test GO=go
make test-plan PROVIDER=orbstack | grep -x 'unit: ubuntu:26.04 (arm64)'
make integration-plan | grep -x 'ubuntu2604: ubuntu:26.04 (arm64)'
make e2e-plan BOX=debian13 | grep -x 'debian13: debian:13 (amd64)'
make arm64-plan | grep 'raspios13:'
make amd64-plan BOX=rocky9 | grep -x 'rocky9: rocky:9 (amd64)'
reject make e2e ARCH=arm64
reject make e2e-destroy PROVIDER=orbstack
reject make e2e BOX=unknown
export SYSTEM=Linux CPU=x86_64
make test GO=go | grep -x 'test: local Linux/amd64'
make integration-plan | grep 'local Linux/amd64'
denied='unshare: write failed /proc/self/uid_map: Operation not permitted'
make integration-plan | grep -x 'Network namespace: user (requested: auto)'
PROBE_ERROR="$denied" make integration-plan 2>"$tmp/error" | grep -x 'Network namespace: sudo (requested: auto)'
grep -q 'uid_map' "$tmp/error"
reject env PROBE_ERROR="$denied" NFTBL_NETNS_MODE=user make integration-plan
reject env PROBE_ERROR='unshare: invalid option' make integration-plan
reject env NFTBL_NETNS_MODE=invalid make integration-plan
NFTBL_NETNS_MODE=sudo make integration-plan | grep -x 'Network namespace: sudo (requested: sudo)'
make e2e-plan PROVIDER=libvirt BOX=rocky10 | grep -x rocky10
make e2e-plan PROVIDER=libvirt BOX=alma10 | grep -x alma10
make e2e-plan PROVIDER=libvirt BOX=weekly > "$tmp/plan"
grep -qx 'leap161' "$tmp/plan"
make e2e-plan VAGRANT_DEFAULT_PROVIDER=virtualbox BOX=weekly > "$tmp/plan"
grep -qx 'fedora45' "$tmp/plan"
if grep -qx leap161 "$tmp/plan"; then exit 1; fi
make e2e-plan PROVIDER=libvirt VAGRANT_DEFAULT_PROVIDER=virtualbox BOX=debian14 | grep -x debian14
reject make e2e-plan PROVIDER=virtualbox BOX=debian14
reject make e2e PROVIDER=invalid
reject make integration BOX=debian13
[[ ! -e $LOG ]]
# Run the real Vagrant workflow in a scratch checkout. The package target
# clears dist, so never point these stand-ins at the developer's artifacts.
ln -s mock "$tmp/nfpm"
mkdir -p "$tmp/project/test/fixtures/feeds" "$tmp/project/test/e2e"
cp Makefile "$tmp/project/"
cp test/run.sh "$tmp/project/test/"
cp test/e2e/{matrix,run,provision,vm-test}.sh "$tmp/project/test/e2e/"
make -C "$tmp/project" e2e VERSION=0.0.0.test PROVIDER=libvirt BOX=debian13 GO=go >/dev/null
diff -u - "$LOG" <<'EXPECTED'
libvirt up
libvirt upload
libvirt ssh
libvirt reload
libvirt ssh
libvirt destroy
EXPECTED
# Talos uses a separate state directory per disposable guest. No real VM calls.
talos=(make -C "$tmp/project" PROVIDER=talos GO=go VERSION=0.0.0.test)
bash test/e2e/matrix.sh talos all > "$tmp/targets"
diff -u <(bash test/e2e/matrix.sh libvirt all) "$tmp/targets"
[[ $(wc -l < "$tmp/targets") == 16 ]]
while read -r target; do
  "${talos[@]}" e2e-plan BOX="$target" > "$tmp/plan"
  grep -qx "$target" "$tmp/plan"
done < "$tmp/targets"
: > "$LOG"
reject "${talos[@]}" e2e BOX=weekly
reject "${talos[@]}" e2e-destroy BOX=all
reject "${talos[@]}" e2e BOX=ubuntu2404 TALOS_TEST_ID=../bad
reject "${talos[@]}" e2e-destroy BOX=ubuntu2404 TALOS_TEST_ID=missing
[[ ! -s $LOG ]]
"${talos[@]}" e2e BOX=debian14 TALOS_TEST_ID=first >/dev/null
diff -u - "$LOG" <<'EXPECTED'
talos talos-plan
talos up
talos ssh
talos ssh
talos ssh
talos upload
talos ssh
talos reload
talos ssh
talos ssh
talos ssh
talos ssh
talos restore
talos halt
talos destroy
EXPECTED
: > "$LOG"
reject "${talos[@]}" e2e BOX=debian14 TALOS_TEST_ID=first
[[ ! -s $LOG ]]
reject env PLAN_RC=1 "${talos[@]}" e2e BOX=ubuntu2404 TALOS_TEST_ID=failed
[[ $(cat "$LOG") == "talos talos-plan" ]]
: > "$LOG"
reject env SAME_BOOT=1 "${talos[@]}" e2e BOX=ubuntu2404 TALOS_TEST_ID=second KEEP=1
if grep -Eq 'restore|destroy|halt' "$LOG"; then exit 1; fi
: > "$LOG"
reject env HALT_RC=1 "${talos[@]}" e2e-destroy BOX=ubuntu2404 TALOS_TEST_ID=second
[[ $(cat "$LOG") == "talos halt" ]]
"${talos[@]}" e2e-destroy BOX=ubuntu2404 TALOS_TEST_ID=second >/dev/null
tail -1 "$LOG" | grep -qx 'talos destroy'
: > "$LOG"
reject env CLOUD_RC=2 "${talos[@]}" e2e BOX=ubuntu2404 TALOS_TEST_ID=cloud
if grep -q upload "$LOG"; then exit 1; fi
if command -v ruby >/dev/null; then
  CLOUD_RC=2 "${talos[@]}" e2e BOX=fedora44 TALOS_TEST_ID=fedora >/dev/null
  grep -qx 'talos restore' "$LOG"
  : > "$LOG"
  reject env CLOUD_RC=2 OTHER_WARNING=unexpected "${talos[@]}" e2e BOX=fedora44 TALOS_TEST_ID=warning
  if grep -q upload "$LOG"; then exit 1; fi
fi
echo 'Talos runner checks passed'

# No sudo on probe success or after a test failure. Only explicit sudo mode
# may invoke sudo without a terminal, using the existing CI contract.
mkdir -p "$tmp/project/test/integration"
cp test/integration/run.sh "$tmp/project/test/integration/"
touch "$tmp/project/bin/feedserver"
chmod +x "$tmp/project/bin/"*
suite="$tmp/project/test/integration/run.sh"
: > "$LOG"
reject env PROBE_ERROR="$denied" "$suite" </dev/null
[[ ! -s $LOG ]]
reject env SUITE_RC=1 "$suite"
grep -q '^unshare -r -n env NFTBL_IN_NS=1 ' "$LOG"
if grep -q sudo "$LOG"; then exit 1; fi
NFTBL_NETNS_MODE=sudo "$suite" >/dev/null
grep -q '^sudo -n unshare -n env NFTBL_IN_NS=1 ' "$LOG"
echo 'Cross-platform Make checks passed'
