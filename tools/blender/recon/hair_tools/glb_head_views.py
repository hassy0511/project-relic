"""ゲームの GLB の頭を、頭の拡大の絵と同じ向き・縮尺（align.py の CEN・W）の正射影で描く（Cycles）。solidity.py・edgeprof.py で
絵と比べる（W1_ハル再構築の結果.md 11.2 の外形の凸さ・後ろの縁の差はこれで測った。H1 の版で 9.8 の表と同じ値が出る）。
usage: .venv-blender/bin/python tools/blender/recon/hair_tools/glb_head_views.py GLB OUTDIR [views]
  views はカンマ区切り（既定 side_right,back,front_right45,top,front）。OUTDIR はリポジトリからの相対でもよい"""
import os
import sys
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..', '..', '..'))
for p in (os.path.join(REPO, 'tools', 'blender'), os.path.join(REPO, 'tools', 'blender', 'recon'), HERE):
    sys.path.insert(0, p)
import numpy as np  # noqa: E402
from recon import review as RV  # noqa: E402
from align import W  # noqa: E402

AZ = {'side_right': 90, 'back': 180, 'front_right45': 45, 'front': 0, 'back_left45': -135}
C0 = (0.0, 0.035, 1.37)   # hair_preview.py と同じ中心（align.CEN は この点の画像の横の値）


def main() -> None:
    glb, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    views = (sys.argv[3] if len(sys.argv) > 3 else 'side_right,back,front_right45,top,front').split(',')
    os.chdir(REPO)
    os.makedirs(out, exist_ok=True)
    S = RV.Scene(glb, 16)
    S.rest()
    S.show_blade(False)
    S.show_gun(True)
    for vn in views:
        if vn == 'top':
            d, r = np.array([0, 0, -1.0]), np.array([1.0, 0, 0])
        else:
            d, r = RV.az_dirs(AZ[vn], 0)
        S.render(C0, d, r, W, 640, os.path.join(out, vn + '.png'))
    print('done')


if __name__ == '__main__':
    main()
