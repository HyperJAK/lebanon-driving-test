"""OpenStreetMap + elevation -> compact map data for the Godot world builder.

  python tools/map/build_map.py world/source/dekwaneh.osm world/maps/dekwaneh
Writes:  map.json  (roads, buildings, areas, points in local metres)
         height.bin (float32 grid, row-major, north->south) described in map.json["terrain"]
Local frame: origin = area centre, x = east, z = south (Godot: -Z is north), y = height above sea level.
Terrain is smoothed and flattened under roads so cars drive on a clean surface.
"""
import json, math, os, sys, glob, random
import xml.etree.ElementTree as ET
from PIL import Image

ROAD = {  # class: (width m, lanes, has sidewalks)
    'motorway': (16, 4, False), 'trunk': (14, 4, False), 'primary': (11, 3, True), 'secondary': (9, 2, True),
    'tertiary': (8, 2, True), 'unclassified': (6.5, 2, True), 'residential': (6.5, 2, True), 'living_street': (5, 1, True),
    'service': (4.5, 1, False), 'pedestrian': (5, 0, False),
    'motorway_link': (6, 1, False), 'trunk_link': (6, 1, False), 'primary_link': (6, 1, False), 'secondary_link': (6, 1, False), 'tertiary_link': (6, 1, False),
}
CELL = 4.0  # terrain grid spacing (m)


def main(osm_path, out_dir):
    root = ET.parse(osm_path).getroot()
    b = root.find('bounds')
    minlat, minlon, maxlat, maxlon = (float(b.get(k)) for k in ('minlat', 'minlon', 'maxlat', 'maxlon'))
    lat0, lon0 = (minlat + maxlat) / 2, (minlon + maxlon) / 2
    kx, kz = 111320 * math.cos(math.radians(lat0)), 110540
    proj = lambda lat, lon: ((lon - lon0) * kx, -(lat - lat0) * kz)
    nodes = {n.get('id'): (float(n.get('lat')), float(n.get('lon')), {t.get('k'): t.get('v') for t in n.findall('tag')}) for n in root.findall('node')}
    ways = []
    for w in root.findall('way'):
        refs = [nd.get('ref') for nd in w.findall('nd') if nd.get('ref') in nodes]
        ways.append((w.get('id'), refs, {t.get('k'): t.get('v') for t in w.findall('tag')}))
    W, H = (maxlon - minlon) * kx, (maxlat - minlat) * kz
    # ---- terrain from terrarium tiles
    src_dir = os.path.dirname(osm_path)
    nx, nz = int(W / CELL) + 1, int(H / CELL) + 1
    hgrid = [[elev(src_dir, *latlon(i * CELL - W / 2, j * CELL - H / 2, lat0, lon0, kx, kz)) for i in range(nx)] for j in range(nz)]
    missing = sorted({k for k, v in _tiles.items() if v is None})
    if missing:
        raise SystemExit('missing elevation tiles (zoom 15 x,y): %s - download them into %s first' % (missing, src_dir))
    hgrid = blur(hgrid, 5)   # SRTM is noisy at this scale: smooth hills, no bumps
    hroad = blur(hgrid, 8)   # one smooth road-height field shared by all roads, so junctions always agree
    sample = lambda x, z: bilinear(hgrid, (x + W / 2) / CELL, (z + H / 2) / CELL)
    road_h = lambda x, z: bilinear(hroad, (x + W / 2) / CELL, (z + H / 2) / CELL)
    # ---- roads
    roads = []
    road_refs = []          # original OSM node ids per kept road, for junction detection
    for wid, refs, t in ways:
        hw = t.get('highway')
        if hw not in ROAD or len(refs) < 2 or t.get('area') == 'yes':
            continue
        width, lanes, walk = ROAD[hw]
        if 'lanes' in t:
            try:
                lanes = int(t['lanes']); width = max(width, lanes * 3.3)
            except ValueError:
                pass
        refs = [r for r in refs if abs(proj(*nodes[r][:2])[0]) < W / 2 - 4 and abs(proj(*nodes[r][:2])[1]) < H / 2 - 4]
        if len(refs) < 2:
            continue   # keep only the part inside the map (outside there is no elevation data)
        pts = resample([proj(*nodes[r][:2]) for r in refs], 4.0)
        ys = [road_h(x, z) for x, z in pts]
        roads.append({'id': wid, 'class': hw, 'name': t.get('name:en') or t.get('name', ''), 'w': width, 'lanes': lanes,
                      'oneway': t.get('oneway') in ('yes', '1') or hw.endswith('_link') and t.get('oneway') != 'no',
                      'walk': walk, 'bridge': t.get('bridge') == 'yes', 'roundabout': t.get('junction') == 'roundabout',
                      'maxspeed': t.get('maxspeed', ''), 'pts': [[round(x, 2), round(y, 2), round(z, 2)] for (x, z), y in zip(pts, ys)]})
        road_refs.append(refs)
    # junctions: OSM nodes used by 2+ roads (or twice by one), with the resampled point index on each road
    use = {}
    for ri, refs in enumerate(road_refs):
        for nid in set(refs):
            use.setdefault(nid, []).append(ri)
    junctions = []
    for nid, rs in use.items():
        if len(rs) < 2:
            continue
        x, z = proj(*nodes[nid][:2])
        legs = []
        for ri in rs:
            pts_r = roads[ri]['pts']
            k = min(range(len(pts_r)), key=lambda i: (pts_r[i][0] - x) ** 2 + (pts_r[i][2] - z) ** 2)
            legs.append([ri, k])
        junctions.append({'x': round(x, 2), 'z': round(z, 2), 'legs': legs, 'signals': nodes[nid][2].get('highway') == 'traffic_signals'})
    # flatten terrain under/near roads (cut and fill), bridges excluded.
    # Each road segment only visits the grid cells around it (fast).
    best_w = [[0.0] * nx for _ in range(nz)]
    target = [[0.0] * nx for _ in range(nz)]
    for r in roads:
        if r['bridge']:
            continue
        half = r['w'] / 2 + (3.5 if r['walk'] else 1.5)
        reach = half + 14
        for a, b in zip(r['pts'], r['pts'][1:]):
            i0 = max(0, int((min(a[0], b[0]) - reach + W / 2) / CELL)); i1 = min(nx - 1, int((max(a[0], b[0]) + reach + W / 2) / CELL) + 1)
            j0 = max(0, int((min(a[2], b[2]) - reach + H / 2) / CELL)); j1 = min(nz - 1, int((max(a[2], b[2]) + reach + H / 2) / CELL) + 1)
            vx, vz = b[0] - a[0], b[2] - a[2]
            l2 = vx * vx + vz * vz or 1e-9
            for j in range(j0, j1 + 1):
                z = j * CELL - H / 2
                for i in range(i0, i1 + 1):
                    x = i * CELL - W / 2
                    t = max(0.0, min(1.0, ((x - a[0]) * vx + (z - a[2]) * vz) / l2))
                    d = math.hypot(x - a[0] - vx * t, z - a[2] - vz * t)
                    if d >= reach:
                        continue
                    wgt = 1.0 if d < half else 0.5 + 0.5 * math.cos(math.pi * (d - half) / 14)   # gentle embankments
                    if wgt > best_w[j][i]:
                        best_w[j][i] = wgt
                        target[j][i] = hroad[j][i] - 0.05
    for j in range(nz):
        for i in range(nx):
            w = best_w[j][i]
            if w > 0:
                hgrid[j][i] = hgrid[j][i] * (1 - w) + target[j][i] * w
    # ---- buildings (procedural Lebanese apartment heights when untagged)
    buildings = []
    for wid, refs, t in ways:
        if 'building' not in t or len(refs) < 4:
            continue
        poly = [proj(*nodes[r][:2]) for r in refs[:-1]]
        area = abs(sum(poly[i][0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * poly[i][1] for i in range(len(poly)))) / 2
        if area < 12:
            continue
        rnd = random.Random(int(wid))
        if 'building:levels' in t:
            levels = int(float(t['building:levels']))
        elif 'height' in t:
            levels = max(1, int(float(t['height'].split()[0]) / 3.1))
        else:
            kind = t['building']
            levels = rnd.choice([1, 2]) if kind in ('garage', 'shed', 'roof', 'kiosk') or area < 40 else (
                rnd.choice([3, 4, 5, 6, 6, 7, 8, 9, 10]) if area > 150 else rnd.choice([2, 3, 4, 4, 5]))
        base = min(sample(x, z) for x, z in poly)
        buildings.append({'id': wid, 'kind': t['building'], 'levels': levels, 'base': round(base, 2),
                          'poly': [[round(x, 2), round(z, 2)] for x, z in ensure_ccw(poly)], 'seed': rnd.randint(0, 9999)})
    # ---- areas and points
    areas = []
    for wid, refs, t in ways:
        kind = t.get('landuse') or t.get('natural') or t.get('leisure')
        if kind and 'building' not in t and len(refs) > 3 and refs[0] == refs[-1]:
            areas.append({'kind': kind, 'poly': [[round(c, 2) for c in proj(*nodes[r][:2])] for r in refs[:-1]]})
    points = []
    for nid, (lat, lon, t) in nodes.items():
        k = t.get('highway') or (t.get('natural') == 'tree' and 'tree')
        if k in ('traffic_signals', 'stop', 'give_way', 'crossing', 'tree'):
            x, z = proj(lat, lon)
            points.append({'kind': k, 'x': round(x, 2), 'z': round(z, 2)})
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, 'height.bin'), 'wb') as f:
        import array
        array.array('f', [v for row in hgrid for v in row]).tofile(f)
    meta = {'origin': {'lat': lat0, 'lon': lon0}, 'size': [round(W, 1), round(H, 1)],
            'terrain': {'nx': nx, 'nz': nz, 'cell': CELL, 'x0': -W / 2, 'z0': -H / 2, 'file': 'height.bin'},
            'roads': roads, 'junctions': junctions, 'buildings': buildings, 'areas': areas, 'points': points,
            'attribution': 'Map data (c) OpenStreetMap contributors (ODbL). Elevation: AWS Terrain Tiles.'}
    json.dump(meta, open(os.path.join(out_dir, 'map.json'), 'w'), separators=(',', ':'))
    print(f'map {W:.0f}x{H:.0f} m, {len(junctions)} junctions, {len(roads)} roads, {len(buildings)} buildings, {len(areas)} areas, {len(points)} points, terrain {nx}x{nz}')


# ---------------------------------------------------------------- helpers
_tiles = {}

def latlon(x, z, lat0, lon0, kx, kz):
    return lat0 - z / kz, lon0 + x / kx

def elev(src_dir, lat, lon, zoom=15):
    n = 2 ** zoom
    fx = (lon + 180) / 360 * n
    fy = (1 - math.log(math.tan(math.radians(lat)) + 1 / math.cos(math.radians(lat))) / math.pi) / 2 * n
    tx, ty = int(fx), int(fy)
    key = (tx, ty)
    if key not in _tiles:
        p = os.path.join(src_dir, f'terrarium_{zoom}_{tx}_{ty}.png')
        _tiles[key] = Image.open(p).convert('RGB').load() if os.path.exists(p) else None
    px = _tiles[key]
    if px is None:
        return 0.0
    r, g, b = px[min(255, int((fx - tx) * 256)), min(255, int((fy - ty) * 256))]
    return r * 256 + g + b / 256 - 32768

def blur(g, it):
    nz, nx = len(g), len(g[0])
    for _ in range(it):
        g = [[sum(g[max(0, min(nz - 1, j + dj))][max(0, min(nx - 1, i + di))] for dj in (-1, 0, 1) for di in (-1, 0, 1)) / 9 for i in range(nx)] for j in range(nz)]
    return g

def bilinear(g, fx, fz):
    nz, nx = len(g), len(g[0])
    fx, fz = max(0, min(nx - 1.001, fx)), max(0, min(nz - 1.001, fz))
    i, j = int(fx), int(fz); u, v = fx - i, fz - j
    return (g[j][i] * (1 - u) + g[j][i + 1] * u) * (1 - v) + (g[j + 1][i] * (1 - u) + g[j + 1][i + 1] * u) * v

def resample(pts, step):
    out = [pts[0]]
    for a, b in zip(pts, pts[1:]):
        d = math.dist(a, b); n = max(1, int(d / step))
        out += [(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(1, n + 1)]
    return out

def smooth(ys, k):
    return [sum(ys[max(0, i - k):i + k + 1]) / len(ys[max(0, i - k):i + k + 1]) for i in range(len(ys))]

def nearest(pts, x, z):
    best, by = 1e9, 0
    for a, b in zip(pts, pts[1:]):
        vx, vz = b[0] - a[0], b[2] - a[2]
        l2 = vx * vx + vz * vz or 1e-9
        t = max(0, min(1, ((x - a[0]) * vx + (z - a[2]) * vz) / l2))
        d = math.hypot(x - a[0] - vx * t, z - a[2] - vz * t)
        if d < best:
            best, by = d, a[1] + (b[1] - a[1]) * t
    return best, by

def ensure_ccw(poly):  # counter-clockwise seen from above (x east, z south)
    s = sum(poly[i][0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * poly[i][1] for i in range(len(poly)))
    return poly if s < 0 else poly[::-1]


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
