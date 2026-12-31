#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
"""Gera app/glos-otg-debug/icon.png: simbolo USB 48x48 no estilo do goodluckOS.

Fundo transparente, cinza claro #D2D2D2 (a mesma cor dos icones do sistema),
traco de ~3.6 px, para o launcher desenhar no tamanho original (48x48).
"""
import math
import pathlib
import struct
import zlib

W = H = 48
COLOR = (210, 210, 210)
CW = 3.6
R = CW / 2.0


def dist_segment(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    c1 = wx * vx + wy * vy
    c2 = vx * vx + vy * vy
    if c2 <= 0:
        return math.hypot(wx, wy)
    t = max(0.0, min(1.0, c1 / c2))
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def inside_poly(px, py, pts):
    """Point-in-polygon (ray casting) para a ponta da seta e o quadrado."""
    inside = False
    j = len(pts) - 1
    for i in range(len(pts)):
        xi, yi = pts[i]
        xj, yj = pts[j]
        if ((yi > py) != (yj > py)) and (px < (xj - xi) * (py - yi) / (yj - yi) + xi):
            inside = not inside
        j = i
    return inside


def coverage(px, py):
    """Cobertura 0..1 do simbolo USB no ponto (px, py)."""
    # Haste principal + ramais (linhas)
    segs = [
        (24.0, 40.0, 24.0, 10.0),      # haste
        (24.0, 31.0, 15.0, 25.0),      # ramal esquerdo
        (15.0, 25.0, 15.0, 17.0),      # sobe para o circulo
        (24.0, 35.0, 33.0, 29.0),      # ramal direito
        (33.0, 29.0, 33.0, 24.0),      # sobe para o quadrado
    ]
    d = min(dist_segment(px, py, *s) for s in segs)

    # Ponta da seta (triangulo cheio) no topo
    arrow = [(24.0, 5.0), (19.5, 12.2), (28.5, 12.2)]
    if inside_poly(px, py, arrow):
        d = 0.0
    else:
        d = min(d, min(dist_segment(px, py, arrow[i][0], arrow[i][1],
                                    arrow[(i + 1) % 3][0], arrow[(i + 1) % 3][1])
                       for i in range(3)))

    # Circulo cheio no ramal esquerdo
    dc = math.hypot(px - 15.0, py - 16.5) - 2.7
    if dc < 0:
        d = min(d, 0.0)
    else:
        d = min(d, dc)

    # Quadrado cheio no ramal direito
    dx = max(abs(px - 33.0) - 2.6, 0.0)
    dy = max(abs(py - 21.0) - 2.6, 0.0)
    d = min(d, math.hypot(dx, dy))

    # Circulo cheio na base da haste
    db = math.hypot(px - 24.0, py - 41.0) - 2.7
    if db < 0:
        d = min(d, 0.0)
    else:
        d = min(d, db)

    # Distancia assinada aproximada: >0 fora da forma cheia
    # Para linhas, d e distancia ao eixo; para formas cheias, 0 ou negativa.
    if d <= 0:
        return 1.0
    return max(0.0, min(1.0, R + 0.5 - d))


def build():
    rows = []
    for y in range(H):
        row = bytearray([0])  # filtro None
        for x in range(W):
            a = coverage(x + 0.5, y + 0.5)
            row += bytes((COLOR[0], COLOR[1], COLOR[2], round(a * 255)))
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data +
                struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    ihdr = struct.pack(">IIBBBBB", W, H, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) +
            chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    out = (pathlib.Path(__file__).resolve().parent.parent /
           "app" / "glos-otg-debug" / "icon.png")
    out.write_bytes(build())
    print("icone: %s (%dx%d, %d bytes)" % (out, W, H, out.stat().st_size))


if __name__ == "__main__":
    main()
