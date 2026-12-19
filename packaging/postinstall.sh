#!/bin/sh
# Post-install: register units but do NOT enable/start them — an admin must
# review /etc/nft-blocklist/config.yaml (especially the allowlist) before a
# tool that drops traffic goes live. Auto-starting a firewall tool that the
# operator hasn't configured is how people lock themselves out.
set -e

# Recovery callbacks must not print installation advice or change units.
case "${1-}" in
  configure|[0-9]*) ;;
  *) exit 0 ;;
esac

if command -v systemctl > /dev/null 2>&1; then
  systemctl daemon-reload || true
fi

# dpkg supplies the previous version on configure. RPM supplies an instance
# count and runs the old package's removal hook after this script.
case "${1-}:${2-}" in
  configure:|1:) ;;
  configure:2.0.0|configure:2.1.0|[0-9]*:*)
    cat >&2 <<'EOF'
If upgrading from nft-blocklist 2.0.0 or 2.1.0, the old package disables
nft-blocklist.timer and nft-blocklist-restore.service during the upgrade.
After the transaction, check both units and restore your previous settings.
See /usr/share/doc/nft-blocklist/upgrading.md
EOF
    exit 0 ;;
  *) exit 0 ;;
esac

cat <<'EOF'
nft-blocklist installed.

Next steps:
  1. review /etc/nft-blocklist/config.yaml and feeds.d/
  2. add YOUR management IPs to /etc/nft-blocklist/allowlist.txt
  3. dry run:            nft-blocklist update --dry-run | less
  4. enable:             systemctl enable --now nft-blocklist.timer
     boot protection:    systemctl enable nft-blocklist-restore.service
  5. verify:             nft-blocklist status
EOF
