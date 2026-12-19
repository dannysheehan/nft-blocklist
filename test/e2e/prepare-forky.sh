#!/usr/bin/env bash
# Debian 14 is testing. The registry's debian/testing64 predates Forky.
# Wrap Debian's official generic image in a local libvirt box and give it
# a NoCloud seed. No private key goes into the image or the VM payload.
set -euo pipefail
: "${FORKY_SEED:?run this via make e2e BOX=debian14}"
box=nft-blocklist/debian-14-preview
mkdir -p .vagrant/forky
if ! vagrant box list | grep -E "^$box +\\(libvirt," >/dev/null; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  base=https://cloud.debian.org/images/cloud/forky/daily/latest
  image=debian-14-generic-amd64-daily.qcow2
  (
    cd "$work"
    curl -fLsS --retry 3 "$base/SHA512SUMS" -o sums
    curl -fLsS --retry 3 "$base/$image" -o "$image"
    awk -v file="$image" '$2 == file' sums | sha512sum -c -
    mv "$image" box.img
    size=$(qemu-img info --output=json box.img | python3 -c 'import json,sys; print((json.load(sys.stdin)["virtual-size"]+2**30-1)//2**30)')
    printf '{"provider":"libvirt","format":"qcow2","virtual_size":%s}\n' "$size" >metadata.json
    tar -cf debian.box metadata.json box.img
  )
  vagrant box add --name "$box" --provider libvirt "$work/debian.box"
fi
cd .vagrant/forky
if [[ ! -f key ]]; then
  ssh-keygen -q -t ed25519 -N '' -f key
fi
echo 'instance-id: nft-blocklist-forky' >meta-data
printf '#cloud-config\nssh_authorized_keys:\n  - %s\n' "$(cat key.pub)" >user-data
genisoimage -quiet -output "$FORKY_SEED" -volid cidata -joliet -rock user-data meta-data
