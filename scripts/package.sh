#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
# Monta dist/glos-otg-debug.zip no formato do App Installer do goodluckOS.
set -eu
cd "$(dirname "$0")/.."
ROOT=$(pwd)
APP=app/glos-otg-debug
ZIP=dist/glos-otg-debug.zip

[ -f "$APP/app.puppy" ] || { echo "erro: $APP/app.puppy ausente" >&2; exit 1; }
command -v zip >/dev/null 2>&1 || { echo "erro: zip nao encontrado" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/glos-otg-debug-pkg-XXXXXX")
trap 'rm -rf "$TMP"' EXIT

DEST="$TMP/glos-otg-debug"
mkdir -p "$DEST"
for f in app.puppy icon.png LICENSE run.sh collect.sh analyze.sh issue.sh LEIA-ME.txt; do
    [ -f "$APP/$f" ] || { echo "erro: $APP/$f ausente" >&2; exit 1; }
    cp "$APP/$f" "$DEST/$f"
done
chmod 755 "$DEST/run.sh" "$DEST/collect.sh" "$DEST/analyze.sh" "$DEST/issue.sh"
cp README.md "$DEST/README.md"
chmod 644 "$DEST/app.puppy" "$DEST/icon.png" "$DEST/LICENSE" "$DEST/LEIA-ME.txt" "$DEST/README.md"

mkdir -p dist
rm -f "$ZIP" "$ZIP.sha256" dist/update.zip dist/update.zip.sha256
# Timestamps e ordem fixos para o zip ser reproduzivel entre builds.
TZ=UTC find "$DEST" -exec touch -t 202612310000 {} +
{
    printf '%s\n' glos-otg-debug/
    for f in app.puppy LICENSE README.md LEIA-ME.txt analyze.sh collect.sh icon.png issue.sh run.sh; do
        printf 'glos-otg-debug/%s\n' "$f"
    done
} > "$TMP/.filelist"
( cd "$TMP" && zip -q -X "$ROOT/$ZIP" -@ < "$TMP/.filelist" )
# update.zip tem o mesmo conteudo (nunca inclui data/) e e seguro para extrair
# sobre uma instalacao existente, preservando arquivos locais como data/.
cp "$ZIP" dist/update.zip
( cd dist && sha256sum "$(basename "$ZIP")" > "$(basename "$ZIP").sha256" )
( cd dist && sha256sum update.zip > update.zip.sha256 )
echo "pacote: $ZIP"
cat "$ZIP.sha256"
echo "pacote: dist/update.zip"
cat dist/update.zip.sha256
