#!/usr/bin/env bash
# Streamed into a fresh, isolated OrbStack machine by run.sh.
set -euo pipefail
cd /repo
# shellcheck disable=SC1091
. /etc/os-release
echo "$PRETTY_NAME / $(uname -m)"
[[ $(uname -m) == aarch64 && $(dpkg --print-architecture) == arm64 ]]
case "$1:$ID:$VERSION_ID" in
  unit:ubuntu:26.04|ubuntu2604:ubuntu:26.04|debian13:debian:13|raspios13:debian:13) ;;
  *) echo "Unexpected distro for $1" >&2; exit 1 ;;
esac
export DEBIAN_FRONTEND=noninteractive GOTOOLCHAIN=auto CGO_ENABLED=0
apt-get -qq update
if [[ $1 == unit ]]; then
  apt-get install -y --no-install-recommends ca-certificates golang-go >/dev/null
  exec go test ./...
fi
apt-get install -y --no-install-recommends ca-certificates golang-go make nftables iproute2 util-linux >/dev/null
go version
make test build
go build -o bin/feedserver ./test/e2e/feedserver

# Enter the network namespace before setting the integration runner's marker.
if [[ $1 != raspios13 ]]; then
  exec unshare -n env NFTBL_IN_NS=1 test/integration/run.sh
fi

# Pi OS Lite is not in OrbStack's catalog. Use its actual userspace with
# the same static binaries, without attaching a host disk or using loop devices.
apt-get install -y --no-install-recommends curl xz-utils fdisk e2fsprogs >/dev/null
cd /tmp
image=https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-12-24/2026-12-24-raspios-trixie-arm64-lite.img.xz
sha=32c714792587ada27dc9fb56fce9fe6f5232705d2321635ee6866078427e8e34
curl --fail --silent --show-error --location --proto '=https' --retry 2 -o pi.img.xz "$image"
echo "$sha  pi.img.xz" | sha256sum -c -
xz -d pi.img.xz
offset=$(partx --raw --noheadings --output START --nr 2 pi.img)
dd if=pi.img of=root.ext4 bs=4M iflag=skip_bytes skip="$((offset * 512))" status=none
mkdir /pi
debugfs -R 'rdump / /pi' root.ext4
test -f /pi/etc/rpi-issue
cp --remove-destination -L /etc/resolv.conf /pi/etc/resolv.conf
cp -R /repo /pi/repo
unshare -m --propagation private bash -eu <<'PI'
mount --bind /dev /pi/dev
mount --bind /proc /pi/proc
chroot /pi bash -eu <<'GUEST'
# shellcheck disable=SC1091
. /etc/os-release
head -1 /etc/rpi-issue
[[ $VERSION_CODENAME == trixie && $(dpkg --print-architecture) == arm64 ]]
if ! command -v nft || ! command -v ip; then
  apt-get -qq update
  apt-get install -y --no-install-recommends nftables iproute2 >/dev/null
fi
exec unshare -n env NFTBL_IN_NS=1 /repo/test/integration/run.sh
GUEST
PI
