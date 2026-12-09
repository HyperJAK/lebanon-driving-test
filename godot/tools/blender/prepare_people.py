"""Convert Quaternius Ultimate Modular Men/Women characters (CC0) into small game GLBs for pedestrians.
Keeps only the street-friendly outfits and the Walk / Idle / Idle_Neutral / Wave / Interact clips.
Run: blender -b --factory-startup --python tools/blender/prepare_people.py -- assets/people assets/peds"""
import bpy, os, sys, glob

KEEP_ANIMS = {'Walk', 'Idle', 'Idle_Neutral', 'Wave', 'Interact'}
PICK = {  # pack folder keyword -> outfits
    'Men': ['Casual_2', 'Casual_Hoodie', 'Suit', 'Worker', 'Beach', 'Farmer'],
    'Women': ['Casual', 'Formal', 'Suit', 'Worker', 'Punk'],
}

src, dst = sys.argv[sys.argv.index('--') + 1:][:2]
os.makedirs(dst, exist_ok=True)
for pack, names in PICK.items():
    folder = [d for d in glob.glob(os.path.join(src, '*')) if os.path.isdir(d) and (' ' + pack) in os.path.basename(d).replace('-', ' ')][0]
    for n in names:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=os.path.join(folder, 'Individual Characters', 'glTF', n + '.gltf'))
        for a in list(bpy.data.actions):
            if a.name.split('|')[-1] not in KEEP_ANIMS:
                bpy.data.actions.remove(a)
        for o in bpy.data.objects:   # drop NLA strips that pointed at removed actions
            if o.animation_data:
                for t in list(o.animation_data.nla_tracks):
                    if not t.strips or any(s.action is None for s in t.strips):
                        o.animation_data.nla_tracks.remove(t)
        h = max((o.matrix_world @ v.co).z for o in bpy.data.objects if o.type == 'MESH' for v in o.data.vertices)
        out = os.path.join(dst, ('m_' if pack == 'Men' else 'w_') + n.lower() + '.glb')
        bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_animation_mode='ACTIONS')
        print('PERSON', out, 'height %.2f' % h, 'anims', sorted(a.name for a in bpy.data.actions))
