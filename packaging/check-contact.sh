#!/bin/sh
set -eu

# Check the final artifacts against the public contact independently of nFPM.
expected='Danny Sheehan <danny@ftmon.org>'
deb_contact=$(dpkg-deb -f dist/nft-blocklist_*.deb Maintainer)
rpm_contact=$(rpm -qp --qf '%{PACKAGER}' dist/nft-blocklist-*.rpm)

if [ "$deb_contact" != "$expected" ] || [ "$rpm_contact" != "$expected" ]; then
    printf 'Expected %s\nDebian Maintainer: %s\nRPM Packager: %s\n' \
        "$expected" "$deb_contact" "$rpm_contact" >&2
    exit 1
fi
