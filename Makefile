PROJECT_NAME ?= PressAny
DESTINATION ?= platform=iOS Simulator,name=iPhone 18 Pro
TEST_OPTIONS ?=

.PHONY: bootstrap generate build test test-share-ui test-package-ios test-core test-sameboy-bridge bootroms known-dumps

bootstrap:
	./Scripts/bootstrap.sh

bootroms:
	./Scripts/generate-sameboy-bootroms.sh

generate:
	xcodegen generate

build:
	xcodebuild -project $(PROJECT_NAME).xcodeproj -scheme $(PROJECT_NAME) -destination '$(DESTINATION)' build

test:
	xcodebuild -project $(PROJECT_NAME).xcodeproj -scheme $(PROJECT_NAME) -destination '$(DESTINATION)' $(TEST_OPTIONS) test

test-share-ui:
	./Scripts/test-share-ui.sh

test-package-ios:
	cd Packages/EmulatorKit && xcodebuild -scheme EmulatorKit-Package -destination '$(DESTINATION)' test

test-core:
	swift test --package-path Packages/EmulatorKit

test-sameboy-bridge:
	./Scripts/test-sameboy-bridge-linux.sh

# Refresh the bundled No-Intro data from files downloaded in a browser. A system left out keeps its records:
#   make known-dumps GB=<Game Boy .zip> GBC=<Game Boy Color .zip> GBA=<Game Boy Advance .zip>
known-dumps:
	./Scripts/generate-known-dumps.py $(if $(GB),--gb "$(GB)") $(if $(GBC),--gbc "$(GBC)") $(if $(GBA),--gba "$(GBA)") Packages/EmulatorKit/Sources/GameIdentity/Resources/KnownDumps.json
