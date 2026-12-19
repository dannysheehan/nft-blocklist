# SLES / openSUSE

The VM matrix covers openSUSE Leap 16.1 and retains 15.6 for regression tests.
On Leap 16.1, boot cleanup can flush the entire nftables ruleset. The
restore unit runs after that cleanup and before network setup.

## Install

```sh
sudo zypper install ./nft-blocklist-*.x86_64.rpm
sudo vi /etc/nft-blocklist/allowlist.txt          # ADD YOUR OWN IPs FIRST
sudo nft-blocklist update --dry-run | less
sudo nft-blocklist update
sudo systemctl enable --now nft-blocklist.timer
sudo systemctl enable nft-blocklist-restore.service
```

## Coexistence with firewalld / YaST

Same model as the RHEL family (see [rhel-family.md](rhel-family.md)):
firewalld and YaST's firewall module keep managing zones and services;
nft-blocklist owns an independent `table inet blocklist` at an earlier
hook priority. Neither reload path affects the other.
