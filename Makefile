# Copyright 2026 Seth Dillingham
# SPDX-License-Identifier: Apache-2.0

PRODUCT := rewrap-markdown
TY ?= uvx ty@1.5.0
VERSION := $(shell cat VERSION)
FILTER_NAME ?= Rewrap Markdown
FILTER_WIDTH ?= 70
RELEASE_BINARY := $(abspath .build/release/$(PRODUCT))
INSTALL_BIN_DIR ?= $(HOME)/.local/bin
INSTALLED_BINARY := $(INSTALL_BIN_DIR)/$(PRODUCT)
DIST_DIR := dist
OS := $(shell uname -s)
ARCH := $(shell uname -m)
PLATFORM := $(if $(filter Darwin,$(OS)),macos,linux)
LINUX_ARCH ?= $(if $(filter arm64,$(ARCH)),aarch64,$(ARCH))
LINUX_SDK := $(LINUX_ARCH)-swift-linux-musl
LINUX_BINARY := $(abspath .build/$(LINUX_SDK)/release/$(PRODUCT))
DIST_LINUX_BINARY := $(DIST_DIR)/$(PRODUCT)-$(VERSION)-linux-$(LINUX_ARCH)
PKG_ARCHS ?= $(shell (lipo -archs "$(RELEASE_BINARY)" 2>/dev/null || uname -m) | tr ' ' ',')
DIST_BINARY := $(DIST_DIR)/$(PRODUCT)-$(VERSION)-$(PLATFORM)-$(ARCH)
DIST_PYTHON := $(DIST_DIR)/$(PRODUCT)-$(VERSION).py
DIST_BBEDIT_SWIFT := $(DIST_DIR)/Rewrap Markdown (Swift)
DIST_BBEDIT_HARD_WRAP := $(DIST_DIR)/Markdown-Hard-Wrap-Menu-Action.applescript
DIST_GIT_COMMIT_MSG := $(DIST_DIR)/rewrap-markdown-commit-msg
PKG_IDENTIFIER ?= com.sethdillingham.rewrap-markdown
PKG_BUILD_DIR := .build/installer
PKG_COMPONENTS_DIR := $(PKG_BUILD_DIR)/components
PKG_RESOURCES_DIR := $(PKG_BUILD_DIR)/resources
PKG_ROOTS_DIR := $(PKG_BUILD_DIR)/roots
PKG_CORE_ROOT := $(PKG_ROOTS_DIR)/core
PKG_HARD_WRAP_ROOT := $(PKG_ROOTS_DIR)/hard-wrap
PKG_TEXT_FILTER_ROOT := $(PKG_ROOTS_DIR)/text-filter
PKG_COMMAND_LINE_ROOT := $(PKG_ROOTS_DIR)/command-line
PKG_HARD_WRAP_SCRIPTS := $(PKG_BUILD_DIR)/scripts/hard-wrap
PKG_TEXT_FILTER_SCRIPTS := $(PKG_BUILD_DIR)/scripts/text-filter
PKG_SHARED_DIR := Library/Application Support/Rewrap Markdown
PKG_TEXT_FILTER_PACKAGE := $(PKG_TEXT_FILTER_ROOT)/$(PKG_SHARED_DIR)/Components/Text Filter/Rewrap Markdown.bbpackage-template
PKG_TEXT_FILTER_COMPONENTS := $(PKG_BUILD_DIR)/text-filter-components.plist
PKG_DISTRIBUTION := $(PKG_BUILD_DIR)/Distribution.xml
DIST_INSTALLER := $(DIST_DIR)/$(PRODUCT)-$(VERSION)-unsigned.pkg
HARD_WRAP_SCRIPT_NAME := Text•Hard Wrap….scpt
HARD_WRAP_IMMEDIATE_SCRIPT_NAME := Text•Hard Wrap.scpt
HARD_WRAP_DIALOG_SOURCE := Distribution/BBEdit/HardWrapDialog
HARD_WRAP_DIALOG_ARCHS ?= $(ARCH)
HARD_WRAP_DIALOG_BUILD := .build/bbedit-hard-wrap
PKG_HARD_WRAP_COMPONENT := $(PKG_HARD_WRAP_ROOT)/$(PKG_SHARED_DIR)/Components/Hard Wrap
BBEDIT_FILTERS_DIR ?= $(shell osascript \
	-e 'tell application "BBEdit" to set allFolders to support folders' \
	-e 'set targetFolder to (|text filters| of allFolders)' \
	-e 'return POSIX path of targetFolder' 2>/dev/null)
BBEDIT_MENU_SCRIPTS_DIR ?= $(shell osascript \
	-e 'tell application "BBEdit" to set allFolders to support folders' \
	-e 'set targetFolder to (|menu scripts| of allFolders)' \
	-e 'return POSIX path of targetFolder' 2>/dev/null)
INSTALLED_FILTER = $(BBEDIT_FILTERS_DIR)/$(FILTER_NAME)
INSTALLED_HARD_WRAP = $(patsubst %/,%,$(BBEDIT_MENU_SCRIPTS_DIR))/$(HARD_WRAP_SCRIPT_NAME)
INSTALLED_HARD_WRAP_IMMEDIATE = $(patsubst %/,%,$(BBEDIT_MENU_SCRIPTS_DIR))/$(HARD_WRAP_IMMEDIATE_SCRIPT_NAME)
INSTALLED_HARD_WRAP_DIALOG = $(patsubst %/,%,$(BBEDIT_MENU_SCRIPTS_DIR))/../Rewrap Markdown/Hard Wrap Dialog

.PHONY: require-macos hard-wrap-dialog dist-cli dist-macos release-linux dist-linux test-smoke typecheck build release test test-executable dist pkg-unsigned package-unsigned install-cli install install-hard-wrap install-all uninstall-cli uninstall uninstall-hard-wrap uninstall-all clean print-bbedit-filters-dir

build: typecheck

typecheck:
	$(TY) check --python-version 3.10 --error-on-warning Reference

# SwiftPM 5.8 asks for an Xcode platform path missing from the standalone
# Command Line Tools. Build the two package targets directly in that case.
ifeq ($(OS),Darwin)
ifeq ($(shell xcode-select -p 2>/dev/null),/Library/Developer/CommandLineTools)
CLT_SWIFT_58 := $(shell xcrun swiftc --version | grep -c 'Swift version 5\.8[. ]')
endif
endif

ifeq ($(CLT_SWIFT_58),1)
CLT_BUILD = .build/clt58/$(if $(filter release,$@),release,debug)
CLT_SWIFTC = xcrun swiftc -target $(ARCH)-apple-macosx12.0 -module-cache-path .build/clt58/cache
RELEASE_BINARY := $(abspath .build/clt58/release/$(PRODUCT))

build: CLT_FLAGS := -Onone -g -D DEBUG
release: CLT_FLAGS := -O
build release:
	mkdir -p "$(CLT_BUILD)"
	$(CLT_SWIFTC) $(CLT_FLAGS) -emit-module -emit-library -static -module-name RewrapMarkdownCore \
		Sources/RewrapMarkdownCore/*.swift -o "$(CLT_BUILD)/libRewrapMarkdownCore.a"
	$(CLT_SWIFTC) $(CLT_FLAGS) -I "$(CLT_BUILD)" Sources/rewrap-markdown/*.swift \
		"$(CLT_BUILD)/libRewrapMarkdownCore.a" -o "$(CLT_BUILD)/$(PRODUCT)"
else
build:
	swift build

release:
	swift build -c release
endif

test:
	swift test

test-executable: release
	REWRAP_MARKDOWN_EXECUTABLE="$(RELEASE_BINARY)" swift test

# Portable native build, scripts, and CLI installation work on macOS and Linux.
dist: dist-cli $(if $(filter Darwin,$(OS)),dist-macos)

dist-cli: test-executable
	mkdir -p "$(DIST_DIR)"
	cp "$(RELEASE_BINARY)" "$(DIST_BINARY)"
	cp Reference/rewrap_markdown.py "$(DIST_PYTHON)"
	cp "Distribution/Git/commit-msg" "$(DIST_GIT_COMMIT_MSG)"
	chmod +x "$(DIST_BINARY)" "$(DIST_PYTHON)" "$(DIST_GIT_COMMIT_MSG)"

# Requires the matching official Swift toolchain and Static Linux SDK.
release-linux:
	@case "$(LINUX_ARCH)" in x86_64|aarch64) ;; *) echo "LINUX_ARCH must be x86_64 or aarch64" >&2; exit 1;; esac
	swift build -c release --swift-sdk "$(LINUX_SDK)"

dist-linux: release-linux
	mkdir -p "$(DIST_DIR)"
	cp "$(LINUX_BINARY)" "$(DIST_LINUX_BINARY)"
	chmod +x "$(DIST_LINUX_BINARY)"
	cd "$(DIST_DIR)" && shasum -a 256 "$(notdir $(DIST_LINUX_BINARY))" > "$(notdir $(DIST_LINUX_BINARY)).sha256"

test-smoke: release
	python3 scripts/smoke.py "$(RELEASE_BINARY)"
	python3 scripts/smoke.py python3 Reference/rewrap_markdown.py

require-macos:
	@test "$(OS)" = Darwin || { echo "This target requires macOS (installer/BBEdit integration). Use install-cli or dist-cli on Linux." >&2; exit 1; }

dist-macos: require-macos dist-cli
	cp "Distribution/BBEdit/Rewrap Markdown (Swift)" "$(DIST_BBEDIT_SWIFT)"
	cp "Distribution/BBEdit/Markdown Hard Wrap Menu Action.applescript" "$(DIST_BBEDIT_HARD_WRAP)"
	chmod +x "$(DIST_BBEDIT_SWIFT)"

hard-wrap-dialog: require-macos
	mkdir -p "$(HARD_WRAP_DIALOG_BUILD)"
	@set -e; set --; \
	for arch in $(HARD_WRAP_DIALOG_ARCHS); do \
		output="$(HARD_WRAP_DIALOG_BUILD)/HardWrapDialog-$$arch"; \
		xcrun swiftc -target "$$arch-apple-macosx12.0" \
			-module-cache-path "$(HARD_WRAP_DIALOG_BUILD)/module-cache" \
			"$(HARD_WRAP_DIALOG_SOURCE)/main.swift" -o "$$output"; \
		set -- "$$@" "$$output"; \
	done; \
	if [ "$$#" -eq 1 ]; then \
		mv "$$1" "$(HARD_WRAP_DIALOG_BUILD)/HardWrapDialog"; \
	else \
		xcrun lipo -create "$$@" -output "$(HARD_WRAP_DIALOG_BUILD)/HardWrapDialog"; \
	fi

pkg-unsigned: require-macos test-executable package-unsigned

package-unsigned: override HARD_WRAP_DIALOG_ARCHS := x86_64 arm64
package-unsigned: require-macos hard-wrap-dialog
	rm -rf "$(PKG_BUILD_DIR)"
	mkdir -p "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)"
	mkdir -p "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)/Components/Installer"
	mkdir -p "$(PKG_HARD_WRAP_COMPONENT)"
	mkdir -p "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Text Filters"
	mkdir -p "$(PKG_COMMAND_LINE_ROOT)/usr/local/bin"
	mkdir -p "$(PKG_COMMAND_LINE_ROOT)/$(PKG_SHARED_DIR)/Components/Command Line"
	mkdir -p "$(PKG_HARD_WRAP_SCRIPTS)" "$(PKG_TEXT_FILTER_SCRIPTS)" "$(PKG_COMPONENTS_DIR)" "$(PKG_RESOURCES_DIR)"
	cp "$(RELEASE_BINARY)" "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)/rewrap-markdown"
	chmod +x "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)/rewrap-markdown"
	cp LICENSE NOTICE "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)/"
	awk -f Packaging/pkg/unwrap-license.awk LICENSE > "$(PKG_RESOURCES_DIR)/LICENSE.txt"
	cp "Packaging/pkg/uninstall-rewrap-markdown" "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)/uninstall-rewrap-markdown"
	cp "Packaging/pkg/resolve-user.sh" "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)/Components/Installer/resolve-user.sh"
	chmod +x "$(PKG_CORE_ROOT)/$(PKG_SHARED_DIR)/uninstall-rewrap-markdown"
	osacompile -o "$(PKG_HARD_WRAP_COMPONENT)/$(HARD_WRAP_SCRIPT_NAME)" "Distribution/BBEdit/Markdown Hard Wrap Menu Action.applescript"
	install -m 0755 "$(HARD_WRAP_DIALOG_BUILD)/HardWrapDialog" "$(PKG_HARD_WRAP_COMPONENT)/HardWrapDialog"
	cp "Distribution/BBEdit/Rewrap Markdown (Swift)" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Text Filters/Rewrap Markdown"
	chmod +x "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Text Filters/Rewrap Markdown"
	plutil -create xml1 "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	plutil -insert DisplayName -string "Rewrap Markdown" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	plutil -insert PackageIdentifier -string "$(PKG_IDENTIFIER).bbedit" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	plutil -insert PackageVersion -string "$(VERSION)" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	plutil -insert PackageVersionDisplayString -string "$(VERSION)" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	plutil -insert CFBundleIdentifier -string "$(PKG_IDENTIFIER).bbedit" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	plutil -insert CFBundleVersion -string "$(VERSION)" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	plutil -insert CFBundleShortVersionString -string "$(VERSION)" "$(PKG_TEXT_FILTER_PACKAGE)/Contents/Info.plist"
	ln -s "/Library/Application Support/Rewrap Markdown/rewrap-markdown" "$(PKG_COMMAND_LINE_ROOT)/usr/local/bin/rewrap-markdown"
	touch "$(PKG_COMMAND_LINE_ROOT)/$(PKG_SHARED_DIR)/Components/Command Line/installed"
	cp "Packaging/pkg/resolve-user.sh" "$(PKG_HARD_WRAP_SCRIPTS)/resolve-user.sh"
	cp "Packaging/pkg/postinstall-hard-wrap" "$(PKG_HARD_WRAP_SCRIPTS)/postinstall"
	cp "Packaging/pkg/resolve-user.sh" "$(PKG_TEXT_FILTER_SCRIPTS)/resolve-user.sh"
	cp "Packaging/pkg/postinstall-text-filter" "$(PKG_TEXT_FILTER_SCRIPTS)/postinstall"
	chmod +x "$(PKG_HARD_WRAP_SCRIPTS)/postinstall" "$(PKG_TEXT_FILTER_SCRIPTS)/postinstall"
	pkgbuild --root "$(PKG_CORE_ROOT)" --install-location / --identifier "$(PKG_IDENTIFIER).core" --version "$(VERSION)" "$(PKG_COMPONENTS_DIR)/core.pkg"
	pkgbuild --root "$(PKG_HARD_WRAP_ROOT)" --scripts "$(PKG_HARD_WRAP_SCRIPTS)" --install-location / --identifier "$(PKG_IDENTIFIER).hard-wrap" --version "$(VERSION)" "$(PKG_COMPONENTS_DIR)/hard-wrap.pkg"
	pkgbuild --analyze --root "$(PKG_TEXT_FILTER_ROOT)" "$(PKG_TEXT_FILTER_COMPONENTS)"
	plutil -insert 0.BundleIsRelocatable -bool false "$(PKG_TEXT_FILTER_COMPONENTS)"
	pkgbuild --root "$(PKG_TEXT_FILTER_ROOT)" --component-plist "$(PKG_TEXT_FILTER_COMPONENTS)" --scripts "$(PKG_TEXT_FILTER_SCRIPTS)" --install-location / --identifier "$(PKG_IDENTIFIER).text-filter" --version "$(VERSION)" "$(PKG_COMPONENTS_DIR)/text-filter.pkg"
	pkgbuild --root "$(PKG_COMMAND_LINE_ROOT)" --install-location / --identifier "$(PKG_IDENTIFIER).command-line" --version "$(VERSION)" "$(PKG_COMPONENTS_DIR)/command-line.pkg"
	sed -e 's/@VERSION@/$(VERSION)/g' -e 's/@ARCH@/$(PKG_ARCHS)/g' "Packaging/pkg/Distribution.xml" > "$(PKG_DISTRIBUTION)"
	mkdir -p "$(DIST_DIR)"
	rm -f "$(DIST_INSTALLER)"
	productbuild --distribution "$(PKG_DISTRIBUTION)" --resources "$(PKG_RESOURCES_DIR)" --package-path "$(PKG_COMPONENTS_DIR)" "$(DIST_INSTALLER)"
	@echo "Created unsigned installer: $(DIST_INSTALLER)"

install-cli: release
	mkdir -p "$(INSTALL_BIN_DIR)"
	cp "$(RELEASE_BINARY)" "$(INSTALLED_BINARY)"
	chmod +x "$(INSTALLED_BINARY)"
	@echo "Installed rewrap-markdown executable: $(INSTALLED_BINARY)"

install: require-macos install-cli
	@if [ -z "$(BBEDIT_FILTERS_DIR)" ]; then \
		echo "Could not determine BBEdit's Text Filters folder."; \
		echo "Set BBEDIT_FILTERS_DIR=/path/to/Text Filters and run make install again."; \
		exit 1; \
	fi
	mkdir -p "$(BBEDIT_FILTERS_DIR)"
	@{ \
		printf '%s\n' '#!/bin/sh'; \
		printf '%s\n' '# Generated by rewrap-markdown make install.'; \
		printf '%s\n' '# Edit this value to use a different BBEdit wrapping width, such as 80 or 120.'; \
		printf '%s\n' 'WRAP_WIDTH=$(FILTER_WIDTH)'; \
		printf '%s\n' 'if [ "$$#" -eq 0 ]; then'; \
		printf '%s\n' '	exec "$(INSTALLED_BINARY)" --width-unit=utf16 "$$WRAP_WIDTH"'; \
		printf '%s\n' 'else'; \
		printf '%s\n' '	exec "$(INSTALLED_BINARY)" --width-unit=utf16 "$$@"'; \
		printf '%s\n' 'fi'; \
	} > "$(INSTALLED_FILTER)"
	chmod +x "$(INSTALLED_FILTER)"
	@echo "Installed BBEdit text filter: $(INSTALLED_FILTER)"

ifeq ($(filter install-all install-hard-wrap,$(MAKECMDGOALS)),)
	@echo "The Hard Wrap dialog is separate. Run make install-hard-wrap to add it, or make install-all for everything."
endif

install-hard-wrap: require-macos hard-wrap-dialog install-cli
	@if [ -z "$(BBEDIT_MENU_SCRIPTS_DIR)" ]; then \
		echo "Could not determine BBEdit's Menu Scripts folder."; \
		echo "Set BBEDIT_MENU_SCRIPTS_DIR=/path/to/Menu Scripts and run make install-hard-wrap again."; \
		exit 1; \
	fi
	mkdir -p "$(BBEDIT_MENU_SCRIPTS_DIR)"
	mkdir -p "$(INSTALLED_HARD_WRAP_DIALOG)"
	install -m 0755 "$(HARD_WRAP_DIALOG_BUILD)/HardWrapDialog" "$(INSTALLED_HARD_WRAP_DIALOG)/HardWrapDialog"
	rm -f "$(INSTALLED_HARD_WRAP_DIALOG)/HardWrapDialog.nib"
	osacompile -o "$(INSTALLED_HARD_WRAP)" "Distribution/BBEdit/Markdown Hard Wrap Menu Action.applescript"
	ln -sfn "$(HARD_WRAP_SCRIPT_NAME)" "$(INSTALLED_HARD_WRAP_IMMEDIATE)"
	@echo "Installed BBEdit Hard Wrap menu actions:"
	@printf '  %s\n' "$(INSTALLED_HARD_WRAP)" "$(INSTALLED_HARD_WRAP_IMMEDIATE)"

install-all: require-macos install install-hard-wrap

uninstall-cli:
	rm -f "$(INSTALLED_BINARY)"
	@echo "Removed rewrap-markdown executable: $(INSTALLED_BINARY)"

uninstall: require-macos
	@if [ -z "$(BBEDIT_FILTERS_DIR)" ]; then \
		echo "Could not determine BBEdit's Text Filters folder."; \
		echo "Set BBEDIT_FILTERS_DIR=/path/to/Text Filters and run make uninstall again."; \
		exit 1; \
	fi
	rm -f "$(INSTALLED_FILTER)"
	@echo "Removed BBEdit text filter: $(INSTALLED_FILTER)"

uninstall-hard-wrap: require-macos
	@if [ -z "$(BBEDIT_MENU_SCRIPTS_DIR)" ]; then \
		echo "Could not determine BBEdit's Menu Scripts folder."; \
		echo "Set BBEDIT_MENU_SCRIPTS_DIR=/path/to/Menu Scripts and run make uninstall-hard-wrap again."; \
		exit 1; \
	fi
	rm -f "$(INSTALLED_HARD_WRAP)" "$(INSTALLED_HARD_WRAP_IMMEDIATE)"
	rm -f "$(INSTALLED_HARD_WRAP_DIALOG)/HardWrapDialog" "$(INSTALLED_HARD_WRAP_DIALOG)/HardWrapDialog.nib"
	@echo "Removed BBEdit Hard Wrap menu actions."

uninstall-all: require-macos uninstall uninstall-hard-wrap uninstall-cli

clean:
ifeq ($(CLT_SWIFT_58),1)
	rm -rf .build/clt58 .build/bbedit-hard-wrap
else
	swift package clean
endif

print-bbedit-filters-dir: require-macos
	@if [ -z "$(BBEDIT_FILTERS_DIR)" ]; then \
		echo "Could not determine BBEdit's Text Filters folder."; \
		exit 1; \
	fi
	@printf '%s\n' "$(BBEDIT_FILTERS_DIR)"
