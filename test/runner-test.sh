#!/usr/bin/env bash
# Exercise host gates and guest ownership without starting OrbStack in CI.
set -euo pipefail
cd "$(dirname "$0")/.."
unset PROVIDER VAGRANT_DEFAULT_PROVIDER ARCH BOX KEEP SYSTEM
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH" LOG="$tmp/log"
cat > "$tmp/mock" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "${0##*/}:$1" in
  uname:-s) echo "${SYSTEM:-Darwin}" ;;
  uname:-m) echo "${CPU:-arm64}" ;;
  vagrant:--version) exit "${VAGRANT_RC:-0}" ;;
  vagrant:plugin) echo "${PLUGIN:-vagrant-orbstack (0.1.0)}" ;;
  vagrant:up|vagrant:upload|vagrant:ssh|vagrant:reload|vagrant:destroy)
    echo "$VAGRANT_DEFAULT_PROVIDER $1" >> "$LOG" ;;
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
      printf '  debian: bookworm/12, trixie/13 (default)\n  rocky: 9, 10 (default)\n'
      exit 0
    fi
    echo "$*" >> "$LOG"; exit "${CREATE_RC:-0}" ;;
  orbctl:run)
    [[ $2 == -m && $3 == nftbl-* ]]
    if [[ $8 == tar ]]; then
      if [[ $9 == -C ]]; then tar -cf - Makefile; else tar -tf - | grep -x Makefile; fi
    fi
    if [[ $8 == bash ]]; then
      if [[ $9 == -s ]]; then cat >/dev/null; fi
      if [[ $9 == /repo/* ]]; then echo "$3 $9 ${10}" >> "$LOG"; fi
      exit "${GUEST_RC:-0}"
    fi ;;
  orbctl:delete|orbctl:restart) echo "$*" >> "$LOG" ;;
  *) exit 2 ;;
esac
MOCK
chmod +x "$tmp/mock"
for tool in uname vagrant orbctl; do ln -s mock "$tmp/$tool"; done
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
"${runner[@]}" weekly --plan >"$tmp/plan" 2>&1
grep -qx 'UNAVAILABLE: fedora45 (fedora:45)' "$tmp/plan"
grep -qx 'rocky9: rocky:9 (amd64)' "$tmp/plan"
[[ ! -e $LOG ]]
make e2e BOX=debian13 >/dev/null
diff -u - "$LOG" <<'EXPECTED'
create --isolated --isolate-network --arch arm64 debian:13 nftbl-builder-abcdef123456
delete -f nftbl-builder-abcdef123456
create --isolated --isolate-network --arch amd64 debian:13 nftbl-debian13-abcdef123456
nftbl-debian13-abcdef123456 /repo/test/e2e/provision.sh debian13
nftbl-debian13-abcdef123456 /repo/test/e2e/vm-test.sh phase1
restart nftbl-debian13-abcdef123456
nftbl-debian13-abcdef123456 /repo/test/e2e/vm-test.sh phase2
delete -f nftbl-debian13-abcdef123456
EXPECTED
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
echo 'Cross-platform Make checks passed'
