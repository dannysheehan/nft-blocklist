# Contributing

This repository contains `nft-blocklist`, a Go CLI that maintains nftables
blocklist sets from curated threat-intelligence feeds. The legacy v1 Bash
script lives frozen in `legacy/` and does not accept changes.

## Toolchain

- Go 1.26.12+ (`go.mod` is authoritative)
- `nft` (nftables), `ip` and `unshare` for local Linux integration tests
- `golangci-lint` for linting, `nfpm` for packaging, Vagrant + libvirt (or
  VirtualBox) for the e2e matrix. On Linux with KVM, set
  `VAGRANT_DEFAULT_PROVIDER=libvirt`.
- On Apple Silicon, [OrbStack](#orbstack-on-apple-silicon) can build and run
  the integration and E2E suites without Go or nfpm on the Mac.

## Commands

| Command            | What it does                                              |
|--------------------|-----------------------------------------------------------|
| `make build`       | static binary at `bin/nft-blocklist`                      |
| `make test-plan`   | show where the Go unit tests will run |
| `make test`        | run the Go unit tests |
| `make vulncheck`   | scan source and built CLI against the Go vulnerability database (requires network) |
| `make golden`      | regenerate nftgen golden files after changes              |
| `make lint`        | go vet + golangci-lint                                    |
| `make integration-plan` | preview the host or guest used for nftables tests |
| `make integration` | exercise nftables inside a Linux network namespace |
| `make e2e-plan BOX=…` | list available and missing guest images without building packages |
| `make e2e BOX=…` | install packages and verify firewall restore after restart |
| `make test-runner` | exercise the Linux and macOS runners offline with simulated hosts |

## Testing on Ubuntu and macOS

Choose the test layer first. The same Make targets work on both desktops.
Run `make help` for a summary. A preview does not build packages or start guests.

```zsh
make test-plan
make test
make integration-plan
make integration
make e2e-plan BOX=debian13
make e2e BOX=debian13
make e2e-plan BOX=weekly
make e2e BOX=weekly
```

| Test | Linux | Apple Silicon macOS |
| --- | --- | --- |
| Unit | Local Go | Local Go if installed, otherwise Ubuntu ARM64 on OrbStack |
| Integration | Local Linux kernel, private network namespace | Ubuntu 26.04 ARM64 on OrbStack, private network namespace |
| E2E | Vagrant with libvirt, VirtualBox or [Talos](#talos-hypervisor) | OrbStack with amd64 emulation |

On Apple Silicon without Go, `make test` creates an isolated Ubuntu 26.04
guest, downloads Go and dependencies, runs `go test ./...` and deletes the
guest. This exercises Linux ARM64 code. Use `make test PROVIDER=local` to
require a local toolchain or `make test PROVIDER=orbstack` to force the guest.
A failed local test never triggers a second run in a guest.

On Linux, omit `BOX` for local integration. `make integration-plan` probes
namespace creation and reports the selected mode without invoking sudo.

| `NFTBL_NETNS_MODE` | Linux behaviour |
| --- | --- |
| `auto` (default) | Probe `unshare -r -n true`. On a permission denial such as a blocked UID mapping, explain the failure and use interactive sudo if a terminal is available. |
| `user` | Require unprivileged namespaces. Fail on a blocked probe without trying sudo. |
| `sudo` | Use `sudo -n unshare -n` for CI or a terminal with cached sudo credentials. |

Both paths isolate nftables in a private network namespace. The sudo path
runs the test script and built binaries as root, so use a trusted checkout.
The runner never retries a failed test with elevated privileges.

For E2E, Linux selects VirtualBox when `VBoxManage` is available and libvirt
otherwise. Intel macOS defaults to VirtualBox for E2E.

Use `PROVIDER=libvirt`, `PROVIDER=virtualbox`, `PROVIDER=talos` or `PROVIDER=orbstack` to override
E2E selection. `PROVIDER` takes precedence over `VAGRANT_DEFAULT_PROVIDER`.
Packages currently target Linux amd64. `ARCH` can assert the required architecture
and fails early on an unsupported combination. See [VM tests](#vm-tests) for
the shared suite names and distro list.

### OrbStack on Apple Silicon

Start OrbStack and install Vagrant with the `vagrant-orbstack` plugin.
Only the OrbStack integration runner takes additional ARM64 distro selections.

```zsh
make integration BOX=ubuntu2604
make integration BOX=debian13
make integration BOX=raspios13
make integration BOX=all
```

The older `arm64-plan` and `arm64-test` aliases select all three integration
guests by default. `amd64-plan` and `amd64-test` select OrbStack E2E.

The preflight checks the workstation's Vagrant plugin and OrbStack status.
The runner uses `orbctl` directly for explicit architecture, filesystem and
network isolation. It creates a fresh machine per target, streams the
tracked source files with local edits, and deletes that machine on exit.
Add new source files to Git before testing. OrbStack builds need no host Go toolchain.
Guest setup downloads APT packages, Go and module dependencies.

Ubuntu 26.04 and Debian 13 run the Go suite and the nftables integration
suite. For Raspberry Pi OS, a Debian 13 guest builds and tests the static
ARM64 binaries, then runs the integration suite in a chroot extracted from
the [Raspberry Pi OS Lite 64-bit image](https://www.raspberrypi.com/software/operating-systems/).
The Trixie image is about 530 MB compressed. Allow several GB of temporary
disk space. Update the dated URL and published SHA-256 together in
`test/orbstack/arm64.sh` when refreshing the image.

The ARM64 integration tests use a private network namespace. For amd64,
the runner builds the Debian and RPM packages once in a native Debian 13
guest. Each [emulated Intel machine](https://docs.orbstack.dev/machines/#intel-x86-emulation)
runs the existing package installation and nftables tests, restarts, then
checks systemd boot restore and timer persistence. This changes the test
machine's firewall. The runner always targets its own isolated guests.

The amd64 targets follow the `all`, `weekly`, `release` and `monthly` suites
below. Unavailable releases are listed and skipped in suites. An explicit
unavailable target or an empty selection fails before creating a machine.
OrbStack lists Rocky Linux 10 and AlmaLinux 10 in its catalog, but their
amd64 images require x86-64-v3. Run those two on a compatible x86-64 host
with Vagrant. The Apple Silicon runner reports them as unavailable.

The final OrbStack summary lists failures by target and stage, including
cleanup failures. A passing last guest does not clear an earlier failure.
Rerun an individual target with `make e2e BOX=debian13`, substituting
the failed name. For a cleanup failure, inspect the named machine with
`orbctl list` before removing anything.
OrbStack shares a Linux kernel across machines. Use real Pi hardware for Pi
kernel checks and the full VM matrix for distro kernels and cold boots.

## Supply chain audit

The weekly **Supply chain audit** workflow calls the pinned read-only workflow
in `dannysheehan/security-standards`. Run it manually on the default branch
after changing branch rules. It checks required jobs and retains the SPDX
dependency graph, SHA-256 and observed commit for 30 days. After downloading
and extracting the artifact, run `sha256sum -c SHA256SUMS` and compare
`observed_default_commit` in `provenance.json` with the workflow revision.
GitHub may index dependencies asynchronously. The snapshot is unsigned and
describes the repository graph, not the contents of a release binary.

Required CI checks scan history with Gitleaks, review PR dependencies,
verify module checksums and reject module drift. Use `GOTOOLCHAIN=local`
and `GOWORK=off` to reproduce CI with the Go version from `go.mod`.

## Release dry run

From **Actions → Release → Run workflow**, select `master`. Alternatively,
run `gh workflow run release.yml --ref master` and open the resulting
**Release dry run** in Actions.

The build scans the source and executable, checks the Debian and RPM
packages and their upgrade hooks, then uploads the packages, changelog
and checksums as `release-files`. A fresh runner downloads the artifact
and verifies the packages, changelog and checksum manifest. Expect **build** and **dry-run** to pass
and **publish** to be skipped. Manual builds use `0.0.0.dryrun.<run ID>`
and create no tag or GitHub release. Only a `v*` tag push can publish.

For a tagged release, download both packages and the accompanying
`SHA256SUMS` into the same directory and run `sha256sum -c SHA256SUMS`.
This checks transfer integrity. The manifest is unsigned.

## VM tests

Run `make e2e-plan BOX=release` to list release targets without starting VMs.
Use `make e2e BOX=debian13` for one disposable guest or `make e2e` for
all targets on the selected provider. For libvirt and VirtualBox, set
`KEEP=1` to inspect a guest afterwards. Run `make e2e-destroy BOX=debian13`
with the same provider to remove that guest. Omitting `BOX` selects all for these two providers.
Talos requires one explicit box for creation and cleanup.
OrbStack always removes the temporary guests it creates.

| Distribution | Release targets |
| --- | --- |
| Ubuntu LTS | `ubuntu2204`, `ubuntu2404`, `ubuntu2604` |
| Debian | `debian12`, `debian13` |
| Rocky Linux | `rocky9`, `rocky10` |
| AlmaLinux | `alma8`, `alma9`, `alma10` |
| Amazon Linux 2023 | `al2023` (local VM, no AWS account needed) |
| openSUSE Leap | `leap161` |
| Fedora | `fedora44`, `fedora45` |

Use `make e2e BOX=release` for the table above. The smaller
`make e2e BOX=weekly` suite covers Ubuntu 24.04, Debian 13, Rocky 9,
Fedora 45 and Leap 16.1. Use `make e2e BOX=monthly` for the Leap 15.6
legacy nftables regression test (`leap156`) and the Debian 14 testing
preview (`debian14`). These commands do not schedule runs. The default
`make e2e` includes both the release and compatibility suites.

The full matrix uses x86-64 Linux, KVM and Vagrant with the libvirt plugin.
Use `VAGRANT_DEFAULT_PROVIDER=libvirt` if VirtualBox is also installed.
VirtualBox omits the `leap161` and `debian14` images.

Forky is a preview. Its first libvirt run downloads Debian's daily generic image,
checks SHA512 and caches a local Vagrant box. This needs curl, sha512sum,
qemu-img, Python 3, ssh-keygen and genisoimage. To refresh the image after
destroying the VM, run `vagrant box remove nft-blocklist/debian-14-preview`.
The private SSH key stays under the ignored `test/e2e/.vagrant/` directory.

Each guest checks its OS version, installs a local package, applies fixture
feeds repeatedly and checks live sets after each update. The guest reboots
with the feed server offline to check restoration and timer scheduling.
The suite uses network access for images and distro dependencies only.

### Talos Hypervisor

From a Linux controller, list all 16 targets with `make e2e-plan PROVIDER=talos`.
This lists supported OS labels without querying the host. Each live run
uses **one explicit box** and its own pinned amd64 cloud image. Suite names
such as `weekly` are for listing only on this backend.

Install [vagrant-talos](https://github.com/dannysheehan/vagrant-talos#build-and-try-it)
from the local gem with upload and reload support (0.1.0.pre.2). Keep its
isolated `VAGRANT_HOME` exported. Use Vagrant 2.4.9, OpenSSH with SFTP,
talosctl 1.15 and Ruby. The guest needs UEFI, cloud-init, sudo, serial
console output, DHCP and access to its distro repositories.

Choose a disposable guest on a host where you control configuration writes.
The guest grants passwordless sudo to the temporary SSH user and exercises
real firewall rules. Review the Talos context, local pool mount and available
resources. Supply an existing library image and its independently verified
SHA-256 digest. Size the disk for the image's virtual capacity. Replace the
sample values before running these commands in a dedicated Zsh session.

```zsh
export TALOSCTL=/opt/talos/bin/talosctl TALOSCONFIG=/secure/talosconfig
export TALOS_NODE=192.0.2.10 TALOS_HOSTNAME=worker-1
export TALOS_LINK=eth0 TALOS_SSH_CIDR=192.0.2.0/24
export TALOS_POOL=guests TALOS_MOUNT=/var/mnt/guests
export TALOS_LIBRARY=images TALOS_IMAGE=ubuntu-24.04.img
export IMAGE_DIGEST="sha256:REPLACE_WITH_64_HEX_DIGITS"
export TALOS_CPU_BUDGET=4 TALOS_MEMORY_BUDGET_GIB=6
export TALOS_DISK_BUDGET_GIB=40 TALOS_DISK_GIB=8
export TALOS_MEMORY_MIB=1024 TALOS_TEST_ID="trial-$(openssl rand -hex 6)"
export GUEST_KEY="$HOME/.ssh/disposable_ed25519"
make e2e PROVIDER=talos BOX=ubuntu2404
```

Keep the corresponding public key at `$GUEST_KEY.pub`. Use a fresh test ID
of 1–32 lowercase letters, digits or hyphens. The VM gets one vCPU and
defaults to 1024 MiB RAM. Budget for all configured guests and leave
headroom for package installation. Amazon Linux 2023 can exhaust memory
during DNF metadata processing at 768 MiB. For Forky the guest config
enables DHCP on the virtio NIC if no global IPv4 address exists.

The runner previews creation, waits for verified SSH and cloud-init, and
checks for a new Linux boot ID before testing restored rules. On Fedora,
only the known hostname warning is accepted after verifying the hostname.
Set `KEEP=1` to inspect the VM. For later cleanup use
`make e2e-destroy PROVIDER=talos BOX=ubuntu2404` with the same box, test ID,
settings and key. Preserve `test/e2e/.vagrant/talos-e2e-$TALOS_TEST_ID`
until cleanup succeeds. If interrupted, inspect guest ownership before retrying.

Cleanup halts the named guest and removes its definition. **The disk remains
on the host.** Verify that it is detached and belongs to the disposable
guest before reclaiming it separately. Never reuse an ID to run tests on
an existing VM.

## Code standards

- **Comment the why.** Every package and every exported function carries a
  doc comment that explains *why* it exists and why it behaves the way it
  does (safety rationale, upstream quirks, kernel behavior), not a
  restatement of the signature. If a decision came from a real incident or
  a research finding, say so in the comment.
- **Documentation is a deliverable.** Behavior changes update `docs/`.
  Architecture and flow explanations use [mermaid](https://mermaid.js.org/)
  diagrams (flowchart for pipelines/structure, sequence for interactions) —
  see `docs/architecture.md` for the house style.
- `gofmt` clean; `golangci-lint` clean (config in `.golangci.yml`).
- Errors are wrapped with context: `fmt.Errorf("fetching %s: %w", name, err)`.
- No global state; packages under `internal/` expose small interfaces so unit
  tests can mock the filesystem/network/nft boundary (see `nftctl.Runner`).
- Anything that touches the network or the kernel is behind an interface;
  pure logic (parsing, IP math, rendering) must stay pure and unit-tested.
- Table-driven tests; fixtures in `test/fixtures/`; golden files in
  `internal/nftgen/testdata/` (regenerate with `make golden`, review the diff).
- Safety rails are contract, not implementation detail. Never weaken:
  atomic apply, shrink guard, bogon rejection, allowlist-wins, and the
  rule that feed updates never touch the `dynamic4`/`dynamic6` sets.

## Task briefs (for delegated / AI-assisted work)

Every delegated task should be written as a brief with these sections, and a
task is done only when `make lint test` passes plus the brief's own
acceptance commands:

```markdown
## Goal
One paragraph. What behavior exists after this task that didn't before.

## Files in scope
Exact paths the task may create/modify. Anything else is out of bounds.

## Interfaces
Signatures/types to implement or consume (copy them in, don't paraphrase).

## Fixtures
Which files under test/fixtures/ to use; add new ones if listed here.

## Acceptance
Exact commands and expected observable results, e.g.
  go test ./internal/feed -run TestParseIpsum
  bin/nft-blocklist update --dry-run --config test/fixtures/config-min.yaml
```

## Commit style

Small, single-purpose commits; imperative subject lines
(`feed: reject prefixes broader than /8`). Reference the phase/task from
`docs/architecture.md` where relevant.
