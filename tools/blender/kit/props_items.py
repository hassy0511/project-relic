"""宝箱・セーブビーコン・レバー・拾う物の部品。絵：W2-07 props_ruins(_front/_side/_top/_open*).png・props_items*.png・props_relics_ch1*.png、
寸法と色は spec_props_3d.md。遺構の部品（ruins_b3.py など）と同じく、寸法表から単純な形だけで組む。

  .venv-blender/bin/python tools/blender/kit/props_items.py                  全部（godot/assets/kit/props/<部品>.glb と確認ページの一覧 kit_props.glb）
  .venv-blender/bin/python tools/blender/kit/props_items.py --only chest_body,chest_lid

ほかのキットと違う所：遺構と町のどちらの部屋にも出るので、色は部屋のキットで変わらない。部品の中の材質の名前（ivory・graphite・brass・…）は
書き出しのときに頂点の色（RGB = 色、A = 光り方の番号）へ移し、材質は `prop` の 1 つだけにする。1 つの物の描画は 1 回で、
ゲームでは `godot/assets/shaders/prop_item.gdshader` が番号から粗さ・金属・発光を決める（ItemView）。
確認ページの一覧は、名前つきの材質のまま（琥珀が光って見える）。

原点：床に置く物は底の中央、正面は -Y（Godot の +Z）。蓋は後ろの下の端の中央（閉じた位置）、レバーの腕は回る軸の中心。
"""
from __future__ import annotations

import json
import math
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import build  # noqa: E402
import geo  # noqa: E402
from geo import Part  # noqa: E402

I, IS, G, B, A, D, R, GL = 'ivory', 'ivory_stain', 'graphite', 'brass', 'amber', 'dark', 'terracotta', 'marble'
W = 'amber_wall'

# 色（sRGB）と、光り方の番号（頂点の色のアルファ）：1 つや消し、0.8 黒鉛、0.6 真鍮、0.4 ガラス、0 発光
LOOK = {
    I: ('#EFE4CD', 1.0), IS: ('#C9B596', 1.0), G: ('#4A4C47', 0.8), B: ('#B08C4A', 0.6), D: ('#2A2A28', 0.8),
    R: ('#B75B43', 1.0), A: ('#FFBC52', 0.0), W: ('#C98A3A', 0.0), GL: ('#5FA9A0', 0.4), 'marble_core': ('#FFE2A8', 0.0),
    'rust': ('#8A5A3C', 1.0), 'dial': ('#F4EBD6', 1.0),
    'amber_hi': ('#FFD993', 0.0), 'amber_lo': ('#E58E22', 0.0),       # 菱形の粒の面ごとの明暗（発光は平らなので、色で面を分ける）
}
geo.PALETTE.update({
    IS: ('#C9B596', 0.8, 0.0, 0.0), R: ('#B75B43', 0.8, 0.0, 0.0), W: ('#C98A3A', 0.6, 0.0, 1.0),
    GL: ('#5FA9A0', 0.15, 0.0, 0.0), 'marble_core': ('#FFE2A8', 0.4, 0.0, 1.0), 'rust': ('#8A5A3C', 0.85, 0.1, 0.0),
    'dial': ('#F4EBD6', 0.7, 0.0, 0.0), 'amber_hi': ('#FFD993', 0.4, 0.0, 3.0), 'amber_lo': ('#E58E22', 0.4, 0.0, 3.0),
})


# ---------------------------------------------------------------- 形の道具

def octa(w, d, ch):
    """面取りの四角（上から見た形）。反時計回り"""
    w, d = w / 2, d / 2
    return [(-w + ch, -d), (w - ch, -d), (w, -d + ch), (w, d - ch), (w - ch, d), (-w + ch, d), (-w, d - ch), (-w, -d + ch)]


def ring(p: Part, mat, lo, hi, z0, z1, inside=False, off=(0.0, 0.0)):
    """上から見た輪郭 lo（高さ z0）から hi（z1）への側面。inside なら内側を向く"""
    n = len(lo)
    v = [(x + off[0], y + off[1], z0) for x, y in lo] + [(x + off[0], y + off[1], z1) for x, y in hi]
    f = [[k, (k + 1) % n, n + (k + 1) % n, n + k] for k in range(n)]
    p.pieces.append((mat, np.asarray(v, float), [q[::-1] for q in f] if inside else f, False))


def cap(p: Part, mat, poly, z, up=True, off=(0.0, 0.0)):
    v = [(x + off[0], y + off[1], z) for x, y in poly]
    f = list(range(len(poly)))
    p.pieces.append((mat, np.asarray(v, float), [f if up else f[::-1]], False))


def band(p: Part, mat, line, x0, x1, th):
    """(y, z) の折れ線に沿った帯（厚み th は線の外側＝進む向きの左）。面ごとの箱"""
    n = len(line)
    L = [np.asarray(q, float) for q in line]
    nor = []
    for i in range(n - 1):
        t = geo.unit(L[i + 1] - L[i])
        nor.append(np.array([-t[1], t[0]]))
    out = []
    for i in range(n):
        a = nor[max(i - 1, 0)]
        b = nor[min(i, n - 2)]
        m = geo.unit(a + b)
        out.append(L[i] + m * th / max(m @ a, 0.3))
    for i in range(n - 1):
        q = [L[i], L[i + 1], out[i + 1], out[i]]
        v = [(x, c[0], c[1]) for x in (x0, x1) for c in q]
        f = [[0, 1, 2, 3], [4, 7, 6, 5], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]]
        p.add(mat, v, f)


def spin(p: Part, start, deg, c=(0.0, 0.0)):
    """start 番目からの形を縦の軸のまわりに回す"""
    fn = geo.rot_z(deg)
    c = np.array([c[0], c[1], 0.0])
    p.transformed(lambda v: fn(v - c) + c, start)


def tilt_x(p: Part, start, deg, c):
    a = math.radians(deg)
    M = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
    c = np.asarray(c, float)
    p.transformed(lambda v: (v - c) @ M.T + c, start)


def tilt_y(p: Part, start, deg, c=(0.0, 0.0, 0.0)):
    a = math.radians(deg)
    M = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
    c = np.asarray(c, float)
    p.transformed(lambda v: (v - c) @ M.T + c, start)


# ---------------------------------------------------------------- 宝箱（当たり判定 1.2×0.8×0.8。蓋の上の面 = 0.8）

CHEST = (1.2, 0.8, 0.8)        # 幅・奥行き・高さ
SEAM = 0.55                    # 身と蓋の合わせ目の高さ


def chest_body():
    p = Part('chest_body', '宝箱の身 1.2×0.8×0.55（白磁の箱、黒鉛の角と足、真鍮の帯と丸い錠、中の底が琥珀）。原点：底の中央、正面 +Z。当たり判定は箱（Chest）')
    out = octa(1.14, 0.74, 0.11)
    inn = octa(1.02, 0.62, 0.09)
    z1 = SEAM - 0.02
    ring(p, IS, out, out, 0.03, 0.2)
    ring(p, I, out, out, 0.2, z1)
    # 口の縁（上を向く輪）
    n = len(out)
    v = [(x, y, z1) for x, y in out] + [(x, y, z1) for x, y in inn]
    p.pieces.append((B, np.asarray(v, float), [[k, (k + 1) % n, n + (k + 1) % n, n + k] for k in range(n)], False))
    # 中：上ほど暗い琥珀の壁と、光る底
    ring(p, W, inn, inn, 0.2, z1, inside=True)
    cap(p, A, octa(1.02, 0.62, 0.09), 0.2)
    # 黒鉛の四隅：足（真鍮の小板つき）と、合わせ目の下までの角
    for sx in (-1, 1):
        for sy in (-1, 1):
            def quad(x0, y0, x1, y1, ch):
                q = [(x0, y0), (x1, y0), (x1, y1 - ch), (x1 - ch, y1), (x0, y1)]
                q = [(sx * a, sy * b) for a, b in q]
                return q if sx * sy > 0 else q[::-1]
            p.prism(G, quad(0.40, 0.22, 0.60, 0.40, 0.09), 0.0, 0.13)
            p.prism(G, quad(0.46, 0.27, 0.585, 0.385, 0.11), 0.13, 0.42)
            p.boxc(B, (sx * 0.475, sy * 0.4, 0.065), (0.09, 0.02, 0.07))
    # 横の黒鉛の板と、前後の足元の板
    for sx in (-1, 1):
        p.boxc(G, (sx * 0.565, 0, 0.25), (0.03, 0.44, 0.24))
        p.boxc(G, (sx * 0.56, 0, 0.05), (0.05, 0.44, 0.1))
    for sy in (-1, 1):
        p.boxc(G, (0, sy * 0.36, 0.05), (0.80, 0.05, 0.1))
    # 前の帯と、合わせ目のすぐ下の丸い錠
    p.boxc(B, (0, -0.372, 0.27), (0.17, 0.04, 0.5))
    p.cyl(G, (0, -0.36, 0.41), (0, -0.386, 0.41), 0.132, 12, False)
    p.lathe(B, (0, -0.36, 0.41), (0, -0.405, 0.41), [(0, 0.115), (0.75, 0.115), (1, 0.102)], 12, False)
    p.cyl(G, (0, -0.38, 0.41), (0, -0.408, 0.41), 0.086, 12, False)
    p.lathe(B, (0, -0.38, 0.41), (0, -0.425, 0.41), [(0, 0.074), (0.65, 0.072), (0.88, 0.05), (1, 0.024)], 12, True)
    # 蓋を持ち上げる腕（閉じている間は蓋の中に隠れる）
    for sx in (-1, 1):
        p.boxc(G, (sx * 0.4, 0.165, 0.4), (0.07, 0.05, 0.4))
    return p


def chest_lid():
    p = Part('chest_lid', '宝箱の蓋（上の面 = 当たり判定の上 0.8）。原点：後ろの下の端の中央（閉じた位置は身の (0, 0.55, -0.4)）。ItemView が持ち上げながら後ろへ 100 度倒す')
    c = (0.0, -0.4)
    lo = octa(1.18, 0.78, 0.115)
    hi = octa(1.04, 0.64, 0.09)
    inn = octa(1.06, 0.66, 0.095)
    ring(p, I, lo, lo, 0.0, 0.165, off=c)
    ring(p, I, lo, hi, 0.165, 0.235, off=c)
    cap(p, I, hi, 0.235, off=c)
    n = len(lo)
    v = [(x + c[0], y + c[1], 0.0) for x, y in lo] + [(x + c[0], y + c[1], 0.0) for x, y in inn]
    p.pieces.append((G, np.asarray(v, float), [[k, n + k, n + (k + 1) % n, (k + 1) % n] for k in range(n)], False))
    ring(p, G, inn, inn, 0.0, 0.15, inside=True, off=c)
    cap(p, D, inn, 0.15, up=False, off=c)
    # 前から上へ回る真鍮の帯（上の面は 0.25 = 当たり判定の上）と、錠に掛かる留め金
    band(p, B, [(-0.79, 0.0), (-0.79, 0.165), (-0.72, 0.235), (-0.46, 0.235)], -0.085, 0.085, 0.015)
    p.boxc(B, (0, -0.80, 0.045), (0.11, 0.03, 0.09))
    # 角の真鍮の板（面取りの面）
    for sx in (-1, 1):
        for sy in (-1, 1):
            s = len(p.pieces)
            p.boxc(B, (sx * 0.59, 0, 0.085), (0.02, 0.11, 0.1))
            spin(p, s, sx * sy * 45)
            dx = sx * (0.59 - 0.0575 - 0.59 * math.cos(math.radians(45)) + 0.0)
            # 45 度回した板の中心 (0.417, ±0.417) を面取りの真ん中へ
            cx, cy = sx * (0.59 - 0.0575), sy * (0.39 - 0.0575)
            k = 0.59 * math.cos(math.radians(45))
            p.transformed(lambda v, ox=cx - sx * k, oy=cy - sy * k + c[1]: v + np.array([ox, oy, 0.0]), s)
    # 後ろの蝶番の筒
    for sx in (-1, 1):
        p.cyl(B, (sx * 0.4 - 0.07, -0.035, 0.0), (sx * 0.4 + 0.07, -0.035, 0.0), 0.03, 8)
    return p


# ---------------------------------------------------------------- セーブビーコン（当たり判定なし。使うと、やられたとき真ん中に戻る）

def arc(r, a0, a1, n):
    """半径 r の弧の点（a0〜a1 度、n 等分）"""
    return [(r * math.cos(math.radians(a0 + (a1 - a0) * k / n)), r * math.sin(math.radians(a0 + (a1 - a0) * k / n))) for k in range(n + 1)]


def annulus(p: Part, mat, r0, r1, z, a0=0.0, a1=360.0, n=24, z1=None):
    """上を向いた輪（扇形にもできる）。z1 があれば外の縁の高さ"""
    inn, out = arc(r0, a0, a1, n), arc(r1, a0, a1, n)
    v = [(x, y, z) for x, y in inn] + [(x, y, z if z1 is None else z1) for x, y in out]
    m = n + 1
    p.pieces.append((mat, np.asarray(v, float), [[k, m + k, m + k + 1, k + 1] for k in range(n)], False))


def beacon():
    p = Part('beacon', 'セーブビーコン 2×0.28×2：床にはめた黒鉛と白磁の台（上の面は床の 2 cm 上）、真ん中に琥珀の目（光の柱の出る所）、まわりに低い白磁のかけら 3 つ。'
                       '原点：底の中央。当たり判定が無く、ハルが真ん中に立つ（やられたとき戻る場所）ので、どこも 0.3 m より低い')
    z = 0.02
    # 台：外の縁（黒鉛、床へ下りる斜め）・白磁の 6 枚・黒鉛の輪・真鍮の輪・琥珀の目
    annulus(p, G, 0.94, 1.0, z, z1=0.0)
    annulus(p, G, 0.88, 0.94, z)
    for k in range(6):
        a = 30 + 60 * k
        annulus(p, I if k % 2 else IS, 0.52, 0.88, z, a - 27, a + 27, 4)
        annulus(p, G, 0.52, 0.88, z, a + 27, a + 33, 1)
    annulus(p, G, 0.27, 0.52, z)
    annulus(p, B, 0.18, 0.27, z)
    p.pieces.append((A, np.asarray([(x, y, z) for x, y in arc(0.18, 0, 360, 16)[:-1]] + [(0, 0, z + 0.006)], float),
                     [[k, (k + 1) % 16, 16] for k in range(16)], False))
    # かけら 3 つ（後ろと左右。正面の側は空く）：黒鉛の受け、白磁の板、真鍮の帯、内の面に琥珀の細い線
    for a in (90, 210, 330):
        s = len(p.pieces)
        p.cbox(G, (0, 0.76, 0.045), (0.36, 0.2, 0.09), 0.05)
        p.boxc(B, (0, 0.76, 0.085), (0.2, 0.225, 0.05))
        t = len(p.pieces)
        poly = [(-0.12, 0.05), (0.12, 0.05), (0.135, 0.13), (0.085, 0.235), (0.0, 0.295), (-0.085, 0.235), (-0.135, 0.13)]
        p.prism(I, poly, 0.725, 0.8, 'y')
        p.prism(G, [(x * 0.8, 0.05 + (h - 0.05) * 0.84) for x, h in poly], 0.8, 0.835, 'y')
        p.boxc(A, (0, 0.722, 0.175), (0.03, 0.012, 0.11))
        tilt_x(p, t, -10, (0, 0.76, 0.06))
        spin(p, s, a - 90)
    # 目からかけらへの琥珀の細い線（床と同じ高さの板の上 4 mm）
    for a in (90, 210, 330):
        s = len(p.pieces)
        cap(p, A, [(-0.018, 0.3), (0.018, 0.3), (0.018, 0.63), (-0.018, 0.63)], z + 0.004)
        spin(p, s, a - 90)
    return p


# ---------------------------------------------------------------- レバー（端末の当たり判定 0.8×1.2×0.6）

LEVER_PIVOT = (0.0, -0.16, 0.6)        # 腕の軸（Godot の (0, 0.6, 0.16)）


def lever_stand():
    p = Part('lever_stand', 'レバーの台 0.8×1.2×0.6（黒鉛の柱 2 本、白磁の芯と頭、真鍮の軸受け、頭に琥珀の灯）。原点：底の中央、正面 +Z。端末の当たり判定の箱と同じ大きさ')
    p.cbox(G, (0, 0, 0.06), (0.8, 0.6, 0.12), 0.05)
    p.box(IS, (-0.29, -0.05, 0.12), (0.29, 0.27, 1.06))
    for sx in (-1, 1):
        p.boxc(G, (sx * 0.33, 0, 0.59), (0.1, 0.56, 0.94))
        p.boxc(I, (sx * 0.38, 0.02, 0.6), (0.025, 0.36, 0.7))
        p.boxc(B, (sx * 0.33, -0.275, 0.2), (0.07, 0.03, 0.08))
        # 軸受け
        p.boxc(B, (sx * 0.255, -0.16, 0.6), (0.06, 0.13, 0.16))
    # 頭（上の面 1.2 = 当たり判定の上）と灯
    p.cbox(I, (0, 0, 1.13), (0.8, 0.6, 0.14), 0.07)
    p.boxc(B, (0, -0.29, 1.13), (0.30, 0.03, 0.1))
    p.boxc(A, (0, -0.302, 1.13), (0.22, 0.03, 0.055))
    # 奥の黒鉛の板と、上下の止まり（真鍮）
    p.boxc(G, (0, -0.055, 0.6), (0.4, 0.04, 0.84))
    for zz in (0.28, 0.92):
        p.boxc(B, (0, -0.08, zz), (0.3, 0.04, 0.05))
    return p


def lever_arm():
    p = Part('lever_arm', 'レバーの腕（真鍮の二又と太い握り）。原点：回る軸の中心、上（+Y）へ伸びた形。ItemView が前へ倒す')
    p.cyl(B, (-0.225, 0, 0), (0.225, 0, 0), 0.032, 8, False)
    for sx in (-1, 1):
        p.boxc(B, (sx * 0.12, 0, 0.17), (0.035, 0.035, 0.34))
    p.lathe(R, (-0.19, 0, 0.35), (0.19, 0, 0.35), [(0, 0.032), (0.08, 0.042), (0.92, 0.042), (1, 0.032)], 8, False)
    return p


# ---------------------------------------------------------------- 拾う物（絵の寸法のまま。画面での大きさは ItemView.SIZE の倍率）

def cell(name, w, h, bands, note):
    """セルの筒：琥珀の芯、白磁の縦の板 4 枚、黒鉛のふた、真鍮の帯"""
    p = Part(name, note)
    r = w / 2
    p.lathe(A, (0, 0, h * 0.12), (0, 0, h * 0.88), [(0, r * 0.72), (1, r * 0.72)], 8, False)
    for k in range(4):
        s = len(p.pieces)
        p.box(I, (-r * 0.34, -r * 0.86, h * 0.13), (r * 0.34, -r * 0.55, h * 0.83))
        spin(p, s, 45 + 90 * k)
    p.lathe(G, (0, 0, 0), (0, 0, h * 0.14), [(0, r * 0.72), (0.4, r * 0.96), (1, r * 0.9)], 8, False)
    p.lathe(G, (0, 0, h * 0.82), (0, 0, h), [(0, r * 0.94), (0.5, r * 0.9), (0.55, r * 0.6), (1, r * 0.55)], 8, False)
    for z in bands:
        p.cyl(B, (0, 0, h * z - h * 0.055), (0, 0, h * z + h * 0.055), r * 1.02, 8, False)
    return p


def cell_s():
    return cell('cell_s', 0.10, 0.20, (0.42,), 'セルの筒（小）10×20×10 cm。敵が落とすセル')


def cell_l():
    return cell('cell_l', 0.18, 0.36, (0.36, 0.64), 'セルの筒（大）18×36×18 cm。部屋に置いてあるセル')


def energy():
    p = Part('energy', '武器エネルギーの粒 12×18×8 cm（琥珀の菱形、黒鉛の留め金 4 つ）。敵が落とす')
    c = np.array([0, 0, 0.09])
    X, Y, Z = 0.055, 0.036, 0.085
    tip = {'x': (X, 0, 0), 'X': (-X, 0, 0), 'z': (0, 0, Z), 'Z': (0, 0, -Z)}
    for sy in (-1, 1):
        for sx in (-1, 1):
            for sz in (-1, 1):
                tri = [c + (sx * X, 0, 0), c + (0, sy * Y, 0), c + (0, 0, sz * Z)]
                if sx * sy * sz > 0:
                    tri = tri[::-1]
                m = {(-1, 1): 'amber_hi', (1, 1): A, (-1, -1): A, (1, -1): 'amber_lo'}[(sx, sz)]
                n = np.cross(tri[1] - tri[0], tri[2] - tri[0])
                if n @ (sum(tri) / 3 - c) < 0:
                    tri = tri[::-1]
                p.pieces.append((m, np.asarray(tri), [[0, 1, 2]], False))
    # 留め金：角にかぶせる短い角錐台
    for ax, L in ((np.array([1.0, 0, 0]), X), (np.array([-1.0, 0, 0]), X), (np.array([0, 0, 1.0]), Z), (np.array([0, 0, -1.0]), Z)):
        p.lathe(G, c + ax * L * 0.68, c + ax * (L + 0.006), [(0, 0.020), (0.4, 0.019), (1, 0.008)], 4, False)
    return p


def repair_s():
    p = Part('repair_s', '補修パック（小）20×25×10 cm（白磁の箱、赤土色の角と帯、真鍮の留め金、黒鉛の取っ手）。敵が落とす')
    p.cbox(I, (0, 0, 0.115), (0.18, 0.086, 0.21), 0.02, 'y')
    for sx in (-1, 1):
        for z in (0.03, 0.2):
            p.boxc(R, (sx * 0.078, 0, z), (0.05, 0.1, 0.055))
    p.boxc(R, (0, 0, 0.115), (0.192, 0.094, 0.036))
    for sy in (-1, 1):
        p.boxc(B, (0, sy * 0.049, 0.115), (0.034, 0.012, 0.056))
    p.boxc(G, (0, 0, 0.243), (0.08, 0.026, 0.014))
    for sx in (-1, 1):
        p.boxc(G, (sx * 0.033, 0, 0.228), (0.014, 0.026, 0.03))
    return p


def life_core():
    p = Part('life_core', 'ライフコア 25×25×12 cm（白磁の殻 4 枚、真ん中の琥珀の芯、黒鉛の十字の枠、真鍮の留め金）')
    c = np.array([0, 0, 0.125])
    prof = [(0.044, -0.032), (0.07, -0.056), (0.1, -0.046), (0.12, -0.016), (0.12, 0.016), (0.1, 0.046), (0.07, 0.056), (0.044, 0.032)]
    n = len(prof)
    for q in range(4):
        v, f = [], []
        st = 4
        for i in range(st + 1):
            a = math.radians(90 * q + 9 + 72 * i / st)
            for r, d in prof:
                v.append(c + (r * math.cos(a), d, r * math.sin(a)))
        for i in range(st):
            for k in range(n):
                f.append([i * n + k, i * n + (k + 1) % n, (i + 1) * n + (k + 1) % n, (i + 1) * n + k])
        f += [list(range(n))[::-1], [st * n + k for k in range(n)]]
        p.add(I, v, f)
    for a, b in (((-0.112, -0.022, 0.111), (0.112, 0.022, 0.139)), ((-0.014, -0.022, 0.013), (0.014, 0.022, 0.237))):
        p.box(G, a, b)
    for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        p.boxc(B, (dx * 0.112, 0, 0.125 + dz * 0.112), (0.022 if dx else 0.036, 0.056, 0.022 if dz else 0.036))
    for sy in (-1, 1):
        p.lathe(B, (0, sy * 0.02, 0.125), (0, sy * 0.046, 0.125), [(0, 0.05), (1, 0.046)], 10, False)
        p.lathe(A, (0, sy * 0.03, 0.125), (0, sy * 0.066, 0.125), [(0, 0.036), (0.6, 0.034), (0.9, 0.022), (1, 0.0)], 10, True)
    return p


def marble():
    p = Part('marble', 'ニコのビー玉（青緑のガラスに白と琥珀の渦）直径 10 cm。拾う目印の大きさで、本当のビー玉よりずっと大きい')
    r, seg, rings = 0.05, 16, 9
    v, rows = [], []
    for i in range(rings + 1):
        th = math.pi * i / rings
        if i in (0, rings):
            v.append((0, 0, r + r * math.cos(th)))
            rows.append([len(v) - 1] * seg)
            continue
        row = []
        for k in range(seg):
            a = 2 * math.pi * k / seg + 0.24 * i
            v.append((r * math.sin(th) * math.cos(a), r * math.sin(th) * math.sin(a), r + r * math.cos(th)))
            row.append(len(v) - 1)
        rows.append(row)
    pick = {0: 'dial', 1: 'dial', 5: 'marble_core', 8: 'dial', 9: 'dial', 13: 'marble_core'}
    by: dict[str, list] = {}
    for i in range(rings):
        for k in range(seg):
            q = [rows[i][k], rows[i + 1][k], rows[i + 1][(k + 1) % seg], rows[i][(k + 1) % seg]]
            q = [x for j, x in enumerate(q) if x != q[j - 1]]
            by.setdefault(pick.get(k, GL), []).append(q)
    for m, f in by.items():
        p.pieces.append((m, np.asarray(v, float), f, True))
    return p


def _gear(p: Part, mat, c, r, teeth, th, hole, tooth):
    """歯車（XZ の面、厚み th は Y）"""
    out, inn = [], []
    for i in range(teeth):
        for da, rr in ((-0.42, r - tooth), (-0.24, r), (0.24, r), (0.42, r - tooth)):
            a = 2 * math.pi * (i + da) / teeth
            out.append((rr * math.cos(a), rr * math.sin(a)))
            inn.append((hole * math.cos(a), hole * math.sin(a)))
    n = len(out)
    v = []
    for y in (-th / 2, th / 2):
        for ring_ in (out, inn):
            v += [(c[0] + x, c[1] + y, c[2] + z) for x, z in ring_]
    f = []
    for k in range(n):
        j = (k + 1) % n
        f += [[k, j, n + j, n + k], [2 * n + k, 3 * n + k, 3 * n + j, 2 * n + j], [k, 2 * n + k, 2 * n + j, j], [n + k, n + j, 3 * n + j, 3 * n + k]]
    p.add(mat, v, f)


def relic_gear():
    p = Part('relic_gear', '遺物「古い歯車」（「大きな歯車」も）：直径 20 cm の真鍮の歯車、さびた輪と黒鉛の軸')
    c = (0, 0, 0.1)
    _gear(p, B, c, 0.1, 10, 0.028, 0.05, 0.02)
    p.lathe('rust', (0, -0.021, 0.1), (0, 0.021, 0.1), [(0, 0.056), (1, 0.056)], 12, False)
    p.lathe(G, (0, -0.03, 0.1), (0, 0.03, 0.1), [(0, 0.022), (0.1, 0.026), (0.9, 0.026), (1, 0.022)], 8, False)
    for k in range(4):
        s = len(p.pieces)
        p.boxc(B, (0.041, 0, 0), (0.012, 0.05, 0.012))
        tilt_y(p, s, 90 * k)
        p.transformed(lambda v: v + np.array([0, 0, 0.1]), s)
    return p


def _wheel(p: Part, mat, c, r, tube, spokes=4, seg=12):
    """弁の輪（水平の輪と軸受け。c は輪の中心）"""
    path = [(c[0] + r * math.cos(2 * math.pi * k / seg), c[1] + r * math.sin(2 * math.pi * k / seg)) for k in range(seg)]
    v, f = [], []
    for k, (x, y) in enumerate(path):
        ux, uy = math.cos(2 * math.pi * k / seg), math.sin(2 * math.pi * k / seg)
        for a in (45, 135, 225, 315):
            q = math.radians(a)
            v.append((x + ux * tube * math.cos(q), y + uy * tube * math.cos(q), c[2] + tube * math.sin(q)))
    for k in range(seg):
        j = (k + 1) % seg
        for a in range(4):
            b = (a + 1) % 4
            f.append([4 * k + a, 4 * j + a, 4 * j + b, 4 * k + b])
    p.add(mat, v, f)
    for k in range(spokes // 2):
        s = len(p.pieces)
        p.boxc(mat, (0, 0, c[2]), (2 * r, tube * 1.3, tube * 1.1))
        spin(p, s, 45 + 180 / (spokes // 2) * k)


def relic_valve():
    p = Part('relic_valve', '遺物「錆びた弁」（「弁の輪」も）：20×20×14 cm のさびた弁。つば付きの短い管、首、真鍮の輪')
    p.cyl('rust', (-0.08, 0, 0.055), (0.08, 0, 0.055), 0.036, 8, False)
    for sx in (-1, 1):
        p.cyl(G, (sx * 0.078, 0, 0.055), (sx * 0.1, 0, 0.055), 0.054, 8, False)
    p.lathe('rust', (0, 0, 0.055), (0, 0, 0.13), [(0, 0.044), (0.55, 0.036), (0.6, 0.022), (1, 0.02)], 8, False)
    p.cyl(G, (0, 0, 0.12), (0, 0, 0.178), 0.012, 6, False)
    _wheel(p, B, (0, 0, 0.165), 0.072, 0.012)
    p.cyl(B, (0, 0, 0.15), (0, 0, 0.184), 0.02, 8, False)
    return p


def relic_gauge():
    p = Part('relic_gauge', '遺物「古い圧力計」：20×25×8 cm。真鍮の丸い枠、白い文字盤と目盛り、赤土色の針、下に黒鉛のねじ口')
    c = (0, 0, 0.15)
    p.lathe(B, (0, 0.035, 0.15), (0, -0.04, 0.15), [(0, 0.08), (0.15, 0.092), (0.8, 0.098), (1, 0.09)], 16, False)
    p.cyl('dial', (0, -0.03, 0.15), (0, -0.044, 0.15), 0.078, 16, False)
    for k in range(7):
        s = len(p.pieces)
        p.boxc(G, (0, -0.045, 0.062), (0.006 if k % 3 else 0.01, 0.006, 0.02))
        tilt_y(p, s, -120 + 40 * k)
        p.transformed(lambda v: v + np.array([0, 0, 0.15]), s)
    s = len(p.pieces)
    p.boxc(R, (0, -0.05, 0.022), (0.01, 0.006, 0.072))
    tilt_y(p, s, 50)
    p.transformed(lambda v: v + np.array([0, 0, 0.15]), s)
    p.cyl(B, (0, -0.044, 0.15), (0, -0.056, 0.15), 0.014, 8, False)
    p.cyl(B, (0, 0, 0.0), (0, 0, 0.03), 0.018, 8, False)
    p.cyl(G, (0, 0, 0.022), (0, 0, 0.062), 0.03, 6, False)
    return p


PARTS = [chest_body, chest_lid, beacon, lever_stand, lever_arm, cell_s, energy, repair_s, cell_l, life_core, marble, relic_gear, relic_valve, relic_gauge]


# ---------------------------------------------------------------- 書き出し

def to_prop(part: Part):
    """部品 1 つ → 材質 `prop` 1 つの Blender の物体。材質の名前ごとの色と光り方の番号を頂点の色（RGBA、線形）に入れる"""
    import bpy
    verts, faces, cols, smooth = [], [], [], []
    off = 0
    for m, v, f, sm in part.pieces:
        hexc, code = LOOK[m]
        rgb = geo.srgb_to_linear(hexc)
        verts.extend(np.asarray(v, float).tolist())
        for fc in f:
            faces.append([i + off for i in fc])
            cols.append((*rgb, code))
            smooth.append(sm)
        off += len(v)
    me = bpy.data.meshes.new(part.name)
    me.from_pydata(verts, [], faces)
    me.materials.append(geo.material('prop'))
    me.color_attributes.new(name='Col', type='FLOAT_COLOR', domain='CORNER')
    me.uv_layers.new(name='UVMap')
    uv = me.uv_layers['UVMap']
    col = me.color_attributes['Col']
    V = np.asarray(verts)
    for pi, pl in enumerate(me.polygons):
        pl.use_smooth = smooth[pi]
        ax = int(np.argmax(np.abs(np.asarray(pl.normal))))
        for li in pl.loop_indices:
            q = V[me.loops[li].vertex_index]
            uv.data[li].uv = {0: (q[1], q[2]), 1: (q[0], q[2]), 2: (q[0], q[1])}[ax]
            col.data[li].color = cols[pi]
    ob = bpy.data.objects.new(part.name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def export(part: Part, path: str) -> int:
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = to_prop(part)
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True, use_selection=True, export_animations=False,
                              export_apply=True, export_vertex_color='NAME', export_vertex_color_name='Col')
    return geo.tri_count(part)


def gallery(parts: list[Part], path: str) -> None:
    """確認ページ用の一覧（名前つきの材質のまま）。奥に宝箱（閉・開）・ビーコン・レバー（組んだ姿）、手前に拾う物（絵の寸法のまま）"""
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    by = {p.name: p for p in parts}

    def put(name, loc, rot=(0.0, 0.0, 0.0)):
        ob = geo.to_blender(by[name])
        ob.location = loc
        ob.rotation_euler = rot

    a = 1.745                                          # 蓋の開いた姿勢（ItemView.lid_pose(1)）
    for x, opened in ((-2.9, False), (-1.4, True)):
        put('chest_body', (x, 0, 0))
        put('chest_lid', (x, 0.4 - (0.25 if opened else 0), 0.55 + (0.05 if opened else 0)), (-a if opened else 0, 0, 0))
    put('beacon', (0.5, 0, 0))
    put('lever_stand', (2.2, 0, 0))
    put('lever_arm', (2.2 + LEVER_PIVOT[0], LEVER_PIVOT[1], LEVER_PIVOT[2]), (0.25, 0, 0))
    small = [p.name for p in parts if p.name not in ('chest_body', 'chest_lid', 'beacon', 'lever_stand', 'lever_arm')]
    for i, n in enumerate(small):
        put(n, ((i - (len(small) - 1) / 2) * 0.45, -1.5, 0))
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True, use_selection=True,
                              export_animations=False, export_apply=True)


def main() -> int:
    only = None
    for a in sys.argv[1:]:
        if a.startswith('--only'):
            only = set(sys.argv[sys.argv.index(a) + 1].split(',')) if a == '--only' else set(a.split('=', 1)[1].split(','))
    t0 = time.time()
    report = {}
    parts = [m() for m in PARTS]
    for p in parts:
        lo = np.min([v.min(axis=0) for _, v, _, _ in p.pieces], axis=0)
        hi = np.max([v.max(axis=0) for _, v, _, _ in p.pieces], axis=0)
        size = [round(float(x), 3) for x in (hi - lo)[[0, 2, 1]]]
        report[f'props/{p.name}'] = {'triangles': geo.tri_count(p), 'size': size, 'note': p.note}
        if only and p.name not in only:
            continue
        tris = export(p, os.path.join(build.OUT, 'props', p.name + '.glb'))
        print(f'[kit] props/{p.name}  {tris} 三角形  {size}  y {lo[2]:.3f}〜{hi[2]:.3f}', flush=True)
    if not only:
        gallery(parts, os.path.join(build.REPO, 'tools', 'model_viewer', 'kit_props.glb'))
    os.makedirs(build.WORK, exist_ok=True)
    with open(os.path.join(build.WORK, 'parts_props.json'), 'w', encoding='utf-8') as fh:
        json.dump(report, fh, ensure_ascii=False, indent=1)
    print(f'[kit] {len(report)} 部品（{time.time() - t0:.1f} 秒）')
    return 0


if __name__ == '__main__':
    sys.exit(main())
