#!/bin/sh
set -eu

PLUGIN_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
MAIN_MODULE="$PLUGIN_DIR/Koha/Plugin/Ar/Bibliotech/VisualLabelEditor.pm"
JAVASCRIPT="$PLUGIN_DIR/Koha/Plugin/Ar/Bibliotech/VisualLabelEditor/static/editor.js"

cd "$PLUGIN_DIR"

sh -n scripts/build-kpz.sh
node --check "$JAVASCRIPT"
prove -v t

VERSION=$(perl -ne 'if (/^our \$VERSION = '\''([^'\'']+)'\'';/) { print $1; exit }' "$MAIN_MODULE")
./scripts/build-kpz.sh >/dev/null

PACKAGE="dist/koha-plugin-visual-label-editor-$VERSION.kpz"
unzip -t "$PACKAGE" >/dev/null
unzip -Z1 "$PACKAGE" | grep -qx 'Koha/Plugin/Ar/Bibliotech/VisualLabelEditor.pm'
unzip -Z1 "$PACKAGE" | grep -qx 'Koha/Plugin/Ar/Bibliotech/VisualLabelEditor/BUILD-INFO'
unzip -Z1 "$PACKAGE" | grep -qx 'Koha/Plugin/Ar/Bibliotech/VisualLabelEditor/COPYRIGHT'
unzip -Z1 "$PACKAGE" | grep -qx 'Koha/Plugin/Ar/Bibliotech/VisualLabelEditor/LICENSE'

if command -v sha256sum >/dev/null 2>&1; then
    (
        cd dist
        sha256sum -c "$(basename "$PACKAGE").sha256" >/dev/null
    )
else
    (
        cd dist
        shasum -a 256 -c "$(basename "$PACKAGE").sha256" >/dev/null
    )
fi

printf 'Comprobaciones completadas para la versión %s.\n' "$VERSION"
