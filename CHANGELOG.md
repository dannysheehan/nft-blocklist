# Changelog

## v2.1.1 (unreleased)

**Before upgrading from v2.0.0 or v2.1.0**, [record your systemd settings](https://github.com/dannysheehan/nft-blocklist/blob/master/docs/upgrading.md).
The outgoing package disables the timer and boot restoration. After the
upgrade, restore your previous settings and run `sudo nft-blocklist update`
before rebooting to refresh both live and saved rules.

- Fixed repeated refreshes on nftables 0.9.8 that could leave the static
  blocklist and allowlist empty despite a successful update.
- Restored saved rules after openSUSE boot cleanup and the base nftables
  service so their ruleset resets cannot erase the restored table.
- Fixed Debian and RPM removal scripts so future upgrades preserve scheduled
  updates and boot restoration.
- Updated Go to 1.26.12 for standard library security fixes. CI and release
  builds now scan the source and executable with `govulncheck` and verify
  that both packages contain the scanned executable.
- Corrected the Debian Maintainer and RPM Packager email to `danny@ftmon.org`.
  The address in v2.0.0 and v2.1.0 was incorrect. Please use
  [private vulnerability reporting](https://github.com/dannysheehan/nft-blocklist/security/advisories/new)
  for security reports.
- Included the full MIT licence and copyright notice in both packages.

## v2.1.0 (2026-12-07)

- Added the NetAPI honeypot IPv4 feed to the default inbound blocklist.
  To opt out, set `enabled: false` in `/etc/nft-blocklist/feeds.d/35-netapi.yaml`
  before the first update after upgrading.
- Removed the retired abuse.ch SSLBL IP feed from the shipped catalogue.
  If an upgrade preserves your edited `/etc/nft-blocklist/feeds.d/60-abusech.yaml`,
  remove the `sslbl-c2` entry from that copy. Feodo Tracker ships disabled and
  is marked stale.
- Updated `go4.org/netipx` to improve prefix endpoint calculation in blocklist
  aggregation and allowlist subtraction.
- Fixed the libvirt end-to-end test matrix and made package builds clear
  stale Debian and RPM artifacts before rebuilding.
- Pinned GitHub Actions by commit SHA and separated package building from
  release publishing. Renovate tracks dependency updates.

## v2.0.0 (2026-07-03)

Complete rewrite. The repo was renamed `iptables-ipset-blacklists` →
`nft-blocklist` (GitHub redirects the old URLs).

### Added

- Go CLI `nft-blocklist` (`update`, `validate`, `status`, `rollback`,
  `version`) replacing `blacklists.sh`.
- Native nftables backend: dedicated `table inet blocklist`, interval sets
  with automatic CIDR merging, IPv6 support, single atomic `nft -f`
  transaction per update.
- Safety rails: bogon/private/default-route rejection, per-feed entry caps,
  HTML-error-page detection, shrink guard against collapsed feeds,
  last-known-good ruleset with `rollback` and boot restore.
- Curated default feed catalog (Spamhaus DROP v4/v6, FireHOL level1,
  blocklist.de, CINS Army, ipsum with confidence scoring; abuse.ch C2 and
  Tor exits shipped disabled) with per-feed metadata: format, family, risk
  tier, fail policy, minimum fetch interval.
- HTTP fetch cache with ETag/Last-Modified conditional requests.
- Notifications: event model (allowlist collision, update failed, shrink
  guard, feed degraded, rollback, planned drop-spike) with webhook and
  command sinks; telegram/signal/whatsapp/discord reserved in the schema.
- systemd units: hardened oneshot service (CPUQuota/MemoryMax replace
  cpulimit), jittered daily timer, boot-restore service, OnFailure notifier.
- fail2ban integration: bans land in separate `dynamic4`/`dynamic6` sets
  that feed updates never touch.
- Packaging: `.deb`/`.rpm` via nfpm.
- Tests: unit (parsers, IP math, golden rulesets, orchestration), real-kernel
  integration in unprivileged network namespaces, five-distro Vagrant e2e
  matrix (Ubuntu 24.04, Debian 12, Rocky 9, Leap 15.6, Fedora).

### Changed

- Default block action is `drop` (v1 used REJECT on service ports);
  `reject` remains available via `policy.action`.
- Allowlist ("whitelist" in v1) is now subtracted from feeds *and* enforced
  by an accept rule; collisions notify instead of only emailing root.

### Removed

- iptables/ipset/cron/cpulimit stack (script preserved in `legacy/`).
- Dead v1 feeds: openbl.org, autoshun.org, infiltrated.net,
  palevo/spyeye/zeus trackers, emerging threats RBN, dshield top10.
- PSAD `top_attackers` import (superseded by fail2ban integration).
