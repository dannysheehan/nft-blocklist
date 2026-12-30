#!/usr/bin/env bash
# Apple Silicon developer tests. Never use OrbStack's default machine.
set -euo pipefail
cd "$(dirname "$0")/../.."
if (( $# < 1 || $# > 3 )) || [[ $# == 3 && $3 != --plan ]]; then
  echo "Usage: run.sh arm64|amd64 [target] [--plan]" >&2
  exit 2
fi
arch=$1
selection=${2:-all}
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || {
  echo "Requires native arm64 macOS" >&2; exit 1
}
for tool in vagrant orbctl; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
vagrant --version
plugins=$(vagrant plugin list)
grep -E '^vagrant-orbstack ' <<< "$plugins" || {
  echo "Missing vagrant-orbstack plugin" >&2; exit 1
}
orbctl status || { echo "Start OrbStack first" >&2; exit 1; }

image_for() {
  case $1 in
    unit) echo ubuntu:26.04 ;;
    ubuntu*) echo "ubuntu:${1:6:2}.${1:8:2}" ;;
    raspios13|builder) echo debian:13 ;;
    leap*) echo "opensuse:${1:4:2}.${1:6:1}" ;;
    al2023) echo amazonlinux:2023 ;;
    *) echo "${1%%[0-9]*}:${1##*[!0-9]}" ;;
  esac
}

unavailable=0
case $arch in
  arm64)
    case $selection in
      all) targets=(ubuntu2604 debian13 raspios13) ;;
      unit|ubuntu2604|debian13|raspios13) targets=("$selection") ;;
      *) echo "Choose all, ubuntu2604, debian13 or raspios13" >&2; exit 2 ;;
    esac ;;
  amd64)
    # Reuse the full distro matrix. Never silently substitute a nearby release.
    boxes=$(bash test/e2e/matrix.sh orbstack "$selection")
    catalog=$(orbctl create --help)
    targets=()
    for target in $boxes; do
      image=$(image_for "$target")
      # The catalog covers multiple CPU architectures. OrbStack refuses
      # x86-64-v3 guest images under Apple Silicon emulation.
      if [[ $target == rocky10 || $target == alma10 ]]; then
        echo "UNAVAILABLE: $target ($image requires x86-64-v3 on amd64)" >&2
      elif grep -Eq "^[[:space:]]*${image%:*}:.*[ /,]${image#*:}([ ,]|$)" <<< "$catalog"; then
        targets+=("$target")
        continue
      else
        echo "UNAVAILABLE: $target ($image)" >&2
      fi
      unavailable=$((unavailable + 1))
    done
    (( ${#targets[@]} > 0 )) || exit 1 ;;
  *) echo "Choose arm64 or amd64" >&2; exit 2 ;;
esac
for target in "${targets[@]}"; do
  echo "$target: $(image_for "$target") ($arch)"
  if [[ $target == raspios13 ]]; then echo "  Raspberry Pi OS Lite 13 chroot (530 MB image)"; fi
done
if [[ $arch == amd64 ]]; then echo 'Build amd64 packages once on Debian 13 (arm64).'; fi
echo "Local OrbStack: create isolated guests, run tests, then delete each guest."
[[ ${3:-} != --plan ]] || exit 0

# Keep a short failure record across guest subshells. A later successful
# restart must not hide an earlier failure or a failed cleanup.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
finish_guest() {
  local result=$1
  if (( result != 0 )); then
    echo "FAILED: $target ($stage, exit $result)" | tee -a "$work/failures" >&2
  fi
  if [[ $created == yes ]] && ! orbctl delete -f "$machine"; then
    echo "FAILED: $target (cleanup, machine $machine)" | tee -a "$work/failures" >&2
    result=1
  fi
  if (( result == 0 )); then echo "PASSED: $target"; fi
  exit "$result"
}

run_guest() (
  set -euo pipefail
  target=$1
  created=no
  stage=create
  trap 'finish_guest "$?"' EXIT
  machine="nftbl-$target-$(uuidgen | cut -c1-12 | tr '[:upper:]' '[:lower:]')"
  echo "=== $machine ==="
  orbctl create --isolated --isolate-network --arch "$2" "$(image_for "$target")" "$machine"
  created=yes
  stage=setup
  guest=(orbctl run -m "$machine" -u root -w /)
  "${guest[@]}" mkdir /repo
  if [[ $2 == arm64 ]]; then
    # Include working-tree edits to tracked sources, never the whole checkout.
    files=(Makefile go.mod go.sum cmd internal test/fixtures/feeds test/e2e/feedserver test/integration/run.sh test/run.sh)
    if [[ $target == builder ]]; then
      files+=(LICENSE configs systemd fail2ban docs packaging test/e2e/provision.sh test/e2e/vm-test.sh)
    fi
    git ls-files -z "${files[@]}" | COPYFILE_DISABLE=1 tar --no-xattrs -cf - --null -T - |
      "${guest[@]}" tar -xf - -C /repo
    if [[ $target == builder ]]; then
      stage=build
      "${guest[@]}" bash -s < test/orbstack/build-amd64.sh
      stage=package-transfer
      # Extract this allowlisted archive once with native tar. On Ubuntu
      # 26.04 under Rosetta, guest tar can fail opening files with ENOSYS.
      "${guest[@]}" tar -C /repo -cf - dist bin/feedserver-linux test/fixtures/feeds \
        test/e2e/provision.sh test/e2e/vm-test.sh | tar -xf - -C "$payload"
    else
      stage=tests
      "${guest[@]}" bash -s -- "$target" < test/orbstack/arm64.sh
    fi
  else
    stage=architecture
    "${guest[@]}" bash -es <<'GUEST'
    if command -v dpkg >/dev/null; then
      test "$(dpkg --print-architecture)" = amd64
    else
      test "$(rpm --eval "%{_arch}")" = x86_64
    fi
GUEST
    stage=upload
    orbctl push -m "$machine" "$payload/bin" "$payload/dist" "$payload/test" /repo/
    stage=provision
    "${guest[@]}" bash /repo/test/e2e/provision.sh "$target"
    stage=phase1
    "${guest[@]}" bash /repo/test/e2e/vm-test.sh phase1
    stage=restart
    orbctl restart "$machine"
    stage=boot
    "${guest[@]}" timeout 90 bash -c 'until systemctl is-active --quiet multi-user.target; do sleep 1; done'
    stage=phase2
    "${guest[@]}" bash /repo/test/e2e/vm-test.sh phase2
  fi
)

if [[ $arch == amd64 ]]; then
  payload=$work/payload
  mkdir "$payload"
  run_guest builder arm64
fi
failed=0
for target in "${targets[@]}"; do
  # Keep errexit active inside run_guest even when one target fails.
  set +e
  run_guest "$target" "$arch"
  result=$?
  set -e
  if (( result != 0 )); then failed=$((failed + 1)); fi
done
echo "OrbStack $arch: $((${#targets[@]} - failed)) passed, $failed failed, $unavailable unavailable"
if (( failed > 0 )); then
  if [[ -f $work/failures ]]; then cat "$work/failures" >&2; fi
  exit 1
fi
