GO        ?= go
BINARY    := nft-blocklist
VERSION   ?= $(shell git describe --tags --always --dirty 2>/dev/null || echo dev)
LDFLAGS   := -s -w -X main.version=$(VERSION)
export BOX PROVIDER ARCH

.PHONY: all build vulncheck test lint fmt vet integration e2e e2e-destroy package clean

all: lint test build

build:
	CGO_ENABLED=0 $(GO) build -mod=readonly -trimpath -ldflags '$(LDFLAGS)' -o bin/$(BINARY) ./cmd/$(BINARY)

GOVULNCHECK := $(GO) run golang.org/x/vuln/cmd/govulncheck@v1.11.0

# Keep the default text output so findings return a failing exit status.
vulncheck: build
	CGO_ENABLED=0 $(GOVULNCHECK) ./...
	$(GOVULNCHECK) -mode binary bin/$(BINARY)

# Refresh golden files after intentional nftgen output changes.
golden:
	$(GO) test ./internal/nftgen -update

fmt:
	gofmt -l -w cmd internal test/e2e/feedserver

vet:
	$(GO) vet ./...

lint: vet
	@if command -v golangci-lint >/dev/null 2>&1; then \
		golangci-lint run ./...; \
	else \
		echo "golangci-lint not installed; ran go vet only"; \
	fi

# Resolve the host before building anything. OrbStack builds inside Linux.
.PHONY: help test-plan integration-plan integration-local e2e-plan test-runner
help:
	@echo 'make test[-plan]          Go unit tests (OrbStack fallback on Apple Silicon)'
	@echo 'make integration[-plan]   Linux network namespace tests'
	@echo 'make e2e[-plan]           Package, restart and restore tests'
	@echo 'make test-runner          Offline checks for both host platforms'
	@echo 'Examples: make e2e-plan BOX=weekly  |  make e2e BOX=debian13 PROVIDER=libvirt'

test test-plan: export GO := $(GO)
test test-plan integration integration-plan e2e e2e-plan e2e-destroy:
	@bash test/run.sh $@

# Also used by CI. Only the local Linux backend needs host Go binaries.
integration-local: build
	$(GO) build -mod=readonly -o bin/feedserver ./test/e2e/feedserver
	env -u NFTBL_IN_NS test/integration/run.sh

test-runner:
	bash test/runner-test.sh

# Compatibility aliases for the original OrbStack commands.
.PHONY: arm64-plan arm64-test amd64-plan amd64-test
arm64-plan arm64-test: export BOX := $(or $(BOX),all)
arm64-plan arm64-test amd64-plan amd64-test: export PROVIDER := orbstack
arm64-plan: integration-plan
arm64-test: integration
amd64-plan: e2e-plan
amd64-test: e2e

# Build .deb and .rpm with nfpm into dist/. RPM forbids dashes in versions,
# so git-describe suffixes are folded into dots.
PKG_VERSION := $(shell echo $(VERSION) | sed 's/^v//; s/-/./g')

package: build
	@command -v nfpm >/dev/null 2>&1 || { echo "nfpm required: go install github.com/goreleaser/nfpm/v2/cmd/nfpm@latest"; exit 1; }
	mkdir -p dist
	rm -f dist/nft-blocklist_*.deb dist/nft-blocklist-*.rpm
	NFPM_VERSION=$(PKG_VERSION) nfpm package -f packaging/nfpm.yaml -p deb -t dist/
	NFPM_VERSION=$(PKG_VERSION) nfpm package -f packaging/nfpm.yaml -p rpm -t dist/

clean:
	rm -rf bin dist
