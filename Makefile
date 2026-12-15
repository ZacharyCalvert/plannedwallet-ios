.PHONY: generate open test build-prod build-stage clean

SCHEME_PROD ?= PlannedWallet-Prod
SCHEME_STAGE ?= PlannedWallet-Stage
SIMULATOR ?= platform=iOS Simulator,name=iPhone 16

generate:
	xcodegen generate

open: generate
	open PlannedWallet.xcodeproj

test: generate
	xcodebuild test \
		-project PlannedWallet.xcodeproj \
		-scheme $(SCHEME_STAGE) \
		-destination "$(SIMULATOR)" \
		CODE_SIGNING_ALLOWED=NO

build-prod: generate
	xcodebuild build \
		-project PlannedWallet.xcodeproj \
		-scheme $(SCHEME_PROD) \
		-configuration Release-Prod \
		-destination "generic/platform=iOS" \
		CODE_SIGNING_ALLOWED=NO

build-stage: generate
	xcodebuild build \
		-project PlannedWallet.xcodeproj \
		-scheme $(SCHEME_STAGE) \
		-configuration Release-Stage \
		-destination "generic/platform=iOS" \
		CODE_SIGNING_ALLOWED=NO

clean:
	rm -rf PlannedWallet.xcodeproj build dist DerivedData
