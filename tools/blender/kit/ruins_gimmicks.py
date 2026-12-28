"""遺構の仕掛け（ユーザーが触る物：動く足場・扉・スイッチ・壊せる物）の部品。絵：W2-06 ruins_gimmicks(_front/_side/_top/_parts).png・
ruins_cracked_wall(_front/_side).png、W2-07 props_ruins(_front/…/_open*).png の扉・封印扉・動力の球・弁の輪。
置くのは godot/scripts/view/gadget_view.gd、どの部屋がどれを使うかは godot/content/gadgets.json（42 の 3.1、43 の 9 章）。

原点・向き（ゲームの座標。Blender では正面が -Y）：
  足場 g_*     … 足場の底の中心（Props.Mover.pos）。上の面はちょうど高さ H（当たり判定の上の面）、輪郭は当たり判定の箱と同じ
                 （黒鉛の縁は 2 cm 内、真鍮の角と白磁の帯がちょうど）。*_base は始点（from）に置く動かない部分
  扉 g_door_*  … 扉の箱の底の中心。板は左の 1 枚を作り、右は 180 度回して置く（前後の対称）
  スイッチ     … 球・輪の中心（Props.Switch.pos）
  壊せる物     … 箱の底の中心。g_crack_wall は正面（+Z）から見て幅 4・奥行き 1（部屋の JSON の "part_yaw" で向ける）
灯は別の部品（*_lamp。材質 amber 1 つ）：点いた・消えた・鍵のかかった赤を、GadgetView が材質の差し替えで出す。
材質は 1 つの部品に 4 つまで：ivory・graphite・brass・dark（・pipe・cloth）。同じ平面の重なりは作らない（上の面のほどきで足場の高さが変わるため）。
"""
from __future__ import annotations

import math

from geo import Part
from ruins_b1 import apply, rot

G, I, B, A = 'graphite', 'ivory', 'brass', 'amber'
D = 'dark'
P = 'pipe'
GL = 'glass'
IS = 'ivory_stain'


# ---------------------------------------------------------------- 足場の天板

def deck(p: Part, W, DP, H, cut=0.3):
    """天板（絵の停止・上昇したピストン足場の上の面）：黒い芯の板の上に、上の面が H の白磁の板 5 枚・格子の帯 2 本・黒鉛の縁・真鍮の角を
    すき間 3 cm で並べる（芯の上の面は H - 0.05 で、すき間と格子の目に見える）。側面は黒鉛の縁に白磁の帯"""
    hw, hd = W / 2, DP / 2
    c = 0.11 * min(W, DP) + 0.02          # 角の真鍮の大きさ
    e = 0.2                               # 縁の黒鉛の幅
    s = 0.03                              # すき間
    p.box(D, (-hw + 0.06, -hd + 0.06, 0.03), (hw - 0.06, hd - 0.06, H - 0.05))
    # 縁（黒鉛）：外の面は輪郭の 2 cm 内
    for sy in (-1, 1):
        y0, y1 = sorted((sy * (hd - 0.02), sy * (hd - e)))
        p.box(G, (-hw + c, y0, 0.0), (hw - c, y1, H))
    for sx in (-1, 1):
        x0, x1 = sorted((sx * (hw - 0.02), sx * (hw - e)))
        p.box(G, (x0, -hd + c, 0.0), (x1, hd - c, H))
        # 角の真鍮（輪郭ちょうど。下へ 5 cm 出る）
        for sy in (-1, 1):
            xa, xb = sorted((sx * hw, sx * (hw - c + 0.012)))
            ya, yb = sorted((sy * hd, sy * (hd - c + 0.012)))
            p.box(B, (xa, ya, -0.05), (xb, yb, H))
    # 上の面：格子の帯 2 本（黒鉛の縦の桟）と白磁の板
    gx, gw = cut * W, 0.11 * W
    x_in, y_in = hw - e - s, hd - e - s
    for sx in (-1, 1):
        n = 5
        w = gw / (2 * n - 1)
        for k in range(n):
            x0 = sx * gx - gw / 2 + 2 * k * w
            p.box(G, (x0, -y_in, H - 0.06), (x0 + w, y_in, H))
        for k in range(int(DP / 0.55)):
            y = -y_in + (k + 0.5) * 2 * y_in / int(DP / 0.55)
            p.box(G, (sx * gx - gw / 2 + 0.01, y - 0.03, H - 0.055), (sx * gx + gw / 2 - 0.01, y + 0.03, H - 0.012))
        # 外の白磁の板（真ん中で 1 か所の継ぎ目）
        for sy in (-1, 1):
            # 角の真鍮をよける切り欠き（重ねると、同じ平面のほどきで真鍮の上の面が 1.5 cm 上がり、当たり判定より高くなる）
            ax, ay = gx + gw / 2 + s, s / 2
            nx, ny = hw - c - s, hd - c - s
            poly = [(ax, ay), (x_in, ay), (x_in, ny), (nx, ny), (nx, y_in), (ax, y_in)] if nx > ax + 0.02 else [(ax, ay), (x_in, ay), (x_in, ny), (ax, ny)]
            p.prism(I, [(sx * x, sy * y) for x, y in poly], H - 0.07, H)
    xi = gx - gw / 2 - s
    third = 2 * y_in / 3
    for k in range(3):
        y0 = -y_in + k * third + (s / 2 if k else 0)
        y1 = -y_in + (k + 1) * third - (s / 2 if k < 2 else 0)
        p.box(I, (-xi, y0, H - 0.07), (xi, y1, H))
    # 側面の白磁の帯（真ん中。輪郭ちょうど）
    for k in range(4):
        n0 = len(p.pieces)
        L, d = (W, hd) if k % 2 == 0 else (DP, hw)
        p.box(I, (-L * 0.26, -d, 0.07), (L * 0.26, -d + 0.05, H - 0.05))
        p.transformed(apply(rot('z', 90 * k)), n0)
    # 裏：格子の梁
    for t in (-0.3, 0.3):
        p.box(G, (-hw + 0.1, t * DP - 0.1, -0.02), (hw - 0.1, t * DP + 0.1, 0.05))
        p.box(G, (t * W - 0.1, -hd + 0.1, -0.035), (t * W + 0.1, hd - 0.1, 0.045))


def deck_lamp(name, W, DP, H):
    """天板の側面の灯（白磁の帯の両脇、輪郭ちょうどの面。上に出ない）"""
    p = Part(name, '足場の側面の灯 8 つ（輪郭から出ない。動力のある間だけ光る）。原点は天板と同じ')
    for k in range(4):
        n0 = len(p.pieces)
        L, d = (W, DP / 2) if k % 2 == 0 else (DP, W / 2)
        for sx in (-1, 1):
            p.box(A, (sx * L * 0.33 - 0.11, -d, H * 0.5 - 0.06), (sx * L * 0.33 + 0.11, -d + 0.05, H * 0.5 + 0.06))
        p.transformed(apply(rot('z', 90 * k)), n0)
    return p


# ---------------------------------------------------------------- r12 ピストン（穴の上を 3.6 m 上下）

PISTON_TRAVEL = 3.6


def piston_5():
    p = Part('g_piston_5', 'ピストンの足場 5×0.5×5（白磁の板・格子の帯・黒鉛の縁・真鍮の角）と、一緒に動く軸（真ん中の太い軸と四隅の真鍮の軸、下へ 4.1 m）。'
             '原点：足場の底の中心')
    deck(p, 5.0, 5.0, 0.5)
    L = PISTON_TRAVEL + 0.5
    p.cyl(B, (0, 0, -0.14), (0, 0, 0.02), 0.5, 12)
    p.cyl(G, (0, 0, -L), (0, 0, -0.1), 0.3, 12)
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * 1.9, sy * 1.9
            p.cyl(G, (x, y, -0.12), (x, y, 0.02), 0.22, 8)
            p.cyl(B, (x, y, -L), (x, y, -0.1), 0.1, 8)
    return p


def piston_5_base():
    p = Part('g_piston_5_base', 'ピストンの足場の動かない部分：四隅の軸の筒（始点の足場の底から 0.2 m 下が口、長さ 4.5 m）と、穴の中のピストン（b3_piston）の'
             '上の受けへつなぐ梁、真ん中の軸の口輪。原点：始点の足場の底の中心')
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * 1.9, sy * 1.9
            p.cyl(P, (x, y, -4.75), (x, y, -0.24), 0.17, 8)
            for z in (-0.36, -2.4):
                p.cyl(B, (x, y, z - 0.09), (x, y, z + 0.13), 0.24, 8)
            p.cyl(G, (x, y, -4.9), (x, y, -4.7), 0.24, 8)
            # 受けの箱（角 0.99 m まで）へつなぐ斜めの梁 2 段（下の段は b3_piston の太い管へ）
            for z, r0 in ((-1.0, 0.8), (-3.4, 0.35)):
                n0 = len(p.pieces)
                p.box(G, (r0 * math.sqrt(2), -0.1, z - 0.13), (1.9 * math.sqrt(2) - 0.1, 0.1, z + 0.13))
                p.transformed(apply(rot('z', math.degrees(math.atan2(sy, sx)))), n0)
    p.cyl(B, (0, 0, -0.45), (0, 0, -0.27), 0.46, 12)
    return p


# ---------------------------------------------------------------- 形の小道具

def inset(poly, d):
    """多角形（左回り・凹んでもよい）の辺をすべて内へ d ずらす（ひびのすき間・板の割り付け）。d は数か、辺ごとの列"""
    n = len(poly)
    ds = d if isinstance(d, (list, tuple)) else [d] * n
    if sum(poly[k][0] * poly[(k + 1) % n][1] - poly[(k + 1) % n][0] * poly[k][1] for k in range(n)) < 0:
        poly = poly[::-1]
        ds = list(ds)[::-1]
        ds = ds[1:] + ds[:1]
    lines = []
    for k in range(n):
        (x0, y0), (x1, y1) = poly[k], poly[(k + 1) % n]
        L = math.hypot(x1 - x0, y1 - y0)
        nx, ny = -(y1 - y0) / L, (x1 - x0) / L
        lines.append((x0 + nx * ds[k], y0 + ny * ds[k], (x1 - x0) / L, (y1 - y0) / L))
    out = []
    for k in range(n):
        ax, ay, adx, ady = lines[k - 1]
        bx, by, bdx, bdy = lines[k]
        den = adx * bdy - ady * bdx
        if abs(den) < 1e-6:
            out.append((bx, by))
            continue
        t = ((bx - ax) * bdy - (by - ay) * bdx) / den
        out.append((ax + adx * t, ay + ady * t))
    return out


def ngon(r, n, a0=0.0, sx=1.0, sy=1.0, at=(0.0, 0.0)):
    return [(at[0] + sx * r * math.cos(a0 + 2 * math.pi * k / n), at[1] + sy * r * math.sin(a0 + 2 * math.pi * k / n)) for k in range(n)]


def ring_arc(p: Part, mat, r, tube, a0, a1, n, segs=6, plane='xz', y=0.0):
    """輪（の一部）。plane：xz（正面を向く輪）・yz（横を向く輪）"""
    pts = []
    for k in range(n + 1):
        a = math.radians(a0 + (a1 - a0) * k / n)
        c, s = r * math.cos(a), r * math.sin(a)
        pts.append((c, y, s) if plane == 'xz' else (y, c, s))
    p.sweep(mat, pts, tube, segs)


# ---------------------------------------------------------------- 壁の歯車の足場（r13・r15：床の上の足場。下を歩けるので、支えは壁から）

PINION_PITCH = 0.18
PINION_N = 8
PINION_R = PINION_PITCH * PINION_N / (2 * math.pi)       # 0.229 m（1 m 上がると 250 度回る）
ARM_Y = 1.0                                              # 腕と案内の柱の位置（天板の中心から前後 1 m：壁の部品の板の真ん中）
PINION_Y = ARM_Y + 0.10 + 0.025 + PINION_R


def arm_deck(name, W, DP, H, gap):
    p = Part(name, f'壁の歯車の足場 {W:g}×{H:g}×{DP:g}（天板は g_piston_5 と同じ作り）と、壁（+X の側、縁から {gap} m）の案内へ伸びる腕 2 本・筋交い・'
             '案内をつかむ真鍮の板（一緒に動く）。腕の上の面は天板より低い。原点：足場の底の中心')
    deck(p, W, DP, H)
    hw = W / 2
    X = hw + gap
    for sy in (-1, 1):
        y = sy * ARM_Y
        p.box(G, (hw - 0.4, y - 0.1, -0.012), (X - 0.4, y + 0.1, 0.19))
        p.box(B, (hw + 0.02, y - 0.13, -0.03), (hw + 0.14, y + 0.13, 0.21))
        p.box(B, (X - 0.62, y - 0.13, -0.03), (X - 0.5, y + 0.13, 0.21))
        # 案内の柱の前をつかむ板と、歯車の軸を持つ腕金
        ya, yb = sorted((y - sy * 0.2, y + sy * 0.07))
        p.box(B, (X - 0.36, ya, 0.0), (X - 0.33, yb, 0.34))
        ya, yb = sorted((y - sy * 0.06, sy * (PINION_Y + 0.07)))
        p.box(G, (X - 0.41, ya, 0.13), (X - 0.365, yb, 0.27))
        # 筋交い（平ら）
        x0, x1 = hw + 0.14, X - 0.62
        L = math.hypot(x1 - x0, 1.8)
        n0 = len(p.pieces)
        p.box(G, (-L / 2, -0.035, 0.03 + 0.05 * (sy > 0)), (L / 2, 0.035, 0.075 + 0.05 * (sy > 0)))
        p.transformed(apply(rot('z', math.degrees(math.atan2(sy * 1.8, x1 - x0))), ((x0 + x1) / 2, 0, 0)), n0)
    return p


def pinion():
    p = Part('g_pinion', f'壁の歯車の足場の歯車（歯 {PINION_N}、噛み合いの半径 {PINION_R:.3f} m、厚さ 6 cm、真鍮）。軸は X。原点：歯車の中心')
    pts = []
    for k in range(PINION_N):
        a = 2 * math.pi * k / PINION_N
        for da, r in ((-0.16, PINION_R + 0.026), (0.16, PINION_R + 0.026), (0.27, PINION_R - 0.03), (2 * math.pi / PINION_N - 0.27, PINION_R - 0.03)):
            pts.append((r * math.cos(a + da), r * math.sin(a + da)))
    p.prism(B, pts, -0.03, 0.028, 'x')
    p.prism(G, ngon(0.13, 8, 0.2), -0.045, -0.02, 'x')
    return p


def arm_base(name, W, gap, z0, z1):
    X = W / 2 + gap
    p = Part(name, f'壁の歯車の足場の案内（動かない）：壁の帯の中の黒鉛の柱 2 本（壁の面から 0.28 m）と外の側の歯の帯、上下の真鍮の留め。始点の足場の底から {z0:g}〜{z1:g} m。'
             '床より下に出た分は床の中に隠れる。原点：始点の足場の底の中心（壁は +X）')
    for sy in (-1, 1):
        y = sy * ARM_Y
        p.box(G, (X - 0.28, y - 0.1, z0), (X - 0.02, y + 0.1, z1))
        p.box(I, (X - 0.32, y - 0.045, z0), (X - 0.27, y + 0.045, z1 - 0.12))
        p.box(B, (X - 0.34, y - 0.13, z1 - 0.12), (X - 0.02, y + 0.13, z1 + 0.02))
        # 歯の帯（のこぎりの形の 1 枚）。足場の始点で、歯車（中心の高さ 0.2）の歯が帯の歯の間に入る
        k0 = math.ceil((z0 - 0.2) / PINION_PITCH)
        k1 = math.floor((z1 - 0.16 - 0.2) / PINION_PITCH)
        out = [(0.09, 0.2 + k0 * PINION_PITCH), (0.09, 0.2 + k1 * PINION_PITCH)]
        teeth = []
        for k in range(k0, k1):
            zc = 0.2 + (k + 0.5) * PINION_PITCH
            teeth += [(0.1, zc - 0.075), (0.15, zc - 0.03), (0.15, zc + 0.03), (0.1, zc + 0.075)]
        poly = [out[0]] + teeth + [out[1]]
        p.prism(B, [(y + sy * a, z) for a, z in poly], X - 0.345, X - 0.285, 'x')
    return p


# ---------------------------------------------------------------- r16 縦坑のリフト（20 m）

SHAFT_GEAR_R = 0.66


def shaft_5():
    p = Part('g_shaft_5', '縦坑のリフトの足場 5×0.4×4.42（天板は g_piston_5 と同じ作り）。原点：足場の底の中心')
    deck(p, 5.0, 4.42, 0.4)
    return p


def shaft_5_base():
    """案内：足場の後ろ（-Z、壁の面は中心から 2.59 m、見えない当たりの帯は 2.23 m まで）の帯の中"""
    Y = 2.59
    zt, zb = -0.04, -19.57
    p = Part('g_shaft_5_base', '縦坑のリフトの案内（動かない）：後ろの壁の帯の中に黒鉛の柱 2 本・真鍮の留め、2 つの歯車（g_shaft_gear）の間の鎖 2 本、'
             '着く床の縁の枠（床から 3.5 cm）。原点：始点（上）の足場の底の中心。後ろ（-Z）が壁')
    for sx in (-1, 1):
        x = sx * 2.0
        p.box(G, (x - 0.14, Y - 0.29, zb), (x + 0.14, Y - 0.02, zt))
        p.box(I, (x - 0.05, Y - 0.315, zb), (x + 0.05, Y - 0.28, zt - 0.02))
        for k in range(7):
            z = -1.6 - k * 2.75
            p.box(B, (x - 0.22, Y - 0.305, z - 0.12), (x + 0.22, Y - 0.02, z + 0.12))
        # 鎖
        x = sx * SHAFT_GEAR_R
        p.box(B, (x - 0.035, Y - 0.295, -14.6), (x + 0.035, Y - 0.185, -1.4))   # 歯車（Y-0.275〜-0.205）より前後に 2 cm 広い
        for k in range(17):
            z = -2.2 - k * 0.72
            p.box(G, (x - 0.06, Y - 0.315, z - 0.07), (x + 0.06, Y - 0.165, z + 0.07))
    # 歯車の受け
    for z in (-1.4, -14.6):
        p.cbox(G, (0, Y - 0.09, z), (0.7, 0.14, 0.7), 0.12, 'y')
    # 床の枠（三方）
    f, z = 0.14, -19.565
    for sx in (-1, 1):
        x0, x1 = sorted((sx * 2.53, sx * (2.53 + f)))
        p.box(G, (x0, -2.24 - f, z - 0.03), (x1, 2.2, z))
    p.box(G, (-2.53, -2.24 - f, z - 0.03), (2.53, -2.24, z))
    return p


def shaft_gear():
    p = Part('g_shaft_gear', '縦坑のリフトの鎖の歯車（直径 1.3 m、歯 14、軸は Z。壁の帯の中に平らに付く）。原点：歯車の中心')
    n, r = 14, SHAFT_GEAR_R
    pts = []
    for k in range(n):
        a = 2 * math.pi * k / n
        for da, q in ((-0.09, r + 0.05), (0.09, r + 0.05), (0.14, r - 0.05), (2 * math.pi / n - 0.14, r - 0.05)):
            pts.append((q * math.cos(a + da), q * math.sin(a + da)))
    p.prism(G, pts, -0.035, 0.035, 'y')
    p.prism(B, ngon(r * 0.62, 12), -0.05, 0.0, 'y')
    for k in range(4):
        n0 = len(p.pieces)
        p.box(G, (-0.05, -0.065, 0.1), (0.05, -0.04, r * 0.58))
        p.transformed(apply(rot('y', 90 * k + 45)), n0)
    p.prism(B, ngon(0.14, 8), -0.09, 0.0, 'y')
    return p


# ---------------------------------------------------------------- 両開きの扉（r04・r09・r10 は高さ 4、r18 は高さ 5）

LOCK_Z = 1.9


def door_leaf(name, h, w=3.0):
    p = Part(name, f'両開きの扉の左の板 {w:g}×0.52×{h:g}（白磁の板 2 段・黒鉛の縁・真ん中の真鍮の錠の半分・足元と上の真鍮）。前後の対称（右の板は 180 度回す）。'
             f'厚さは当たり判定（0.6）より薄く、壁（厚さ 0.6）の中へすべって隠れる。原点：扉の箱の底の中心')
    p.box(G, (-w, -0.17, 0.02), (-0.012, 0.17, h))
    for sy in (-1, 1):
        def plate(mat, poly, d0, d1):
            y0, y1 = sorted((sy * d0, sy * d1))
            p.prism(mat, poly, y0, y1, 'y')
        zm = LOCK_Z + 0.75
        plate(I, [(-w + 0.28, 0.32), (-0.1, 0.32), (-0.1, LOCK_Z - 0.6), (-0.68, LOCK_Z - 0.1), (-0.68, zm - 0.06), (-w + 0.28, zm - 0.06)], 0.17, 0.225)
        plate(I, [(-w + 0.28, zm), (-0.68, zm), (-0.1, zm + 0.36), (-0.1, h - 0.22), (-w + 0.75, h - 0.22), (-w + 0.28, h - 0.62)], 0.17, 0.225)
        # 錠の半分（八角の半分）と、板をつなぐ真鍮の帯
        half = [(0.5 * math.cos(a), LOCK_Z + 0.5 * math.sin(a)) for a in [math.pi / 2 + math.pi * k / 4 for k in range(5)]]
        plate(B, [(min(x, -0.015), z) for x, z in half], 0.17, 0.24)
        plate(G, [(-0.02 + min(0, 0.33 * math.cos(a)), LOCK_Z + 0.33 * math.sin(a)) for a in [math.pi / 2 + math.pi * k / 4 for k in range(5)]], 0.2, 0.258)
        plate(B, [(-w + 0.06, LOCK_Z - 0.09), (-0.44, LOCK_Z - 0.09), (-0.44, LOCK_Z + 0.09), (-w + 0.06, LOCK_Z + 0.09)], 0.17, 0.258)
        plate(B, [(-w + 0.02, 0.05), (-0.03, 0.05), (-0.03, 0.24), (-w + 0.02, 0.24)], 0.17, 0.245)
    return p


def door_leaf_lamp(name='g_door_lamp'):
    p = Part(name, '両開きの扉の錠の灯の半分（赤＝閉まっている、琥珀＝開いた。材質は GadgetView が替える）。原点は g_door_4 と同じ')
    for sy in (-1, 1):
        y0, y1 = sorted((sy * 0.2, sy * 0.28))
        p.prism(A, [(-0.02 + min(0, 0.23 * math.cos(a)), LOCK_Z + 0.23 * math.sin(a)) for a in [math.pi / 2 + math.pi * k / 6 for k in range(7)]], y0, y1, 'y')
    return p


def door_frame():
    p = Part('g_door_frame', '扉の口の両脇の平らな枠（壁の面から 7 cm、幅 0.42、高さ 4。前と後ろ）：白磁の板・黒鉛の縁・真鍮の角。当たり判定なし（薄い）。'
             '原点：扉の箱の底の中心。壁の厚さ 0.6')
    for sx in (-1, 1):
        for sy in (-1, 1):
            def slab(mat, x0, x1, z0, z1, d):
                xa, xb = sorted((sx * x0, sx * x1))
                ya, yb = sorted((sy * 0.28, sy * (0.3 + d)))
                p.box(mat, (xa, ya, z0), (xb, yb, z1))
            slab(G, 2.98, 3.42, 0.0, 3.98, 0.03)
            slab(I, 3.04, 3.36, 0.45, 1.45, 0.055)
            slab(I, 3.04, 3.36, 2.65, 3.6, 0.055)
            slab(B, 2.98, 3.45, 0.02, 0.36, 0.075)
            slab(B, 2.98, 3.45, 3.68, 3.98, 0.075)
    return p


def door_frame_lamp():
    p = Part('g_door_frame_lamp', '扉の枠の縦の灯（前後・左右の 4 本。赤＝閉、琥珀＝開）。原点は g_door_frame と同じ')
    for sx in (-1, 1):
        for sy in (-1, 1):
            xa, xb = sorted((sx * 3.13, sx * 3.27))
            ya, yb = sorted((sy * 0.3, sy * 0.36))
            p.box(A, (xa, ya, 1.62), (xb, yb, 2.48))
    return p


# ---------------------------------------------------------------- 封印扉（r07 6×4.2×0.6。X の線で 4 枚に分かれる）

SEAL_H = 4.2


def _seal_leaf(name, side):
    """side True：左の三角（底辺が x=-3 の縦）、False：上の三角（底辺が z=4.2 の横）。扉の中心を原点にした座標で作り、底の中心へ移す"""
    hw, hh = 3.0, SEAL_H / 2
    tri = [(-hw, hh), (-hw, -hh), (0.0, 0.0)] if side else [(0.0, 0.0), (hw, hh), (-hw, hh)]
    p = Part(name, ('封印扉の左の板（右は 180 度回す）' if side else '封印扉の上の板（下は扉の中心のまわりに 180 度回す）')
             + '：X の線で切った三角の板。線に沿って白磁の筋交いの半分、真ん中に真鍮の錠の 4 分の 1。原点：扉の箱の底の中心')
    k_out = 0 if side else 1                      # 底辺（X の線でない辺）の番号
    ds = [0.012] * 3
    ds[k_out] = 0.0
    slab = inset(tri, ds)
    p.prism(G, slab, -0.17, 0.17, 'y')
    d2 = [0.42] * 3
    d2[k_out] = 0.16
    d_in = inset(tri, d2)
    ca, sa = hw / math.hypot(hw, hh), hh / math.hypot(hw, hh)
    for sy in (-1, 1):
        y0, y1 = sorted((sy * 0.17, sy * 0.215))
        p.prism(I, d_in, y0, y1, 'y')
        # 筋交いの半分（X の線に沿った帯。中心から 0.45 m は錠）
        y0, y1 = sorted((sy * 0.17, sy * 0.262))
        L = math.hypot(hw, hh)
        for s in ((1, -1) if side else (-1, 1)):
            # 線の向き（外へ）u と、板の内側への向き v
            u = (-ca, s * sa) if side else (s * ca, sa)
            v = (-sa * 1.0, -s * ca) if side else (-s * sa, ca)
            a, b = 0.42, L - 0.42
            q = [(u[0] * a + v[0] * 0.02, u[1] * a + v[1] * 0.02), (u[0] * b + v[0] * 0.02, u[1] * b + v[1] * 0.02),
                 (u[0] * b + v[0] * 0.3, u[1] * b + v[1] * 0.3), (u[0] * a + v[0] * 0.3, u[1] * a + v[1] * 0.3)]
            p.prism(I, q, y0, y1, 'y')
        # 錠の 4 分の 1（真鍮の扇と黒鉛の扇）
        for mat, r, d in ((B, 0.56, 0.24), (G, 0.36, 0.26)):
            y0, y1 = sorted((sy * 0.17, sy * d))
            a_c = math.pi if side else math.pi / 2
            a_h = math.atan2(sa, ca) if side else math.pi / 2 - math.atan2(sa, ca)
            fan = [(0.0, 0.0)] + [(r * math.cos(a_c - a_h + 2 * a_h * k / 4), r * math.sin(a_c - a_h + 2 * a_h * k / 4)) for k in range(5)]
            p.prism(mat, inset(fan, [0.012, 0, 0, 0, 0, 0.012]), y0, y1, 'y')
    p.transformed(lambda v: v + [0.0, 0.0, hh])
    return p


def _seal_lamp(name, side):
    p = Part(name, '封印扉の錠の灯の 4 分の 1（赤＝封じている、琥珀＝開いた）。原点は板と同じ')
    hw, hh = 3.0, SEAL_H / 2
    a_h = math.atan2(hh, hw) if side else math.pi / 2 - math.atan2(hh, hw)
    a_c = math.pi if side else math.pi / 2
    for sy in (-1, 1):
        y0, y1 = sorted((sy * 0.2, sy * 0.28))
        fan = [(0.0, 0.0)] + [(0.26 * math.cos(a_c - a_h + 2 * a_h * k / 4), 0.26 * math.sin(a_c - a_h + 2 * a_h * k / 4)) for k in range(5)]
        p.prism(A, inset(fan, [0.012, 0, 0, 0, 0, 0.012]), y0, y1, 'y')
    p.transformed(lambda v: v + [0.0, 0.0, hh])
    return p


def seal_frame():
    p = Part('g_seal_frame', '封印扉の枠：上の大きな箱（高さ 4.2〜4.98、上の板が隠れる）、両脇の壁の平らな柱（壁から 13 cm。壁の部品の白磁の柱 12 cm を覆う）。通れる幅 6 m・高さ 4.2 m は変えない。'
             '原点：扉の箱の底の中心')
    p.box(G, (-2.98, -0.38, SEAL_H + 0.01), (2.98, 0.38, 4.97))
    for sy in (-1, 1):
        ya, yb = sorted((sy * 0.36, sy * 0.42))
        for x0, x1 in ((-2.5, -0.62), (0.62, 2.5)):
            p.prism(I, [(x0, 4.32), (x1, 4.32), (x1, 4.72), (x1 - 0.12, 4.84), (x0 + 0.12, 4.84), (x0, 4.72)], ya, yb, 'y')
        ya, yb = sorted((sy * 0.36, sy * 0.46))
        p.box(B, (-0.5, ya, 4.24), (0.5, yb, 4.9))
        for sx in (-1, 1):
            xa, xb = sorted((sx * 2.62, sx * 2.96))
            p.box(B, (xa, ya, 4.24), (xb, yb, 4.9))
    for sx in (-1, 1):
        xa, xb = sorted((sx * 3.02, sx * 2.87))
        p.box(G, (xa, -0.46, 0.0), (xb, 0.46, SEAL_H + 0.2))
        for sy in (-1, 1):
            ya, yb = sorted((sy * 0.33, sy * 0.5))
            xb2 = sx * 2.85
            xa, xb = sorted((sx * 3.02, xb2))
            p.box(B, (xa, ya, 0.02), (xb, yb, 0.5))
            p.box(B, (xa, ya, 3.6), (xb, yb, 4.15))
    return p


def seal_frame_lamp():
    p = Part('g_seal_frame_lamp', '封印扉の上の表示の灯（赤＝封じている、琥珀＝開いた）。原点は g_seal_frame と同じ')
    for sy in (-1, 1):
        ya, yb = sorted((sy * 0.4, sy * 0.485))
        p.box(A, (-0.32, ya, 4.48), (0.32, yb, 4.66))
    return p


# ---------------------------------------------------------------- 炉心の扉（r19 6×4.5×0.4。丸い枠 b4_vault の中、後ろは壁）

def furnace():
    p = Part('g_furnace_door', '炉心の扉 6×0.3×4.5：黒鉛の厚い板に白磁の扇形の板 6 枚、真ん中の大きな真鍮の輪と錠。丸い枠（b4_vault）の奥を'
             '床へ沈む。正面（+Z）だけ作る（後ろは壁の板）。原点：扉の箱の底の中心')
    p.box(G, (-2.98, -0.1, 0.02), (2.98, 0.18, 4.5))
    cz = 2.35
    # 扇形の板：中心から 6 方向。外は扉の四角で切る
    def ray(a, r_in):
        c, s = math.cos(a), math.sin(a)
        t = min((2.72 / abs(c)) if abs(c) > 1e-6 else 99, ((4.26 - cz) / s) if s > 1e-6 else (((cz - 0.3) / -s) if s < -1e-6 else 99))
        return (r_in * c, cz + r_in * s), (t * c, cz + t * s)
    corners = [math.atan2(4.26 - cz, 2.72), math.pi - math.atan2(4.26 - cz, 2.72), math.pi + math.atan2(cz - 0.3, 2.72), 2 * math.pi - math.atan2(cz - 0.3, 2.72)]
    spokes = [math.radians(d) for d in (0, 62, 118, 180, 242, 298)]
    for k in range(6):
        a0, a1 = spokes[k], spokes[(k + 1) % 6] + (2 * math.pi if k == 5 else 0)
        i0, o0 = ray(a0, 1.0)
        i1, o1 = ray(a1, 1.0)
        mid = [ray(c, 1.0)[1] for c in corners if a0 < c < a1]
        inner = [(1.0 * math.cos(a0 + (a1 - a0) * t), cz + 1.0 * math.sin(a0 + (a1 - a0) * t)) for t in (0.75, 0.5, 0.25)]
        poly = [i0, o0] + mid + [o1, i1] + inner
        p.prism(I, inset(poly, 0.05), -0.15, -0.1, 'y')
    # 真ん中の輪と錠
    p.prism(B, ngon(0.94, 16, math.pi / 16, at=(0, cz)), -0.165, -0.1, 'y')
    p.prism(G, ngon(0.7, 16, math.pi / 16, at=(0, cz)), -0.19, -0.1, 'y')
    p.prism(B, ngon(0.42, 8, math.pi / 8, at=(0, cz)), -0.225, -0.1, 'y')
    for d in (0, 180):
        n0 = len(p.pieces)
        p.box(B, (1.0, -0.185, -0.1), (2.76, -0.1, 0.1))
        p.transformed(apply(rot('y', d), (0, 0, cz)), n0)
    return p


def furnace_lamp():
    p = Part('g_furnace_lamp', '炉心の扉の錠の灯（赤＝閉、琥珀＝開）。原点は扉と同じ')
    p.prism(A, ngon(0.25, 12, 0, at=(0, 2.35)), -0.25, -0.2, 'y')
    for a in (45, 135, 225, 315):
        n0 = len(p.pieces)
        p.box(A, (0.52, -0.21, -0.05), (0.64, -0.15, 0.05))
        p.transformed(apply(rot('y', a), (0, 0, 2.35)), n0)
    return p


# ---------------------------------------------------------------- 動力の球（撃つスイッチ。r12・r04・町の訓練場の的）

ORB_R = 0.7


def orb_cage():
    p = Part('g_orb_cage', f'動力の球の籠（真鍮の輪 2 本を直角に組み、留め金 4 つ、下に黒鉛の受け）。外の半径 {ORB_R} m = 撃つ当たりの半径（部屋の radius に合わせて'
             '大きさを変える）。輪の下は切れていて台に載る。原点：球の中心')
    ring_arc(p, B, 0.635, 0.05, -52, 232, 18, 6)
    ring_arc(p, B, 0.6, 0.04, -52, 232, 16, 5, plane='yz')
    p.cbox(G, (0, 0, 0.64), (0.2, 0.2, 0.12), 0.04)
    for sx in (-1, 1):
        p.cbox(G, (sx * 0.635, 0, 0), (0.13, 0.17, 0.2), 0.03)
    # 受け（下の皿）
    p.cyl(B, (0, 0, -0.56), (0, 0, -0.46), 0.42, 12)
    p.cyl(G, (0, 0, -0.68), (0, 0, -0.56), 0.36, 12)
    return p


def orb_ball():
    p = Part('g_orb_ball', '動力の球（半径 0.5 m の琥珀のガラス）と、輪の 4 か所の小さな灯。切：暗い琥珀、入：明るい琥珀（材質は GadgetView が替える）。原点：球の中心')
    r = 0.5
    prof = [(0.5 - 0.5 * math.cos(math.pi * k / 8), max(0.0, r * math.sin(math.pi * k / 8)) if 0 < k < 8 else 0.0) for k in range(9)]
    p.lathe(GL, (0, 0, -r), (0, 0, r), prof, 14)
    for a in (35, 145):
        for s in (-1, 1):
            n0 = len(p.pieces)
            p.box(GL, (0.60, -0.07, -0.07), (0.7, 0.07, 0.07))
            p.transformed(apply(rot('y', -a)), n0)
            break
    return p


def orb_glow():
    p = Part('g_orb_halo', '動力の球が入ったときだけ出る、籠の外の光の輪（4 つに切れた細い弧。撃つ前との違いを形で見せる）。原点：球の中心')
    for a0, a1 in ((-22, 26), (34, 84), (96, 146), (154, 202)):
        ring_arc(p, GL, 0.84, 0.026, a0, a1, 5, 5)
        ring_arc(p, GL, 0.84, 0.026, a0, a1, 5, 5, plane='yz')
    return p


# ---------------------------------------------------------------- 弁の輪（r10。半径 0.9）

def valve_mount():
    p = Part('g_valve_mount', '大きな弁の輪の取付（b2_valve_big から輪を除いた物：壁の黒鉛の箱・長い軸・吊りの棒と、輪の後ろの真鍮の受けの盤）。'
             '輪の中心は壁から 1.4 m。原点：壁の面・輪の中心の高さ')
    p.cbox(G, (0, -0.06, 0.12), (0.7, 0.12, 0.62), 0.08)
    p.cyl(G, (0, -0.1, 0), (0, -1.26, 0), 0.12, 10)
    p.prism(B, ngon(0.42, 12), -1.3, -1.16, 'y')
    p.prism(G, ngon(0.3, 12), -1.325, -1.2, 'y')
    p.cyl(G, (0, -0.63, 0.05), (0, -0.63, 1.25), 0.07, 8)
    p.cbox(B, (0, -0.63, 0.14), (0.3, 0.3, 0.14), 0.04)
    return p


def valve_wheel():
    p = Part('g_valve_wheel', '弁の輪（外の半径 0.9 m = 撃つ当たりの半径）：赤く塗った輪と 4 本の腕（光らない塗装の赤 cloth）、真鍮の芯。撃つと 1 回転半まわる。原点：輪の中心')
    ring_arc(p, 'cloth', 0.83, 0.07, 0, 360, 28, 7)
    for k in range(4):
        n0 = len(p.pieces)
        p.box('cloth', (0.2, -0.045, -0.06), (0.8, 0.045, 0.06))
        p.cbox(B, (0.83, 0, 0), (0.2, 0.2, 0.2), 0.04)
        p.transformed(apply(rot('y', 90 * k + 45)), n0)
    p.prism(B, ngon(0.27, 12), -0.1, 0.09, 'y')
    return p


def valve_lamp():
    p = Part('g_valve_lamp', '弁の輪の芯の灯と腕の付け根の 4 つの灯（輪と一緒に回る）。切：暗い琥珀、入：明るい琥珀。原点：輪の中心')
    p.prism(GL, ngon(0.19, 12), -0.15, -0.08, 'y')
    for k in range(4):
        n0 = len(p.pieces)
        p.box(GL, (0.36, -0.075, -0.035), (0.62, -0.03, 0.035))
        p.transformed(apply(rot('y', 90 * k + 45)), n0)
    return p


# ---------------------------------------------------------------- ひび割れた壁（r12。幅 4・高さ 4・奥行き 1）

HUB = (-0.1, 1.95)
SILL = 0.05                               # 枠の下の敷居（当たり判定が無いので、足が埋まって見えない低さ）


def _crack_frame(p: Part):
    """枠（壊れても残る）：両脇と上の黒鉛、真鍮の留め。口の端から 0.2 m まで"""
    for sx in (-1, 1):
        x0, x1 = sorted((sx * 1.985, sx * 1.8))
        p.box(G, (x0, -0.47, 0.0), (x1, 0.47, 3.985))
        for z in (0.35, 1.5, 2.65, 3.7):
            xa, xb = sorted((sx * 1.985, sx * 1.76))
            p.box(B, (xa, -0.49, z - 0.13), (xb, -0.36, z + 0.13))
    p.box(G, (-1.8, -0.46, 3.78), (1.8, 0.46, 3.985))
    p.box(G, (-1.8, -0.46, 0.0), (1.8, 0.46, SILL))


def crack_wall():
    p = Part('g_crack_wall', 'ひび割れた壁 4×1×4（ドリルで壊す）：黒鉛の枠、白磁の板が真ん中の真鍮の輪（ブレイクドリルの印 mark_break_drill と同じ、輪から 3 本のひび）から'
             '割れて段違いになり、すき間に暗い奥が見える。原点：箱の底の中心、正面 +Z')
    _crack_frame(p)
    p.box(D, (-1.8, -0.365, SILL), (1.8, -0.2, 3.78))
    A0 = HUB
    pieces = [
        ([(-1.74, 3.72), (-1.74, 2.3), (-1.0, 2.05), A0, (-0.15, 2.55), (-0.55, 3.0), (-0.9, 3.72)], 0.03),
        ([(-0.9, 3.72), (-0.55, 3.0), (-0.15, 2.55), A0, (0.5, 2.5), (1.74, 2.75), (1.74, 3.72)], 0.0),
        ([A0, (0.55, 1.55), (0.9, 1.1), (1.74, 0.95), (1.74, 2.75), (0.5, 2.5)], -0.03),
        ([(0.9, 1.1), (1.25, 0.16), (1.74, 0.16), (1.74, 0.95)], 0.025),
        ([A0, (-0.5, 1.2), (-0.75, 0.16), (1.25, 0.16), (0.9, 1.1), (0.55, 1.55)], 0.01),
        ([(-1.74, 2.3), (-1.74, 0.16), (-0.75, 0.16), (-0.5, 1.2), A0, (-1.0, 2.05)], -0.02),
    ]
    for poly, dy in pieces:
        p.prism(I, inset(poly, 0.045), -0.44 + dy, -0.34, 'y')
    # 真ん中：印の真鍮の輪と芯
    ring_arc(p, B, 0.27, 0.055, 0, 360, 14, 6, y=-0.475)
    for k in range(len(p.pieces) - 1, len(p.pieces)):
        m, v, f, s = p.pieces[k]
        p.pieces[k] = (m, v + [HUB[0], 0.0, HUB[1]], f, s)
    p.prism(B, ngon(0.13, 8, at=HUB), -0.5, -0.4, 'y')
    return p


def crack_wall_lamp():
    p = Part('g_crack_wall_lamp', 'ひび割れた壁の印の琥珀の菱形 3 つ（ドリルで壊せる印）。原点は壁と同じ')
    for a in (90, 210, 330):
        n0 = len(p.pieces)
        p.prism(A, [(0.33, 0.0), (0.45, -0.06), (0.72, 0.0), (0.45, 0.06)], -0.51, -0.4, 'y')
        p.transformed(apply(rot('y', -a), (HUB[0], 0, HUB[1])), n0)
    return p


def crack_wall_broken():
    p = Part('g_crack_wall_broken', '壊れたひび割れた壁：残った枠と、縁から 0.35 m までのぎざぎざの白磁の板、床のがれき（高さ 0.3 m まで）、奥の暗い面。通り抜けられる。'
             '原点・向きは g_crack_wall と同じ')
    _crack_frame(p)
    # 縁に残った板（左・右・上）：口の端 2.0 m から 0.35 m まで
    left = [[(-1.8, 3.78), (-1.8, 3.05), (-1.66, 3.2), (-1.7, 3.42), (-1.3, 3.66), (-1.2, 3.78)],
            [(-1.8, 2.5), (-1.8, 1.35), (-1.68, 1.5), (-1.66, 1.95), (-1.7, 2.3)],
            [(-1.8, 1.0), (-1.8, 0.1), (-1.66, 0.1), (-1.66, 0.5), (-1.72, 0.8)]]
    right = [[(1.8, 3.78), (1.0, 3.78), (1.25, 3.66), (1.66, 3.5), (1.67, 3.1), (1.8, 2.85)],
             [(1.8, 2.3), (1.7, 2.15), (1.66, 1.7), (1.72, 1.4), (1.8, 1.25)],
             [(1.8, 0.95), (1.68, 0.8), (1.66, 0.3), (1.7, 0.1), (1.8, 0.1)]]
    top = [[(-0.7, 3.78), (-0.35, 3.68), (0.1, 3.66), (0.45, 3.78)]]
    for k, poly in enumerate(left + right + top):
        dy = (0.02, -0.02, 0.0)[k % 3]
        p.prism(I, poly, -0.42 + dy, -0.3, 'y')
        p.prism(G, inset(poly, 0.02), 0.1, 0.3, 'y')
    # がれき（敷居の高さと傾きを入れて、どれも床から 0.3 m まで）
    for x, y, a, s, h, m in ((-1.35, -0.5, 20, 0.62, 0.22, I), (1.25, -0.45, -30, 0.7, 0.2, I), (-0.5, -0.1, 50, 0.42, 0.14, I), (0.6, 0.15, 10, 0.5, 0.16, G),
                             (-1.2, 0.2, -15, 0.55, 0.2, G), (1.35, 0.25, 40, 0.5, 0.2, I), (0.15, -0.55, 65, 0.3, 0.1, I), (-0.85, -0.75, 5, 0.24, 0.08, I),
                             (0.75, -0.8, 35, 0.22, 0.07, G)):
        n0 = len(p.pieces)
        p.prism(m, [(-0.5 * s, -0.3 * s), (0.35 * s, -0.36 * s), (0.5 * s, 0.1 * s), (0.1 * s, 0.38 * s), (-0.45 * s, 0.25 * s)], 0.0, h)
        i = len(p.pieces) - 1
        m_, v, f, sm = p.pieces[i]
        v = v.copy()
        top_ = v[:, 2] > h * 0.5
        v[top_, 0] *= 0.72
        v[top_, 2] += 0.12 * v[top_, 0]
        p.pieces[i] = (m_, v, f, sm)
        p.transformed(apply(rot('z', a), (x, y, SILL if abs(x) < 1.78 and abs(y) < 0.46 else 0.0)), n0)
    # 奥の暗い面（壁の外の空が見えないように）
    p.box(D, (-1.8, 0.44, SILL), (1.8, 0.455, 3.78))
    return p


# ---------------------------------------------------------------- ボスの柱（r19 1.6×6×1.6 が 4 本）

def boss_pillar():
    p = Part('g_boss_pillar', 'ボスの広間の壊れる柱 1.6×1.6×6（b4_column と同じ作り：黒鉛の芯に白磁の覆い 3 段・真鍮の帯。輪郭は当たり判定ちょうど）。'
             '覆いの角が欠けて芯が見え、暗いひびが走る（もう傷んでいる＝壊れる柱）。原点：底の中心')
    hw = 0.8
    p.box(G, (-0.66, -0.66, 0.0), (0.66, 0.66, 5.9))
    c = 0.12
    full = [(-hw, -hw + c), (-hw + c, -hw), (hw - c, -hw), (hw, -hw + c), (hw, hw - c), (hw - c, hw), (-hw + c, hw), (-hw, hw - c)]
    # 段：足元（全部）、真ん中（角が 1 つ大きく欠ける）、上（別の角が欠ける）
    p.prism(I, full, 0.0, 1.3)
    bite1 = [(-hw, -hw + c), (-hw + c, -hw), (hw - 0.75, -hw), (hw - 0.62, -hw + 0.12), (hw - 0.12, -hw + 0.62), (hw, -hw + 0.8), (hw, hw - c), (hw - c, hw), (-hw + c, hw), (-hw, hw - c)]
    p.prism(I, bite1, 1.46, 2.3)
    p.prism(I, full, 2.33, 3.5)
    bite2 = [(x * -1, y * -1) for x, y in bite1]
    p.prism(I, bite2, 3.66, 4.45)
    p.prism(I, full, 4.48, 5.7)
    for z in (1.38, 3.58, 5.78):
        p.cbox(B, (0, 0, z), (1.52, 1.52, 0.14), 0.12)
    p.cbox(G, (0, 0, 5.93), (1.58, 1.58, 0.14), 0.12)
    # ひび（面から 2 cm の暗い稲妻。4 面とも、段の下から上へ）
    zig = [((-0.45, 0.0), (-0.3, 0.35), (-0.42, 0.62), (-0.12, 0.95), (-0.2, 1.17)), ((0.4, 0.05), (0.2, 0.4), (0.34, 0.7), (0.1, 1.05), (0.22, 1.22))]
    for k in range(4):
        n0 = len(p.pieces)
        for (pts, z0) in ((zig[k % 2], 2.33), (zig[(k + 1) % 2], 4.48), (zig[k % 2], 0.08)):
            w = 0.035
            for i in range(len(pts) - 1):
                (xa, za), (xb, zb) = pts[i], pts[i + 1]
                wa, wb = w * (1 - 0.18 * i), w * (1 - 0.18 * (i + 1))
                p.prism(D, [(xa - wa, z0 + za), (xa + wa, z0 + za), (xb + wb, z0 + zb), (xb - wb, z0 + zb)], -hw - 0.012, -hw + 0.03, 'y')
        p.transformed(apply(rot('z', 90 * k)), n0)
    return p


def boss_pillar_broken():
    p = Part('g_boss_pillar_broken', '壊れたボスの柱：床から 0.3 m までの根元（割れた黒鉛の芯と白磁の覆いの残り）と、まわり 1.5 m のがれき（高さ 0.28 m まで。歩いて越えられる）。'
             '原点：底の中心')
    p.box(G, (-0.6, -0.6, 0.0), (0.6, 0.6, 0.16))
    for x0, x1, y0, y1, h in ((-0.6, -0.15, -0.6, 0.1, 0.27), (0.1, 0.6, -0.2, 0.6, 0.23), (-0.4, 0.05, 0.2, 0.6, 0.2)):
        p.box(G, (x0, y0, 0.1), (x1, y1, h))
    for a, h in ((0, 0.28), (90, 0.16), (180, 0.24), (270, 0.2)):
        n0 = len(p.pieces)
        p.prism(IS, [(-0.72, 0.0), (0.68, 0.0), (0.66, h * 0.7), (0.3, h), (0.05, h * 0.55), (-0.3, h * 0.9), (-0.7, h * 0.5)], -0.8, -0.62, 'y')
        p.transformed(apply(rot('z', a)), n0)
    for x, y, a, s, h, m in ((1.25, 0.35, 25, 0.75, 0.24, I), (-1.15, -0.55, -40, 0.65, 0.2, I), (0.35, 1.3, 70, 0.6, 0.22, I), (-0.6, 1.15, 10, 0.4, 0.13, G),
                             (0.75, -1.2, -20, 0.5, 0.18, I), (-1.35, 0.55, 50, 0.35, 0.1, G), (1.4, -0.65, 5, 0.3, 0.1, IS), (-0.35, -1.45, 80, 0.32, 0.09, IS)):
        n0 = len(p.pieces)
        p.prism(m, [(-0.5 * s, -0.3 * s), (0.35 * s, -0.36 * s), (0.5 * s, 0.1 * s), (0.1 * s, 0.38 * s), (-0.45 * s, 0.25 * s)], 0.0, h)
        m_, v, f, sm = p.pieces[-1]
        v = v.copy()
        top_ = v[:, 2] > h * 0.5
        v[top_, 0] *= 0.72
        v[top_, 2] += 0.1 * v[top_, 0]
        p.pieces[-1] = (m_, v, f, sm)
        p.transformed(apply(rot('z', a), (x, y, 0.0)), n0)
    return p


# ---------------------------------------------------------------- 町の訓練場の残骸（調べると片付く）

def scrap_bundle():
    p = Part('g_scrap', '片付ける残骸の束 1.1×0.8×0.28（黒鉛の板・白磁のかけら・管・歯車。低い）。調べると消える。原点：底の中心')
    p.box(G, (-0.5, -0.34, 0.0), (0.42, 0.3, 0.07))
    n0 = len(p.pieces)
    p.cbox(I, (0, 0, 0.11), (0.62, 0.4, 0.07), 0.06)
    p.transformed(apply(rot('z', 24), (-0.12, 0.02, 0)), n0)
    p.cyl(P, (-0.42, 0.24, 0.2), (0.5, -0.06, 0.2), 0.06, 8)
    p.cyl(B, (0.1, 0.06, 0.2), (0.22, 0.02, 0.2), 0.078, 8)
    n0 = len(p.pieces)
    pts = []
    for k in range(8):
        a = 2 * math.pi * k / 8
        for da, r in ((-0.18, 0.2), (0.18, 0.2), (0.3, 0.155), (2 * math.pi / 8 - 0.3, 0.155)):
            pts.append((r * math.cos(a + da), r * math.sin(a + da)))
    p.prism(B, pts, 0.0, 0.05)
    p.transformed(apply(rot('x', 12), (0.3, -0.24, 0.12)), n0)
    n0 = len(p.pieces)
    p.cbox(I, (0, 0, 0.05), (0.3, 0.2, 0.1), 0.05)
    p.transformed(apply(rot('z', -35), (-0.42, -0.36, 0.0)), n0)
    return p


def scrap_mark():
    p = Part('g_scrap_lamp', '片付ける残骸の束の小さな琥珀の灯（調べられる印）。原点は g_scrap と同じ')
    p.cyl(A, (-0.2, -0.2, 0.14), (-0.2, -0.2, 0.26), 0.05, 8)
    return p


PARTS = [
    piston_5, piston_5_base, lambda: deck_lamp('g_piston_5_lamp', 5.0, 5.0, 0.5),
    lambda: arm_deck('g_arm_35', 3.5, 3.5, 0.4, 2.75), lambda: arm_base('g_arm_35_base', 3.5, 2.75, -2.0, 3.95), lambda: deck_lamp('g_arm_35_lamp', 3.5, 3.5, 0.4),
    lambda: arm_deck('g_arm_4', 4.0, 4.0, 0.5, 3.0), lambda: arm_base('g_arm_4_base', 4.0, 3.0, -1.88, 3.35), lambda: deck_lamp('g_arm_4_lamp', 4.0, 4.0, 0.5),
    pinion, shaft_5, shaft_5_base, lambda: deck_lamp('g_shaft_5_lamp', 5.0, 4.42, 0.4), shaft_gear,
    lambda: door_leaf('g_door_4', 4.0), lambda: door_leaf('g_door_5', 5.0), door_leaf_lamp, door_frame, door_frame_lamp,
    lambda: _seal_leaf('g_seal_side', True), lambda: _seal_leaf('g_seal_top', False), lambda: _seal_lamp('g_seal_side_lamp', True),
    lambda: _seal_lamp('g_seal_top_lamp', False), seal_frame, seal_frame_lamp, furnace, furnace_lamp,
    orb_cage, orb_ball, orb_glow, valve_mount, valve_wheel, valve_lamp,
    crack_wall, crack_wall_lamp, crack_wall_broken, boss_pillar, boss_pillar_broken, scrap_bundle, scrap_mark,
]
