#!/bin/sh
# Prepares a matrix VM: installs the locally built package with the
# distro's own package manager (this is itself part of the test — the
# .deb/.rpm must install cleanly everywhere).
set -eu

# Fail if a cached or rolling image silently changes the release under test.
# shellcheck disable=SC1091
. /etc/os-release
echo "Testing $PRETTY_NAME"
case "$1:$ID:${VERSION_ID:-}:${VERSION_CODENAME:-}" in
  ubuntu2204:ubuntu:22.04:*|ubuntu2404:ubuntu:24.04:*|ubuntu2604:ubuntu:26.04:*) ;;
  debian12:debian:12:*|debian13:debian:13:*|debian14:debian:*:forky) ;;
  rocky9:rocky:9.*:*|rocky10:rocky:10.*:*|fedora44:fedora:44:*|fedora45:fedora:45:*) ;;
  alma8:almalinux:8.*:*|alma9:almalinux:9.*:*|alma10:almalinux:10.*:*|al2023:amzn:2023:*) ;;
  leap156:opensuse-leap:15.6:*|leap161:opensuse-leap:16.1:*) ;;
  *) echo "Unexpected OS for $1" >&2; exit 1 ;;
esac

# dist/ may contain packages from prior builds (e.g. git-describe vs tag);
# install only the newest file so package managers never see two versions.
pick_newest() {
  # shellcheck disable=SC2012
  ls -t "$@" | head -n1
}

if command -v apt-get > /dev/null 2>&1; then
  apt-get update -q
  pkg=$(pick_newest /repo/dist/nft-blocklist_*.deb)
  apt-get install -y "$pkg"
elif command -v dnf > /dev/null 2>&1; then
  pkg=$(pick_newest /repo/dist/nft-blocklist-*.rpm)
  dnf install -y "$pkg"
elif command -v zypper > /dev/null 2>&1; then
  pkg=$(pick_newest /repo/dist/nft-blocklist-*.rpm)
  if ! command -v nft >/dev/null; then
    # Minimal Leap guests may lack repositories. Use the official OSS repo
    # for dependencies and keep signature verification on for distro RPMs.
    if [ "$VERSION_ID" = 15.6 ]; then
      base=https://downloadcontent.opensuse.org
    else
      base=https://download.opensuse.org
    fi
    repo=nftbl-test-oss
    if ! zypper lr -u | grep -q "$repo"; then
      zypper --non-interactive addrepo "$base/distribution/leap/$VERSION_ID/repo/oss/" "$repo"
    fi
    zypper --non-interactive --gpg-auto-import-keys refresh "$repo"
    zypper --non-interactive --no-refresh install --repo "$repo" nftables
  fi
  rpm -U --replacepkgs "$pkg"
else
  echo "no supported package manager" >&2
  exit 1
fi

nft-blocklist version
