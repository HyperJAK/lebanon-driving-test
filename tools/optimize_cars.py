"""Make downloaded car models game-ready: shrink textures (big VRAM saver), re-encode opaque PNGs as JPEG.
Originals in assets/cars/ are not modified; output goes to assets/cars/game/<id>.glb.

Usage:  python tools/optimize_cars.py            (uses the MODELS table below)
Add a car: put the downloaded .glb in assets/cars/, add a line to MODELS, run again.
"""
import io, json, struct, sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent / 'assets' / 'cars'
# id -> (source file, max texture size)
MODELS = {
    'picanto':    ('2024_kia_picanto_gt-line.glb', 1024),
    'picanto_mk1': ('kia_picanto_mk1_2003-2011.glb', 1024),
    'hatch':      ('2008_toyota_vitz_rs_cvt_npc91.glb', 1024),
    'sedan':      ('2014_toyota_corolla_e180_eu_with_interior.glb', 1024),
    'taxi':       ('mercedes_benz_w123.glb', 1024),
    'sclass':     ('mercedes_s-class.glb', 1024),
    'pickup':     ('toyota_hilux_1983.glb', 2048),
    'suv':        ('toyota_land_cruiser_j200_2017.glb', 1024),
}

def read_glb(p):
    b = p.read_bytes()
    assert b[:4] == b'glTF', 'not a GLB'
    jlen = struct.unpack('<I', b[12:16])[0]
    j = json.loads(b[20:20 + jlen])
    off = 20 + jlen
    blen = struct.unpack('<I', b[off:off + 4])[0]
    return j, b[off + 8:off + 8 + blen]

def write_glb(p, j, bin_):
    js = json.dumps(j, separators=(',', ':')).encode()
    js += b' ' * (-len(js) % 4)
    bin_ += b'\0' * (-len(bin_) % 4)
    total = 12 + 8 + len(js) + 8 + len(bin_)
    p.write_bytes(struct.pack('<III', 0x46546C67, 2, total) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(bin_), 0x004E4942) + bin_)

def shrink(data, mime, max_size):
    im = Image.open(io.BytesIO(data))
    if im.mode == 'P': im = im.convert('RGBA')
    if max(im.size) > max_size:
        s = max_size / max(im.size)
        im = im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS)
    has_alpha = im.mode in ('RGBA', 'LA') and im.getchannel('A').getextrema()[0] < 255
    out = io.BytesIO()
    if has_alpha:
        im.save(out, 'PNG', optimize=True); return out.getvalue(), 'image/png'
    im.convert('RGB').save(out, 'JPEG', quality=88); return out.getvalue(), 'image/jpeg'

def optimize(src, dst, max_size):
    j, old = read_glb(src)
    views = j.get('bufferViews', [])
    images = {img['bufferView']: img for img in j.get('images', []) if 'bufferView' in img}
    new = bytearray()
    for i, v in enumerate(views):
        data = old[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']]
        if i in images:
            data, mime = shrink(data, images[i].get('mimeType', 'image/png'), max_size)
            images[i]['mimeType'] = mime
        new += b'\0' * (-len(new) % 4)
        v['byteOffset'] = len(new); v['byteLength'] = len(data)
        new += data
    j['buffers'] = [{'byteLength': len(new)}]
    write_glb(dst, j, bytes(new))
    print(f'{dst.name}: {src.stat().st_size / 1e6:.1f} MB -> {dst.stat().st_size / 1e6:.1f} MB')

if __name__ == '__main__':
    (ROOT / 'game').mkdir(exist_ok=True)
    for cid, (fname, size) in MODELS.items():
        src = ROOT / fname
        if not src.exists(): print('missing', fname); continue
        optimize(src, ROOT / 'game' / f'{cid}.glb', size)
