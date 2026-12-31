#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
"""Valida dist/update.zip como atualizacao sobre uma instalacao existente.

O App Installer extrai o zip sobre HOME/apps; arquivos fora do zip (como data/)
precisam sobreviver. O app nao guarda dados em data/, mas o teste garante que
o pacote de atualizacao nao contem data/ e nao apaga dados locais ao extrair.
"""
import pathlib
import re
import subprocess
import sys
import tempfile
import zipfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
UPDATE = ROOT / "dist" / "update.zip"


def need(cond, msg):
    if not cond:
        raise SystemExit("FAIL update-zip: " + msg)


def main():
    need(UPDATE.is_file(), "dist/update.zip ausente (rode scripts/package.sh)")
    with zipfile.ZipFile(UPDATE) as zf:
        names = zf.namelist()
        need(not any(n.startswith("glos-otg-debug/data/") or "/data/" in n or n.endswith("/data")
                     for n in names), "update.zip nao pode conter data/")
        need("glos-otg-debug/app.puppy" in names, "update.zip sem app.puppy")
        app_puppy = zf.read("glos-otg-debug/app.puppy").decode("utf-8")
        version = re.search(r"^VERSION=(.+)$", app_puppy, re.MULTILINE).group(1).strip()
        expected = re.search(
            r"^VERSION=(.+)$",
            (ROOT / "app" / "glos-otg-debug" / "app.puppy").read_text(encoding="utf-8"),
            re.MULTILINE).group(1).strip()
        need(version == expected,
             "update.zip tem versao %s, repositorio espera %s" % (version, expected))
        run_sh = zf.read("glos-otg-debug/run.sh").decode("utf-8")
        need(('APP_VERSION="%s"' % expected) in run_sh,
             "update.zip nao tem run.sh na versao %s" % expected)
        with tempfile.TemporaryDirectory(prefix="otg-update-") as td:
            base = pathlib.Path(td)
            apps = base / "HOME" / "apps"
            app = apps / "glos-otg-debug"
            (app / "data").mkdir(parents=True)
            (app / "data" / "keep.txt").write_text("preservar\n", encoding="utf-8")
            (app / "run.sh").write_text("#!/bin/sh\necho antigo\n", encoding="utf-8")
            zf.extractall(apps)
            need((app / "data" / "keep.txt").read_text(encoding="utf-8") == "preservar\n",
                 "update.zip apagou data/keep.txt")
            installed = (app / "app.puppy").read_text(encoding="utf-8")
            need(("VERSION=" + version) in installed,
                 "update.zip nao atualizou app.puppy")
            res = subprocess.run(["sh", "run.sh", "--help"], cwd=app,
                                 text=True, capture_output=True, timeout=20)
            need(res.returncode == 0 and "--passive" in res.stdout,
                 "run.sh --help falhou apos atualizacao: rc=%s %s" % (res.returncode, res.stderr))
    print("PASS update-zip: %s (versao %s, data/ preservado)" % (UPDATE, version))
    return 0


if __name__ == "__main__":
    sys.exit(main())
