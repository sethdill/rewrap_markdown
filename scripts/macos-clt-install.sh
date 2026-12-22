#!/bin/sh
# Copyright 2026 Seth Dillingham
# SPDX-License-Identifier: Apache-2.0
set -eu

cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
unset SDKROOT TOOLCHAINS
[ "$(xcode-select -p)" = "$DEVELOPER_DIR" ]
[ "$(xcrun -f swiftc)" = "$DEVELOPER_DIR/usr/bin/swiftc" ]
if xcrun -f ibtool >/dev/null 2>&1; then
    echo "Expected standalone Command Line Tools without ibtool" >&2
    exit 1
fi
swift --version

work=$(mktemp -d "${TMPDIR:-/tmp}/rewrap-clt.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cp -R Makefile Package.swift VERSION Sources Tests Distribution "$work/"
cd "$work"
export INSTALL_BIN_DIR="$work/bin"
export BBEDIT_MENU_SCRIPTS_DIR="$work/BBEdit/Menu Scripts"
export BBEDIT_FILTERS_DIR="$work/BBEdit/Text Filters"
dialog="$work/BBEdit/Rewrap Markdown/Hard Wrap Dialog/HardWrapDialog"
menu="$BBEDIT_MENU_SCRIPTS_DIR/Text•Hard Wrap….scpt"
immediate="$BBEDIT_MENU_SCRIPTS_DIR/Text•Hard Wrap.scpt"
filter="$BBEDIT_FILTERS_DIR/Rewrap Markdown"
cli="$INSTALL_BIN_DIR/rewrap-markdown"

check_install() {
    [ "$("$cli" --version)" = "rewrap-markdown $(cat VERSION)" ]
    [ -s "$menu" ]
    [ -L "$immediate" ]
    [ "$immediate" -ef "$menu" ]
    [ -x "$dialog" ]
    [ ! -e "$dialog.nib" ]
    [ "$(lipo -archs "$dialog")" = "$(uname -m)" ]
}

mkdir -p "$(dirname "$dialog")"
touch "$dialog.nib"
make install-hard-wrap
check_install
[ ! -e "$filter" ]
make uninstall-all
[ ! -e "$dialog" ]
[ ! -e "$cli" ]
make install-all
check_install
[ "$(printf 'one two three\n' | "$filter" 7)" = "$(printf 'one two\nthree')" ]
echo "Verified both source installs with Command Line Tools on $(uname -m)"
