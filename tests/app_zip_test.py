#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
"""Valida dist/glos-otg-debug.zip pelas regras do App Installer do goodluckOS.

Ancora do instalador (nao mudar sem reler o arquivo):
  - PR: https://github.com/CodeZombie/goodluckOS/pull/103 (mergeado na main)
  - commit fixado: 078c829924f59c08a37246c48005c432fcc035b1
  - arquivo: rootfs/package/app-installer/app-installer.cpp
  - SHA-256: b609a769820bfb6b209fa1940bf7c79e8af4babf1110c903df3de7302c7c3b46

Uso: python3 tests/app_zip_test.py dist/glos-otg-debug.zip
"""
import io
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
APP = ROOT / "app" / "glos-otg-debug"
FOLDER = "glos-otg-debug"
APP_NAME = "OTG Debug"
APP_DESCRIPTION = "Diagnose MTP and USB network (OTG) and save a log"
PACKAGED = [
    "app.puppy", "icon.png", "LICENSE", "run.sh", "collect.sh", "analyze.sh",
    "issue.sh", "LEIA-ME.txt", "README.md",
]
REPO_SOURCE = {"README.md": ROOT / "README.md"}
KB = 1024
MAX_ICON_SIDE = 1024
MAX_ICON_BYTES = 1 << 20
SPARE_BYTES = 8 << 20


class Bad(Exception):
    pass


def need(cond, msg):
    if not cond:
        raise Bad(msg)


def trim(s):
    return s.strip(" \t\r\n")


def valid_folder_name(s):
    if not s or len(s) > 128 or s[0] == "." or s[-1] in " .":
        return False
    for ch in s:
        if ord(ch) < 0x20 or ord(ch) == 0x7F or ch in '/\\:*?"<>|':
            return False
    return True


def junk(name):
    if name.startswith("__MACOSX/"):
        return True
    base = name.rstrip("/").rsplit("/", 1)[-1].lower()
    return base.startswith("._") or base in (".ds_store", "thumbs.db", "desktop.ini")


def safe_relative(rel):
    if not rel or rel.startswith("/"):
        return False
    for part in rel.split("/"):
        if part in ("", ".", ".."):
            return False
        for ch in part:
            if ord(ch) < 0x20 or ord(ch) == 0x7F or ch in '\\:*?"<>|':
                return False
    return True


def parse_zip_strict(data):
    """Espelha Zip::open/checkEntry de app-installer.cpp (commit fixado)."""
    size = len(data)
    need(size >= 22, "zip: arquivo pequeno demais")
    tail = min(size, 22 + 0xFFFF)
    base = size - tail
    eocd = -1
    for i in range(tail - 22, -1, -1):
        if data[base + i:base + i + 4] == b"PK\x05\x06":
            eocd = base + i
            break
    need(eocd >= 0, "zip: assinatura final (EOCD) nao encontrada")
    _sig, disk, cd_disk, n_disk, count, cd_size, cd_offset, _ = struct.unpack_from(
        "<IHHHHIIH", data, eocd)
    need(disk == 0 and cd_disk == 0 and n_disk == count, "zip: nao deveria ser multi-parte")
    need(count != 0xFFFF and cd_size != 0xFFFFFFFF and cd_offset != 0xFFFFFFFF,
         "zip: formato zip64/maior que 4 GB nao e aceito pelo instalador")
    need(cd_offset + cd_size <= size, "zip: diretorio central fora do arquivo")
    entries = []
    p = cd_offset
    for _ in range(count):
        need(p + 46 <= cd_offset + cd_size, "zip: diretorio central truncado")
        (_csig, made_by, _need, flags, method, _mt, _md, crc, csize, usize,
         nlen, elen, clen, disk_start, _iattr, eattr, off) = struct.unpack_from(
            "<IHHHHHHIIIHHHHHII", data, p)
        need(disk_start == 0, "zip: entrada de disco multi-parte nao suportada")
        need(p + 46 + nlen + elen + clen <= cd_offset + cd_size, "zip: entrada central truncada")
        raw_name = data[p + 46:p + 46 + nlen]
        try:
            raw = raw_name.decode("utf-8")
        except UnicodeDecodeError:
            raise Bad("zip: nome de entrada nao e UTF-8 valido")
        p += 46 + nlen + elen + clen
        need(csize != 0xFFFFFFFF and usize != 0xFFFFFFFF and off != 0xFFFFFFFF,
             "zip: campo zip64 numa entrada (nao suportado)")
        need(off < size and data[off:off + 4] == b"PK\x03\x04",
             "zip: cabecalho local invalido em %r" % raw)
        need(not (flags & 1), "zip: protegido por senha (%r)" % raw)
        need(method in (0, 8), "zip: metodo de compressao nao aceito em %r" % raw)
        is_link = (made_by >> 8) == 3 and ((eattr >> 16) & 0xF000) == 0xA000
        need(not is_link, "zip: contem link simbolico (%r)" % raw)
        need("\\" not in raw, "zip: nome com barra invertida (%r)" % raw)
        is_dir = raw.endswith("/")
        rel = raw[:-1] if is_dir else raw
        need(safe_relative(rel), "zip: nome invalido ou caminho fora do app: %r" % raw)
        entries.append({
            "name": raw, "dir": is_dir, "method": method, "flags": flags,
            "crc": crc, "csize": csize, "usize": usize, "offset": off,
            "mode": ((eattr >> 16) & 0o777),
        })
    need(p == cd_offset + cd_size, "zip: sobra lixo no diretorio central")
    return entries


def parse_manifest(text):
    m = {}
    section = ""
    done = False
    pos = 0
    while pos <= len(text) and not done:
        end = text.find("\n", pos)
        if end < 0:
            end = len(text)
        line = trim(text[pos:end])
        pos = end + 1
        if not line or line[0] in "#;":
            continue
        if line[0] == "[" and line[-1] == "]":
            if section == "ENTRY":
                done = True
            section = trim(line[1:-1]).upper()
            continue
        eq = line.find("=")
        if section != "ENTRY" or eq < 0:
            continue
        key = trim(line[:eq]).upper()
        value = trim(line[eq + 1:])
        if key in ("NAME", "DESCRIPTION", "COMMAND", "ICON", "VERSION", "TERMINAL"):
            m[key] = value
    return m


def png_size(data):
    need(len(data) >= 24 and data[:8] == b"\x89PNG\r\n\x1a\n" and data[12:16] == b"IHDR",
         "icone: nao e PNG")
    return struct.unpack_from(">II", data, 16)


def validate(zip_path):
    data = zip_path.read_bytes()
    entries = parse_zip_strict(data)
    print("ok    zip estrito: %d entradas, %d bytes, sem zip64/senha/link" %
          (len(entries), len(data)))

    manifests = []
    for e in entries:
        if e["dir"] or junk(e["name"]):
            continue
        if e["name"] == "app.puppy":
            manifests.append(e)
        else:
            slash = e["name"].find("/")
            if slash >= 0 and e["name"][slash + 1:] == "app.puppy":
                manifests.append(e)
    need(len(manifests) == 1, "zip: precisa de exatamente um app.puppy (achou %d)" % len(manifests))
    manifest = manifests[0]
    slash = manifest["name"].find("/")
    prefix = manifest["name"][:slash + 1] if slash >= 0 else ""
    need(prefix == FOLDER + "/", "zip: app.puppy deveria estar em %s/app.puppy" % FOLDER)
    need(valid_folder_name(FOLDER), "zip: nome de pasta invalido")
    for e in entries:
        need(not junk(e["name"]), "zip: entrada de lixo %r" % e["name"])
        need(e["name"].startswith(prefix), "zip: entrada fora da pasta do app: %r" % e["name"])
        need(len(e["name"]) > len(prefix) or e["dir"], "zip: entrada vazia dentro do app")
        need(not e["dir"] or e["name"].endswith("/"), "zip: entrada de pasta invalida")
    names = [e["name"] for e in entries if not e["dir"]]
    need(len(names) == len(set(names)), "zip: nomes duplicados")
    print("ok    estrutura: %s/app.puppy unico, tudo dentro de %s/" % (FOLDER, FOLDER))

    zf = zipfile.ZipFile(io.BytesIO(data))
    need(zf.testzip() is None, "zip: CRC/conteudo de alguma entrada nao confere")
    for e in entries:
        info = zf.getinfo(e["name"])
        need(info.file_size == e["usize"] and info.compress_size == e["csize"] and
             info.CRC == e["crc"], "zip: metadados divergem de %r" % e["name"])
        need(zf.read(e["name"]) is not None, "zip: nao foi possivel ler %r" % e["name"])
    print("ok    CRC e metadados de todas as entradas")

    expected = {prefix + name: name for name in PACKAGED}
    got = set(names)
    need(got == set(expected), "zip: arquivos diferentes do esperado: faltam=%r sobram=%r" %
         (sorted(set(expected) - got), sorted(got - set(expected))))
    for zname, base in sorted(expected.items()):
        rel = zname[len(prefix):]
        src = REPO_SOURCE.get(base, APP / base)
        need(zf.read(zname) == src.read_bytes(),
             "zip: %s difere do arquivo no repositorio" % rel)
        if rel.endswith(".sh"):
            mode = (zf.getinfo(zname).external_attr >> 16) & 0o777
            need(mode == 0o755, "zip: %s com permissao %o (esperado 755)" % (rel, mode))
    print("ok    conteudo: %d arquivos identicos ao repositorio; scripts 755" % len(expected))

    text = zf.read(prefix + "app.puppy").decode("utf-8")
    need(len(text.encode()) <= 64 * KB, "app.puppy grande demais")
    m = parse_manifest(text)
    need(m.get("NAME") == APP_NAME, "app.puppy: NAME inesperado: %r" % m.get("NAME"))
    need(m.get("DESCRIPTION") == APP_DESCRIPTION,
         "app.puppy: DESCRIPTION inesperada: %r" % m.get("DESCRIPTION"))
    need(m.get("COMMAND") == "sh run.sh", "app.puppy: COMMAND deveria ser 'sh run.sh', veio %r" % m.get("COMMAND"))
    need(m.get("ICON") == "icon.png", "app.puppy: ICON deveria ser icon.png")
    need(m.get("TERMINAL"), "app.puppy: TERMINAL=1 ausente (app de terminal)")
    ver = m.get("VERSION", "")
    need(re.fullmatch(r"\d+\.\d+\.\d+", ver) is not None, "app.puppy: VERSION invalida: %r" % ver)
    print("ok    app.puppy: NAME=%s VERSION=%s COMMAND=%s TERMINAL=%s" %
          (m["NAME"], ver, m["COMMAND"], m["TERMINAL"]))

    lic = zf.read(prefix + "LICENSE")
    need(lic == (ROOT / "LICENSE").read_bytes(), "licenca: LICENSE difere da raiz do repositorio")
    need(b"GNU GENERAL PUBLIC LICENSE" in lic[:200] and b"Version 2, June 1991" in lic[:200],
         "licenca: texto da GPLv2 ausente no inicio")
    print("ok    licenca: GPL-2.0-only, igual ao LICENSE do repositorio")

    icon = zf.read(prefix + "icon.png")
    need(len(icon) <= MAX_ICON_BYTES, "icone: maior que 1 MiB")
    w, h = png_size(icon)
    need(1 <= w <= MAX_ICON_SIDE and 1 <= h <= MAX_ICON_SIDE,
         "icone: %dx%d excede o limite %dx%d" % (w, h, MAX_ICON_SIDE, MAX_ICON_SIDE))
    need((w, h) == (48, 48), "icone: precisa ser 48x48 como os icones do sistema (obtido %dx%d)" % (w, h))
    print("ok    icone: PNG %dx%d, %d bytes" % (w, h, len(icon)))

    total = sum(e["usize"] for e in entries if not e["dir"])
    need(total + SPARE_BYTES <= (4 << 30), "zip: grande demais")
    print("ok    espaco: %d bytes descompactado; instalador exige + %d MiB livres" %
          (total, SPARE_BYTES // (1 << 20)))

    # Instala como o App Installer (extrai para HOME/apps/glos-otg-debug) e executa
    # o comando do app.puppy numa pasta com espaco para conferir o caminho real.
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="glos-otg-debug-install-"))
    try:
        home = tmp / "home"
        appdir = home / "apps" / FOLDER
        appdir.mkdir(parents=True)
        for e in entries:
            if e["dir"] or not e["name"].startswith(prefix):
                continue
            out = appdir / e["name"][len(prefix):]
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(zf.read(e["name"]))
            if e["name"].endswith(".sh"):
                out.chmod(0o755)
        res = subprocess.run(["sh", "run.sh", "--help"], cwd=str(appdir),
                             env=dict(os.environ, HOME=str(home)),
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                             timeout=20)
        need(res.returncode == 0 and "goodluckOS OTG Debug" in res.stdout and "--passive" in res.stdout,
             "app extraido nao executou --help: rc=%s saida=%r" % (res.returncode, res.stdout[:300]))
        print("ok    instalacao simulada: extraido em HOME/apps/%s e 'sh run.sh --help' funciona" % FOLDER)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return zf, prefix


def main():
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    zip_path = pathlib.Path(sys.argv[1]).resolve()
    try:
        need(zip_path.is_file(), "arquivo nao encontrado: %s" % zip_path)
        validate(zip_path)
    except Bad as exc:
        print("FALHA app-zip: %s" % exc, file=sys.stderr)
        return 1
    except Exception as exc:  # noqa: BLE001
        print("FALHA app-zip: %s: %s" % (type(exc).__name__, exc), file=sys.stderr)
        return 1
    print("PASS app-zip: %s" % zip_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
