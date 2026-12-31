#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
"""Confere a mesma versao em run.sh, app.puppy, README.md e CHANGELOG.md."""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def extract(path, pattern, what):
    text = (ROOT / path).read_text(encoding="utf-8")
    m = re.search(pattern, text, re.MULTILINE)
    if not m:
        raise SystemExit("check-version: %s nao encontrado em %s" % (what, path))
    return m.group(1)


def main():
    versions = {
        "app/glos-otg-debug/run.sh": extract(
            "app/glos-otg-debug/run.sh", r'^APP_VERSION="([^"]+)"$', "APP_VERSION"),
        "app/glos-otg-debug/app.puppy": extract(
            "app/glos-otg-debug/app.puppy", r'^VERSION=([^\s]+)$', "VERSION"),
        "README.md": extract(
            "README.md", r"Current version: \*\*([^*]+)\*\*", "current version"),
        "CHANGELOG.md": extract(
            "CHANGELOG.md", r"^## ([0-9]+\.[0-9]+\.[0-9]+) ", "titulo da versao"),
    }
    uniq = set(versions.values())
    if len(uniq) != 1:
        print("check-version: versoes divergentes:", file=sys.stderr)
        for path, ver in versions.items():
            print("  %s: %s" % (path, ver), file=sys.stderr)
        return 1
    ver = uniq.pop()
    if not re.fullmatch(r"\d+\.\d+\.\d+", ver):
        print("check-version: versao invalida: %r" % ver, file=sys.stderr)
        return 1
    print("ok    versao %s consistente em %d arquivos" % (ver, len(versions)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
