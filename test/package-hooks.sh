#!/usr/bin/env bash
# Exercise the hooks shipped in the actual artifacts without installing them.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dpkg-deb -e dist/nft-blocklist_*.deb "$tmp/deb"
rpm -qp --qf '%{PREUN}' dist/nft-blocklist-*.rpm > "$tmp/preun"
rpm -qp --qf '%{POSTIN}' dist/nft-blocklist-*.rpm > "$tmp/postin"
dpkg-deb --fsys-tarfile dist/nft-blocklist_*.deb |
    tar -xO ./usr/share/doc/nft-blocklist/upgrading.md | cmp docs/upgrading.md -
bsdtar -xOf dist/nft-blocklist-*.rpm /usr/share/doc/nft-blocklist/upgrading.md | cmp docs/upgrading.md -

export LOG="$tmp/calls"
cat > "$tmp/systemctl" <<'STUB'
#!/bin/sh
echo "$*" >> "$LOG"
STUB
chmod +x "$tmp/systemctl"
# Only expose the stub and cat to the hooks, never the host service manager.
ln -s "$(command -v cat)" "$tmp/cat"

run_hook() {
    local expected=$1 hook=$2
    shift 2
    : > "$LOG"
    PATH="$tmp" /bin/sh "$tmp/$hook" "$@" > "$tmp/output" 2>&1 || {
        cat "$tmp/output" >&2
        exit 1
    }
    if [[ $(cat "$LOG") != "$expected" ]]; then
        echo "Unexpected systemctl calls for $hook $*" >&2
        cat "$LOG" >&2
        exit 1
    fi
}

# No unit changes during replacement, recovery or unknown operations.
run_hook '' deb/prerm upgrade 2.2.0
run_hook '' deb/prerm failed-upgrade 2.0.0 2.1.0
run_hook '' deb/prerm deconfigure
run_hook '' deb/prerm
run_hook '' preun 1
run_hook '' preun 2
run_hook '' preun unknown

remove=$'disable --now nft-blocklist.timer\ndisable nft-blocklist-restore.service'
run_hook "$remove" deb/prerm remove
run_hook "$remove" preun 0

run_hook daemon-reload deb/postinst configure ''
grep -q 'Next steps' "$tmp/output"
run_hook daemon-reload postin 1
grep -q 'Next steps' "$tmp/output"
run_hook '' deb/postinst abort-upgrade 2.1.0
run_hook daemon-reload deb/postinst configure 2.1.1
[[ ! -s $tmp/output ]]
for old in 2.0.0 2.1.0; do
    run_hook daemon-reload deb/postinst configure "$old"
    grep -q 'upgrading.md' "$tmp/output"
done
run_hook daemon-reload postin 2
grep -q 'upgrading.md' "$tmp/output"
