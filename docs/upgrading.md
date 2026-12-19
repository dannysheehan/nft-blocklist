# Upgrading from v2.0.0 or v2.1.0

The Debian and RPM packages for these versions stop and disable the daily
timer and disable boot restoration when replaced. They leave the live
nftables rules in place. The problem can go unnoticed until feeds go stale
or the machine reboots.

The outgoing package runs its own removal script. On Debian this happens
before the new package can save any settings. The new package cannot tell
whether a disabled unit was disabled deliberately. It leaves that choice
to you.

## Before upgrading

Record the output of each command separately. A disabled or inactive unit
can return a nonzero exit code.

```sh
systemctl is-enabled nft-blocklist.timer
systemctl is-active nft-blocklist.timer
systemctl is-enabled nft-blocklist-restore.service
```

## After the package transaction finishes

Repeat those checks before rebooting. Run only the commands that match
your previous settings. If you already upgraded without recording them,
check your deployment configuration or backups first.

| Previous setting | Command if the setting changed |
| --- | --- |
| Timer enabled at boot | `sudo systemctl enable nft-blocklist.timer` |
| Boot restoration enabled | `sudo systemctl enable nft-blocklist-restore.service` |
| Timer active | `sudo systemctl start nft-blocklist.timer` |

An enabled but stopped timer should stay stopped. An active but disabled
timer needs only the start command. Leave masked units masked. For a unit
that was enabled only until reboot, use `enable --runtime` instead of
`enable`. Starting the timer can trigger a missed update, so review the
configuration and management allowlist first. Enabling the restore service
for the next boot does not require running it now.

Repeat the checks to confirm your settings. Upgrades between packages
containing the corrected removal script preserve them automatically.
