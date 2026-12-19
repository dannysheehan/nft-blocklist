# Contributing

This repository contains `nft-blocklist`, a Go CLI that maintains nftables
blocklist sets from curated threat-intelligence feeds. The legacy v1 Bash
script lives frozen in `legacy/` and does not accept changes.

## Toolchain

- Go 1.26.12+ (`go.mod` is authoritative)
- `nft` (nftables) for integration tests
- `golangci-lint` for linting, `nfpm` for packaging, Vagrant + libvirt (or
  VirtualBox) for the e2e matrix. On Linux with KVM, set
  `VAGRANT_DEFAULT_PROVIDER=libvirt`.

## Commands

| Command            | What it does                                              |
|--------------------|-----------------------------------------------------------|
| `make build`       | static binary at `bin/nft-blocklist`                      |
| `make test`        | unit tests (no root, no network)                          |
| `make vulncheck`   | scan source and built CLI against the Go vulnerability database (requires network) |
| `make golden`      | regenerate nftgen golden files after changes              |
| `make lint`        | go vet + golangci-lint                                    |
| `make integration` | real-kernel tests in network namespaces (sudo)            |
| `make e2e BOX=…`   | Vagrant guests listed under VM tests below |

## Release dry run

From **Actions → Release → Run workflow**, select `master`. Alternatively,
run `gh workflow run release.yml --ref master` and open the resulting
**Release dry run** in Actions.

The build scans the source and executable, checks the Debian and RPM
packages and their upgrade hooks, then uploads the packages, changelog
and checksums as `release-files`. A fresh runner downloads the artifact
and verifies all three files. Expect **build** and **dry-run** to pass
and **publish** to be skipped. Manual builds use `0.0.0.dryrun.<run ID>`
and create no tag or GitHub release. Only a `v*` tag push can publish.

## VM tests

Run `test/e2e/run.sh --list release` to list release targets without starting VMs.
Use `make e2e BOX=debian13` for one disposable guest or `make e2e` for
all targets on the selected provider. Set `KEEP=1` to inspect a guest
afterwards. Run `make e2e-destroy` with the same provider to remove it.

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
VirtualBox omits the libvirt-only `leap161` and `debian14` images.

Forky is a preview. Its first run downloads Debian's daily generic image,
checks SHA512 and caches a local Vagrant box. This needs curl, sha512sum,
qemu-img, Python 3, ssh-keygen and genisoimage. To refresh the image after
destroying the VM, run `vagrant box remove nft-blocklist/debian-14-preview`.
The private SSH key stays under the ignored `test/e2e/.vagrant/` directory.

Each guest checks its OS version, installs a local package, applies fixture
feeds repeatedly and checks live sets after each update. The guest reboots
with the feed server offline to check restoration and timer scheduling.
The suite uses network access for images and distro dependencies only.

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
