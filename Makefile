PROJECT := FocusBar.xcodeproj
SCHEME := FocusBar
DERIVED_DATA := .build/DerivedData
DERIVED_DATA_RELEASE := .build/DerivedData-Release
ARCHIVE_PATH := .build/FocusBar.xcarchive
APP_PATH := $(DERIVED_DATA)/Build/Products/Debug/FocusBar.app
RELEASE_APP_PATH := $(DERIVED_DATA_RELEASE)/Build/Products/Release/FocusBar.app
EXPORT_PATH := .build/export

.PHONY: dev build lint release archive export-appstore verify-signature notarize-check test ui-test-headless ui-test stop clean

dev: build
	-pkill -x FocusBar 2>/dev/null || true
	open $(APP_PATH)

build:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -derivedDataPath $(DERIVED_DATA) build

lint:
	swiftlint lint --strict

release:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED_DATA_RELEASE) ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build
	@echo "Verifying code signature and hardened runtime:"
	codesign --verify --deep --strict $(RELEASE_APP_PATH)
	codesign -dvvv $(RELEASE_APP_PATH)
	@if codesign -d --entitlements - $(RELEASE_APP_PATH) 2>&1 | grep -q "com.apple.security.get-task-allow"; then \
		echo "ERROR: com.apple.security.get-task-allow must not be present in Release entitlements!"; \
		exit 1; \
	fi
	@echo "Creating signed distribution zip..."
	ditto -c -k --sequesterRsrc --keepParent $(RELEASE_APP_PATH) .build/FocusBar.app.zip
	cp .build/FocusBar.app.zip FocusBar.app.zip
	@echo "Built universal release app at $(RELEASE_APP_PATH), .build/FocusBar.app.zip, and FocusBar.app.zip"

archive:
	rm -rf $(ARCHIVE_PATH)
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -archivePath $(ARCHIVE_PATH) INFOPLIST_FILE=Info-AppStore.plist CODE_SIGN_ENTITLEMENTS=FocusBar/FocusBar-AppStore.entitlements OTHER_SWIFT_FLAGS='$$(inherited) -DMAC_APP_STORE' archive

export-appstore: archive
	rm -rf $(EXPORT_PATH)
	xcodebuild -exportArchive -archivePath $(ARCHIVE_PATH) -exportOptionsPlist ExportOptions-AppStore.plist -exportPath $(EXPORT_PATH) -allowProvisioningUpdates

verify-signature:
	@if [ -d "$(RELEASE_APP_PATH)" ]; then \
		echo "=== Release App Code Signature ==="; \
		codesign --verify --deep --strict $(RELEASE_APP_PATH); \
		codesign -dvvv --deep $(RELEASE_APP_PATH); \
		echo "\n=== Entitlements ==="; \
		codesign -d --entitlements - $(RELEASE_APP_PATH); \
		if codesign -d --entitlements - $(RELEASE_APP_PATH) 2>&1 | grep -q "com.apple.security.get-task-allow"; then \
			echo "ERROR: com.apple.security.get-task-allow found in Release entitlements!"; \
			exit 1; \
		fi; \
		echo "OK: get-task-allow is absent."; \
	else \
		echo "Release app not found at $(RELEASE_APP_PATH). Run 'make release' first."; \
		exit 1; \
	fi

notarize-check:
	@echo "=== Checking Developer ID identity ==="
	@security find-identity -v -p codesigning | grep "Developer ID Application" || (echo "Missing Developer ID Application certificate" && exit 1)
	@echo "=== Checking App Store Connect API keys ==="
	@ls -1 ~/.appstoreconnect/private_keys/AuthKey_*.p8 2>/dev/null || echo "No local .p8 key found in ~/.appstoreconnect/private_keys/"
	@echo "=== Checking notarytool keychain profiles ==="
	@for p in FocusBar notarytool AC_PASSWORD; do \
		if xcrun notarytool history --keychain-profile "$$p" >/dev/null 2>&1; then \
			echo "OK: notarytool keychain profile '$$p' is configured"; \
		fi; \
	done

test:
	xcodebuild test -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS' -derivedDataPath $(DERIVED_DATA) -only-testing:FocusBarTests

# Background, non-focus-stealing UI & offscreen rendering verification
ui-test-headless:
	xcodebuild test -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS' -derivedDataPath $(DERIVED_DATA) -only-testing:FocusBarTests/HeadlessUITests

# Foreground XCUITest (WARNING: hijacks active desktop cursor, keyboard, and window focus)
ui-test:
	xcodebuild test -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS' -derivedDataPath $(DERIVED_DATA) -only-testing:FocusBarUITests

stop:
	-pkill -x FocusBar 2>/dev/null || true

clean:
	rm -rf .build
