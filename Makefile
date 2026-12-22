# Prečica: `sh napravi.sh` radi sve odavde, uključujući .pkg.
APP_NAME   := OpenShelf
ARCH       := $(shell uname -m)
BUILD_DIR  := build
APP_BUNDLE := $(BUILD_DIR)/Precica.app
SOURCES    := $(shell find Sources -name '*.swift')

# With only the Command Line Tools installed, the macOS 27 SDK's SwiftUI macros
# (e.g. @State) have no compiler plugin, so fall back to the macOS 26 SDK there.
CLT_SDK_26 := /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
USES_CLT   := $(findstring CommandLineTools,$(shell xcode-select -p))
SDK        ?= $(if $(and $(USES_CLT),$(wildcard $(CLT_SDK_26))),$(CLT_SDK_26),$(shell xcrun --show-sdk-path))

VERSION    := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)
PKG        := $(BUILD_DIR)/Precica-$(VERSION).pkg

SWIFTC = swiftc -sdk "$(SDK)" -swift-version 6 -parse-as-library -O -module-name $(APP_NAME)

DEPENDENCY_INFO := $(BUILD_DIR)/$(APP_NAME)_dependency_info.dat
LINK_RECORD     = -framework AppIntents -Xlinker -dependency_info -Xlinker $(1)

# "-" is ad-hoc: macOS then asks for permissions again after every build.
SIGN_IDENTITY ?= -

.PHONY: check build app pkg run test clean

# Types only, no binary: the quickest way to see compiler errors.
check:
	$(SWIFTC) -target $(ARCH)-apple-macosx14.0 -typecheck $(SOURCES)

build: $(BUILD_DIR)/$(APP_NAME)

$(BUILD_DIR)/$(APP_NAME): $(SOURCES)
	mkdir -p $(BUILD_DIR)
	$(SWIFTC) -target $(ARCH)-apple-macosx14.0 $(SOURCES) $(call LINK_RECORD,$(DEPENDENCY_INFO)) -o $@

app: build
	rm -rf "$(APP_BUNDLE)"
	mkdir -p "$(APP_BUNDLE)/Contents/MacOS" "$(APP_BUNDLE)/Contents/Resources"
	cp "$(BUILD_DIR)/$(APP_NAME)" "$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)"
	cp Support/Info.plist "$(APP_BUNDLE)/Contents/Info.plist"
	cp Support/AppIcon.icns LICENSE "$(APP_BUNDLE)/Contents/Resources/"
	SDK="$(SDK)" DEPENDENCY_INFO="$(DEPENDENCY_INFO)" sh scripts/appintents-metadata.sh "$(APP_BUNDLE)" "$(BUILD_DIR)/appintents" $(SOURCES)
	codesign --force --sign "$(SIGN_IDENTITY)" "$(APP_BUNDLE)"
	codesign --verify --strict "$(APP_BUNDLE)"

# Installs to /Applications. Relocation is off, or the installer would
# "update" the copy in build/ instead.
pkg: app
	rm -rf "$(BUILD_DIR)/root" "$(BUILD_DIR)/components.plist" "$(PKG)"
	mkdir -p "$(BUILD_DIR)/root"
	ditto "$(APP_BUNDLE)" "$(BUILD_DIR)/root/Precica.app"
	pkgbuild --analyze --root "$(BUILD_DIR)/root" "$(BUILD_DIR)/components.plist"
	/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$(BUILD_DIR)/components.plist"
	pkgbuild --root "$(BUILD_DIR)/root" --component-plist "$(BUILD_DIR)/components.plist" \
		--install-location /Applications --identifier local.mihajlo.precica.pkg --version "$(VERSION)" "$(PKG)"
	rm -rf "$(BUILD_DIR)/root"
	@echo "$(PKG)"

run: app
	open "$(APP_BUNDLE)"

test:
	sh scripts/test.sh

clean:
	rm -rf .build $(BUILD_DIR)
