"""the finished maps as the game's textures: their tone, then BLP2/DXT1 (2048 x 2048, the picture its upper 2048 x 1365)
python3 make.py <GussoMap folder>"""
import os, sys
import numpy as np
from PIL import Image
from bc1 import blp
FLOORS = {'HyjalSummit': 'hyjal.png', 'HyjalUndergrove': 'under.png', 'HyjalAntechamber': 'ante.png', 'HyjalPinnacle': 'pinnacle.png', 'BarrowDeeps': 'barrow1.png', 'BarrowPrison': 'barrow2.png'}
def tone(im):
    # (a little lighter and more lively: on the screen they're looked at small, on a dark window)
    a = np.asarray(im.convert('RGB')).astype(np.float32); b = 255 * (a / 255) ** .85; l = b.mean(2, keepdims=True); return Image.fromarray(np.clip(l + (b - l) * 1.06 + .5, 0, 255).astype(np.uint8))
if __name__ == '__main__':
    out = os.path.join(sys.argv[1], 'Media', 'Raids'); os.makedirs(out, exist_ok=True)
    for name, src in FLOORS.items():
        im = tone(Image.open(src)); assert im.size == (2048, 1365); n, e = blp(os.path.join(out, name + '.blp'), im, (2048, 2048)); print(f'{name}.blp {n} bytes, off by {e:.2f} of 255 (rms)')
