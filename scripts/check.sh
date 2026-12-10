#!/bin/sh
set -eu

PLUGIN_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
MAIN_MODULE="$PLUGIN_DIR/Koha/Plugin/Ar/Bibliotech/VisualLabelStudio.pm"
JAVASCRIPT="$PLUGIN_DIR/Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/static/editor.js"

cd "$PLUGIN_DIR"

sh -n scripts/build-kpz.sh
node --check "$JAVASCRIPT"
node t/editor.js
prove -v t

VERSION=$(perl -ne 'if (/^our \$VERSION = '\''([^'\'']+)'\'';/) { print $1; exit }' "$MAIN_MODULE")
./scripts/build-kpz.sh >/dev/null

PACKAGE="dist/koha-plugin-visual-label-editor-$VERSION.kpz"
unzip -t "$PACKAGE" >/dev/null
unzip -Z1 "$PACKAGE" | grep -Fqx 'Koha/Plugin/Ar/Bibliotech/VisualLabelStudio.pm'
unzip -Z1 "$PACKAGE" | grep -Fqx 'Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/BUILD-INFO'
unzip -Z1 "$PACKAGE" | grep -Fqx 'Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/COPYRIGHT'
unzip -Z1 "$PACKAGE" | grep -Fqx 'Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/LICENSE'
TEMPLATE="Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/templates/editor-$(printf '%s' "$VERSION" | tr . -).tt"
unzip -Z1 "$PACKAGE" | grep -Fqx "$TEMPLATE"
unzip -p "$PACKAGE" "$TEMPLATE" | cmp - "$TEMPLATE"
unzip -p "$PACKAGE" Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/BUILD-INFO | grep -Fqx "Version: $VERSION"
if [ -z "$(git status --porcelain)" ]; then
    unzip -p "$PACKAGE" Koha/Plugin/Ar/Bibliotech/VisualLabelStudio/BUILD-INFO | grep -Fqx "Commit: $(git rev-parse HEAD)"
fi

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
