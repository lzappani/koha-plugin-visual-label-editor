#!/bin/sh
set -eu
export LC_ALL=C TZ=UTC
umask 022

PLUGIN_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
MAIN_MODULE="$PLUGIN_DIR/Koha/Plugin/Ar/Bibliotech/VisualLabelStudio.pm"
REPOSITORY_URL="https://github.com/lzappani/koha-plugin-visual-label-editor"

VERSION=$(perl -ne 'if (/^our \$VERSION = '\''([^'\'']+)'\'';/) { print $1; exit }' "$MAIN_MODULE")
if [ -z "$VERSION" ]; then
    echo "No se pudo leer la versión de $MAIN_MODULE" >&2
    exit 1
fi

REVISION=$(git -C "$PLUGIN_DIR" rev-parse HEAD 2>/dev/null || printf 'unknown')
if [ -n "$(git -C "$PLUGIN_DIR" status --porcelain 2>/dev/null || true)" ]; then
    REVISION="$REVISION-dirty"
fi

COMMIT_DATE=$(git -C "$PLUGIN_DIR" show -s --format=%cI HEAD 2>/dev/null || printf 'unknown')
OUTPUT_DIR="$PLUGIN_DIR/dist"
OUTPUT="$OUTPUT_DIR/koha-plugin-visual-label-editor-$VERSION.kpz"
CHECKSUM="$OUTPUT.sha256"
BUILD_DIR=$(mktemp -d "${TMPDIR:-/tmp}/koha-visual-label.XXXXXX")
PACKAGE_DOC_DIR="$BUILD_DIR/Koha/Plugin/Ar/Bibliotech/VisualLabelStudio"
BUILD_INFO="$PACKAGE_DOC_DIR/BUILD-INFO"

cleanup() {
    rm -rf "$BUILD_DIR"
}
trap cleanup EXIT HUP INT TERM

mkdir -p "$OUTPUT_DIR"
# Incluir solo fuentes rastreadas. El orden y los permisos no dependen
# del sistema de archivos de quien construya el paquete.
cd "$PLUGIN_DIR"
git ls-files -- Koha > "$BUILD_DIR/files"
while IFS= read -r source; do
    test -f "$source" && test ! -L "$source" || exit 1
    mkdir -p "$BUILD_DIR/$(dirname "$source")"
    cp "$source" "$BUILD_DIR/$source"
done < "$BUILD_DIR/files"
cp LICENSE COPYRIGHT "$PACKAGE_DOC_DIR/"

{
    printf 'Version: %s\n' "$VERSION"
    printf 'Source: %s\n' "$REPOSITORY_URL"
    printf 'Commit: %s\n' "$REVISION"
    printf 'Commit-Date: %s\n' "$COMMIT_DATE"
} > "$BUILD_INFO"

# Normalizar metadatos del archivo para que dos compilaciones del mismo commit
# produzcan el mismo paquete.
find "$BUILD_DIR/Koha" -type f -exec chmod 644 {} +
find "$BUILD_DIR/Koha" -exec touch -t 202001010000 {} +

rm -f "$OUTPUT" "$CHECKSUM"
(
    cd "$BUILD_DIR"
    find Koha -type f | sort | zip -X -q -0 "$OUTPUT" -@
)

if command -v sha256sum >/dev/null 2>&1; then
    (
        cd "$OUTPUT_DIR"
        sha256sum "$(basename "$OUTPUT")" > "$(basename "$CHECKSUM")"
    )
else
    (
        cd "$OUTPUT_DIR"
        shasum -a 256 "$(basename "$OUTPUT")" > "$(basename "$CHECKSUM")"
    )
fi

printf '%s\n' "$OUTPUT"
printf '%s\n' "$CHECKSUM"
