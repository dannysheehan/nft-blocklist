#!/usr/bin/env bash
set -euo pipefail

# Check the built artifacts independently of the nFPM manifest.
debs=(dist/nft-blocklist_*.deb)
rpms=(dist/nft-blocklist-*.rpm)
if [[ ${#debs[@]} != 1 || ${#rpms[@]} != 1 || ! -f ${debs[0]} || ! -f ${rpms[0]} ]]; then
    echo 'Expected exactly one Debian package and one RPM in dist/' >&2
    exit 1
fi

deb_field() { dpkg-deb -f "${debs[0]}" "$1"; }
rpm_field() { rpm -qp --qf "%{$1}" "${rpms[0]}"; }

check() {
    if [[ $2 != "$3" ]]; then
        printf '%s: expected "%s", got "%s"\n' "$1" "$2" "$3" >&2
        exit 1
    fi
}

contact='Danny Sheehan <danny@ftmon.org>'
homepage='https://github.com/dannysheehan/nft-blocklist'
check 'Debian Maintainer' "$contact" "$(deb_field Maintainer)"
check 'RPM Packager' "$contact" "$(rpm_field PACKAGER)"
check 'Debian Package' nft-blocklist "$(deb_field Package)"
check 'RPM Name' nft-blocklist "$(rpm_field NAME)"
check 'Debian Homepage' "$homepage" "$(deb_field Homepage)"
check 'RPM URL' "$homepage" "$(rpm_field URL)"
check 'RPM Vendor' 'Danny Sheehan' "$(rpm_field VENDOR)"
check 'RPM License' MIT "$(rpm_field LICENSE)"
check 'Debian Architecture' amd64 "$(deb_field Architecture)"
check 'RPM Architecture' x86_64 "$(rpm_field ARCH)"

version=$(deb_field Version)
check 'RPM Version' "$version" "$(rpm_field VERSION)"

# Both packages must ship the exact executable scanned by govulncheck.
dpkg-deb --fsys-tarfile "${debs[0]}" |
    tar -xO ./usr/sbin/nft-blocklist | cmp bin/nft-blocklist -
bsdtar -xOf "${rpms[0]}" /usr/sbin/nft-blocklist | cmp bin/nft-blocklist -

# Compare the licence without installing or executing the packages.
dpkg-deb --fsys-tarfile "${debs[0]}" |
    tar -xO ./usr/share/doc/nft-blocklist/copyright | cmp LICENSE -
bsdtar -xOf "${rpms[0]}" /usr/share/licenses/nft-blocklist/LICENSE | cmp LICENSE -
