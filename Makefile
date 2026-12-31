.PHONY: all install deps release debug package package-all package-one archive archive-all archive-one settings-ui

all: release
install: install-release

ifdef DEV_ID
ifdef RIMEFLOW_SIGN_IDENTITY
$(error DEV_ID and RIMEFLOW_SIGN_IDENTITY are mutually exclusive)
endif
endif

ifdef RIMEFLOW_SIGN_KEYCHAIN
ifndef RIMEFLOW_SIGN_IDENTITY
$(error RIMEFLOW_SIGN_KEYCHAIN requires RIMEFLOW_SIGN_IDENTITY)
endif
endif

RIMEFLOW_BUILD ?= 0
ifeq ($(RIMEFLOW_BUILD),1)
ifeq ($(RIMEFLOW_ALLOW_UNSIGNED),1)
ifdef RIMEFLOW_SIGN_IDENTITY
$(error RIMEFLOW_ALLOW_UNSIGNED=1 and RIMEFLOW_SIGN_IDENTITY are mutually exclusive)
endif
else ifndef DEV_ID
ifndef RIMEFLOW_SIGN_IDENTITY
$(error RIMEFLOW_BUILD=1 requires RIMEFLOW_SIGN_IDENTITY (or DEV_ID); set RIMEFLOW_ALLOW_UNSIGNED=1 only for explicit unsigned development builds)
endif
endif
APP_NAME := RimeFlow
APP_BUNDLE_ID := io.github.tianwening.inputmethod.RimeFlow
APP_DISPLAY_NAME := RimeFlow
APP_INFO_PLIST := resources/Info-RimeFlow.plist
APP_ICON_NAME :=
EXCLUDED_SOURCE_FILE_NAMES := resources/InfoPlist.xcstrings Rime.icon rime.pdf
RIMEFLOW_ARCHS ?= arm64 x86_64
MACOS_ARCH ?= $(shell uname -m)
unexpected_rimflow_archs := $(filter-out arm64 x86_64,$(RIMEFLOW_ARCHS))
ifneq ($(strip $(unexpected_rimflow_archs)),)
$(error RIMEFLOW_ARCHS must contain only arm64 and x86_64)
endif
ifeq ($(strip $(MACOS_ARCH)),)
$(error MACOS_ARCH must be arm64 or x86_64)
endif
ifeq ($(filter $(MACOS_ARCH),arm64 x86_64),)
$(error MACOS_ARCH must be arm64 or x86_64)
endif
else
APP_NAME := Squirrel
APP_BUNDLE_ID := im.rime.inputmethod.Squirrel
APP_DISPLAY_NAME := Squirrel Input Method
APP_INFO_PLIST := resources/Info.plist
APP_ICON_NAME := Rime
EXCLUDED_SOURCE_FILE_NAMES := resources/rimeflow/InfoPlist.xcstrings rimeflow.pdf RimeFlow.icns
endif

RIMEFLOW_APP_NAME := $(APP_NAME)
RIMEFLOW_BUNDLE_ID := $(APP_BUNDLE_ID)
RIMEFLOW_MACOS_ARCH :=
ifeq ($(RIMEFLOW_BUILD),1)
RIMEFLOW_MACOS_ARCH := $(MACOS_ARCH)
endif
export RIMEFLOW_BUILD
export RIMEFLOW_APP_NAME
export RIMEFLOW_BUNDLE_ID
export RIMEFLOW_MACOS_ARCH

RIME_BIN_DIR = librime/dist/bin
RIME_LIB_DIR = librime/dist/lib
ifeq ($(RIMEFLOW_BUILD),1)
DERIVED_DATA_PATH ?= build/$(MACOS_ARCH)
PACKAGE = package/$(APP_NAME)-$(MACOS_ARCH).pkg
else
DERIVED_DATA_PATH ?= build
PACKAGE = package/$(APP_NAME).pkg
endif
APP_BUNDLE_PATH = $(DERIVED_DATA_PATH)/Build/Products/Release/$(APP_NAME).app
.PHONY: $(PACKAGE)

RIME_LIBRARY_FILE_NAME = librime.1.dylib
RIME_LIBRARY = lib/$(RIME_LIBRARY_FILE_NAME)

RIME_DEPS = librime/lib/libmarisa.a \
	librime/lib/libleveldb.a \
	librime/lib/libopencc.a \
	librime/lib/libyaml-cpp.a
PLUM_DATA = bin/rime-install \
	data/plum/default.yaml \
	data/plum/symbols.yaml \
	data/plum/essay.txt
OPENCC_DATA = data/opencc/TSCharacters.ocd2 \
	data/opencc/TSPhrases.ocd2 \
	data/opencc/t2s.json
SPARKLE_FRAMEWORK = Frameworks/Sparkle.framework
DEPS_CHECK = $(RIME_LIBRARY) $(PLUM_DATA) $(OPENCC_DATA) $(SPARKLE_FRAMEWORK)

OPENCC_DATA_OUTPUT = librime/share/opencc/*.*
PLUM_DATA_OUTPUT = plum/output/*.*
PLUM_OPENCC_OUTPUT = plum/output/opencc/*.*
RIME_PACKAGE_INSTALLER = plum/rime-install

INSTALL_NAME_TOOL = $(shell xcrun -find install_name_tool)
INSTALL_NAME_TOOL_ARGS = -add_rpath @loader_path/../Frameworks

.PHONY: librime copy-rime-binaries

$(RIME_LIBRARY):
	$(MAKE) librime

$(RIME_DEPS):
	$(MAKE) -C librime deps

librime: $(RIME_DEPS)
	$(MAKE) -C librime release install
	$(MAKE) copy-rime-binaries

copy-rime-binaries:
	cp -L $(RIME_LIB_DIR)/$(RIME_LIBRARY_FILE_NAME) lib/
	cp -pR $(RIME_LIB_DIR)/rime-plugins lib/
	cp $(RIME_BIN_DIR)/rime_deployer bin/
	cp $(RIME_BIN_DIR)/rime_dict_manager bin/
	$(INSTALL_NAME_TOOL) $(INSTALL_NAME_TOOL_ARGS) bin/rime_deployer
	$(INSTALL_NAME_TOOL) $(INSTALL_NAME_TOOL_ARGS) bin/rime_dict_manager

.PHONY: data plum-data opencc-data copy-plum-data copy-opencc-data

data: plum-data opencc-data

$(PLUM_DATA):
	$(MAKE) plum-data

$(OPENCC_DATA):
	$(MAKE) opencc-data

plum-data:
	$(MAKE) -C plum
ifdef PLUM_TAG
	rime_dir=plum/output bash plum/rime-install $(PLUM_TAG)
endif
	$(MAKE) copy-plum-data

opencc-data:
	$(MAKE) -C librime deps/opencc
	$(MAKE) copy-opencc-data

copy-plum-data:
	mkdir -p data/plum
	cp $(PLUM_DATA_OUTPUT) data/plum/
	cp $(RIME_PACKAGE_INSTALLER) bin/

copy-opencc-data:
	mkdir -p data/opencc
	cp $(OPENCC_DATA_OUTPUT) data/opencc/
	cp $(PLUM_OPENCC_OUTPUT) data/opencc/ > /dev/null 2>&1 || true

deps: librime data

ifeq ($(RIMEFLOW_BUILD),1)
BUILD_ARCHS := $(MACOS_ARCH)
else
BUILD_ARCHS := $(ARCHS)
endif
ifneq ($(strip $(BUILD_ARCHS)),)
BUILD_SETTINGS += ARCHS="$(BUILD_ARCHS)"
BUILD_SETTINGS += ONLY_ACTIVE_ARCH=NO
_=$() $()
export CMAKE_OSX_ARCHITECTURES = $(subst $(_),;,$(BUILD_ARCHS))
endif

BUILD_SETTINGS += PRODUCT_NAME="$(APP_NAME)"
BUILD_SETTINGS += PRODUCT_BUNDLE_IDENTIFIER="$(APP_BUNDLE_ID)"
BUILD_SETTINGS += PRODUCT_MODULE_NAME=Squirrel
BUILD_SETTINGS += INFOPLIST_FILE="$(APP_INFO_PLIST)"
BUILD_SETTINGS += INFOPLIST_KEY_CFBundleDisplayName="$(APP_DISPLAY_NAME)"
BUILD_SETTINGS += EXCLUDED_SOURCE_FILE_NAMES="$(EXCLUDED_SOURCE_FILE_NAMES)"
BUILD_SETTINGS += ASSETCATALOG_COMPILER_APPICON_NAME="$(APP_ICON_NAME)"

MACOSX_DEPLOYMENT_TARGET ?= 13.0
ifdef MACOSX_DEPLOYMENT_TARGET
BUILD_SETTINGS += MACOSX_DEPLOYMENT_TARGET="$(MACOSX_DEPLOYMENT_TARGET)"
endif

BUILD_SETTINGS += COMPILER_INDEX_STORE_ENABLE=YES

ifeq ($(RIMEFLOW_BUILD),1)
ifneq ($(strip $(RIMEFLOW_RIME_ICE_DIR)),)
else
$(error RIMEFLOW_BUILD=1 requires RIMEFLOW_RIME_ICE_DIR; prepare it with scripts/prepare-rime-ice.mjs or build through scripts/build-client.sh macos)
endif
ifneq ($(wildcard $(RIMEFLOW_RIME_ICE_DIR)/rime_ice.schema.yaml),)
else
$(error RIMEFLOW_RIME_ICE_DIR does not contain rime_ice.schema.yaml: $(RIMEFLOW_RIME_ICE_DIR))
endif
endif
ifneq ($(strip $(RIMEFLOW_RIME_ICE_DIR)),)
BUILD_SETTINGS += ENABLE_USER_SCRIPT_SANDBOXING=NO
endif
ifeq ($(RIMEFLOW_BUILD),1)
release: settings-ui
debug: settings-ui

settings-ui:
	node "$(CURDIR)/../../packages/settings-ui/scripts/build.mjs"
	node "$(CURDIR)/../../packages/settings-ui/scripts/verify.mjs"
	node "$(CURDIR)/../../packages/settings-ui/scripts/verify-lock.mjs" "$(CURDIR)/RimeFlowSettingsUI.lock.json"
endif
ifeq ($(RIMEFLOW_BUILD),1)
BUILD_SETTINGS += RIMEFLOW_SU_FEED_URL="https://github.com/tianwening/rimeflow/releases/latest/download/appcast-$(MACOS_ARCH).xml"
endif

release: $(DEPS_CHECK)
	mkdir -p $(DERIVED_DATA_PATH)
	bash package/add_data_files
	xcodebuild -project Squirrel.xcodeproj -configuration Release -scheme Squirrel -derivedDataPath $(DERIVED_DATA_PATH) $(BUILD_SETTINGS) build

debug: $(DEPS_CHECK)
	mkdir -p $(DERIVED_DATA_PATH)
	bash package/add_data_files
	xcodebuild -project Squirrel.xcodeproj -configuration Debug -scheme Squirrel -derivedDataPath $(DERIVED_DATA_PATH)  $(BUILD_SETTINGS) build

.PHONY: sparkle copy-sparkle-framework

$(SPARKLE_FRAMEWORK):
	git submodule update --init --recursive Sparkle
	$(MAKE) sparkle

sparkle:
	xcodebuild -project Sparkle/Sparkle.xcodeproj -configuration Release $(BUILD_SETTINGS) build
	$(MAKE) copy-sparkle-framework

package/generate_keys:
	xcodebuild -project Sparkle/Sparkle.xcodeproj -scheme generate_keys -configuration Release -derivedDataPath Sparkle/build $(BUILD_SETTINGS) build
	cp Sparkle/build/Build/Products/Release/generate_keys package/

package/sign_update:
	xcodebuild -project Sparkle/Sparkle.xcodeproj -scheme sign_update -configuration Release -derivedDataPath Sparkle/build ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=$(MACOSX_DEPLOYMENT_TARGET) build
	cp Sparkle/build/Build/Products/Release/sign_update package/

copy-sparkle-framework:
	mkdir -p Frameworks
	cp -RP Sparkle/build/Release/Sparkle.framework Frameworks/

clean-sparkle:
	rm -rf Frameworks/* > /dev/null 2>&1 || true
	rm -rf Sparkle/build > /dev/null 2>&1 || true

$(PACKAGE):
ifeq ($(RIMEFLOW_BUILD),1)
	bash package/thin_app "$(APP_BUNDLE_PATH)" "$(MACOS_ARCH)"
endif
ifdef DEV_ID
	bash package/sign_app "$(DEV_ID)" "$(DERIVED_DATA_PATH)"
else ifdef RIMEFLOW_SIGN_IDENTITY
	bash package/sign_app_self_signed "$(RIMEFLOW_SIGN_IDENTITY)" "$(DERIVED_DATA_PATH)" "$(RIMEFLOW_SIGN_KEYCHAIN)"
else ifeq ($(RIMEFLOW_BUILD),1)
ifeq ($(RIMEFLOW_ALLOW_UNSIGNED),1)
	@echo "Warning: building an explicitly unsigned RimeFlow package (RIMEFLOW_ALLOW_UNSIGNED=1)." >&2
	codesign --force --deep --sign - "$(APP_BUNDLE_PATH)"
else
	@echo "error: refusing to package RimeFlow without a signing identity" >&2; exit 1
endif
endif
	bash package/make_package "$(DERIVED_DATA_PATH)" "$(notdir $(PACKAGE))"
ifdef DEV_ID
	productsign --sign "Developer ID Installer: $(DEV_ID)" "$(PACKAGE)" package/$(APP_NAME)-signed.pkg
	rm "$(PACKAGE)"
	mv package/$(APP_NAME)-signed.pkg "$(PACKAGE)"
	xcrun notarytool submit "$(PACKAGE)" --keychain-profile "$(DEV_ID)" --wait
	xcrun stapler staple "$(PACKAGE)"
endif

ifeq ($(RIMEFLOW_BUILD),1)
package: package-all

package-all:
	@set -e; for arch in $(RIMEFLOW_ARCHS); do \
		echo "Building RimeFlow package for $$arch..."; \
		$(MAKE) MACOS_ARCH=$$arch DERIVED_DATA_PATH=build/$$arch package-one; \
	done

package-one: release $(PACKAGE)

archive: archive-all

archive-all:
	@set -e; for arch in $(RIMEFLOW_ARCHS); do \
		echo "Building RimeFlow archive for $$arch..."; \
		$(MAKE) MACOS_ARCH=$$arch DERIVED_DATA_PATH=build/$$arch archive-one; \
	done

archive-one: package-one package/sign_update
	bash package/make_archive
else
package: release $(PACKAGE)

archive: package package/sign_update
	bash package/make_archive

package-all: package
package-one: package
archive-all: archive
archive-one: archive
endif

DSTROOT = /Library/Input Methods
SQUIRREL_APP_ROOT = $(DSTROOT)/$(APP_NAME).app

.PHONY: permission-check install-debug install-release

permission-check:
	[ -w "$(DSTROOT)" ] && [ -w "$(SQUIRREL_APP_ROOT)" ] || sudo chown -R ${USER} "$(DSTROOT)"

install-debug: debug permission-check
	rm -rf "$(SQUIRREL_APP_ROOT)"
	cp -R $(DERIVED_DATA_PATH)/Build/Products/Debug/$(APP_NAME).app "$(DSTROOT)"
	DSTROOT="$(DSTROOT)" RIME_NO_PREBUILD=1 bash scripts/postinstall

install-release: release permission-check
	rm -rf "$(SQUIRREL_APP_ROOT)"
	cp -R $(DERIVED_DATA_PATH)/Build/Products/Release/$(APP_NAME).app "$(DSTROOT)"
	DSTROOT="$(DSTROOT)" bash scripts/postinstall

.PHONY: clean clean-deps

clean:
	rm -rf build > /dev/null 2>&1 || true
	rm build.log > /dev/null 2>&1 || true
	rm bin/* > /dev/null 2>&1 || true
	rm lib/* > /dev/null 2>&1 || true
	rm lib/rime-plugins/* > /dev/null 2>&1 || true
	rm data/plum/* > /dev/null 2>&1 || true
	rm data/opencc/* > /dev/null 2>&1 || true

clean-package:
	rm -rf package/*appcast.xml > /dev/null 2>&1 || true
	rm -rf package/*.pkg > /dev/null 2>&1 || true
	rm -rf package/sign_update > /dev/null 2>&1 || true

clean-deps:
	$(MAKE) -C plum clean
	$(MAKE) -C librime clean
	rm -rf librime/dist > /dev/null 2>&1 || true
	$(MAKE) clean-sparkle
