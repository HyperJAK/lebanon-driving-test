class_name Pedestrians
extends Node3D
## People walking the sidewalks of an OsmWorld: simple articulated figures (legs and arms swing), varied
## clothes and skin tones, some stopping to wait or chat. They stay near the player: anyone far away and out
## of sight is moved to another sidewalk nearby that the player can't see, so nobody pops in or out in view.
## Zebra crossings have their own crossing pedestrians (TrafficSystem.Zebra).

## Animated people (Quaternius Ultimate Modular Men/Women, CC0) converted by tools/blender/prepare_people.py.
## If the files are missing the simple block figures below are used instead.
const MODELS := ["m_casual_2", "m_casual_hoodie", "m_suit", "m_worker", "m_beach", "m_farmer",
	"w_casual", "w_formal", "w_suit", "w_worker", "w_punk"]
const SKIN_TONES := ["e8b98f", "d9a066", "c68642", "a8693a", "8d5524", "f1c9a5"]
static var _scenes: Array = []
static var _flat := {}          # model file -> its single-surface mesh
static var _person_mat: ShaderMaterial

const TOPS := ["f2f2ee", "1f2833", "3d5a80", "8d1c1c", "556b2f", "c9a66b", "2b2b2b", "6c757d", "e5989b", "264653"]
const BOTTOMS := ["1d3557", "2b2d42", "3a3a3a", "6b4f3a", "a8a8a0", "14213d"]
const SKIN := ["f1c27d", "e0ac69", "c68642", "8d5524", "ffdbac"]
const HAIR := ["1a1110", "2e1d14", "4a3222", "6b6b6b", "0d0d0d"]

var world: OsmWorld
var traffic: TrafficSystem
var people: Array = []        # {node, parts, road, d, side, off, dir, speed, wait, phase}
var _rng := RandomNumberGenerator.new()
static var _mats := {}
static var _meshes := {}
var _roads: Array = []        # roads with sidewalks
var _t := 0.0
var _tick := 0

func build(w: OsmWorld, t: TrafficSystem, count: int) -> void:
	world = w; traffic = t
	_rng.seed = 11
	for ri in world.data.roads.size():
		var r: Dictionary = world.data.roads[ri]
		if r.walk and traffic.roads[ri].len > 25.0: _roads.append(ri)
	if _roads.is_empty(): return
	for i in count:
		var p := _make_person()
		people.append(p)
		_place(p, true)

static func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new(); m.radius = r; m.height = h; m.radial_segments = 10; m.rings = 4
	return m

static func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new(); m.radius = r; m.height = r * 2.0; m.radial_segments = 12; m.rings = 6
	return m

static func _mat(hex: String) -> StandardMaterial3D:
	if not _mats.has(hex):
		var m := StandardMaterial3D.new(); m.albedo_color = Color(hex); m.roughness = 0.85
		_mats[hex] = m
	return _mats[hex]

static func _part(parent: Node3D, mesh: String, mat: Material, pos: Vector3, pivot := Vector3.ZERO) -> Node3D:
	# pivot: joint position; the mesh hangs below it (legs from the hip, arms from the shoulder)
	var j := Node3D.new(); j.position = pivot if pivot != Vector3.ZERO else pos
	var mi := MeshInstance3D.new(); mi.mesh = _meshes[mesh]; mi.material_override = mat
	mi.position = pos - j.position
	j.add_child(mi); parent.add_child(j)
	return j

func _make_person() -> Dictionary:
	var f := Pedestrians.figure(_rng)
	add_child(f.node)
	return {"node": f.node, "parts": f.parts, "road": 0, "d": 0.0, "side": 1.0, "off": 0.0, "dir": 1.0,
		"speed": _rng.randf_range(1.0, 1.5), "wait": 0.0, "phase": _rng.randf() * TAU}

## A person (collision body in group "pedestrian"): an animated character model, or a block figure with
## swinging limbs if the models aren't there. Also used at zebra crossings.
static func figure(rng: RandomNumberGenerator) -> Dictionary:
	if _scenes.is_empty():
		for n in MODELS:
			var path := "res://assets/peds/%s.glb" % n
			if ResourceLoader.exists(path): _scenes.append(load(path))
		if _scenes.is_empty(): _scenes.append(null)
	if _scenes[0] != null:
		return _model_figure(rng)
	return _block_figure(rng)

static func _model_figure(rng: RandomNumberGenerator) -> Dictionary:
	var body := AnimatableBody3D.new()
	body.add_to_group("pedestrian")
	body.sync_to_physics = false
	var cs := CollisionShape3D.new(); var sh := CapsuleShape3D.new(); sh.radius = 0.25; sh.height = 1.7
	cs.shape = sh; cs.position.y = 0.85; body.add_child(cs)
	var model: Node3D = _scenes[rng.randi() % _scenes.size()].instantiate()
	model.scale = Vector3.ONE * rng.randf_range(0.86, 0.97)      # the models are ~1.86 m tall
	body.add_child(model)
	_flatten(model, Color(SKIN_TONES[rng.randi() % SKIN_TONES.size()]))
	var ap: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	for a in ["Walk", "Idle", "Idle_Neutral"]:
		if ap.has_animation(a): ap.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	ap.play("Idle")
	ap.seek(rng.randf() * 2.0, true)
	return {"node": body, "parts": {"anim": ap, "idle": "Idle" if rng.randf() < 0.5 else "Idle_Neutral"}}

## A model comes as four meshes with a dozen flat-coloured materials. Drawn as one surface instead, with the
## colours in the vertices and the skin tone set per person.
static func _flatten(model: Node3D, tone: Color) -> void:
	var key := model.scene_file_path
	var all := model.find_children("*", "MeshInstance3D", true, false)
	if not _flat.has(key):
		var surfaces := []
		for mi in all:
			if mi.name == "Pistol": continue                # the suit model comes armed
			for i in mi.mesh.get_surface_count():
				var arr: Array = mi.mesh.surface_get_arrays(i)
				var m: StandardMaterial3D = mi.mesh.surface_get_material(i)
				var c := m.albedo_color
				c.a = 1.0
				if m.resource_name.begins_with("Skin"): c.a = 0.42 if m.resource_name == "Skin_Darker" else 0.5
				var cols := PackedColorArray(); cols.resize(arr[Mesh.ARRAY_VERTEX].size()); cols.fill(c)
				arr[Mesh.ARRAY_COLOR] = cols
				surfaces.append(arr)
		_flat[key] = MeshUtil.join(surfaces, [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS])
	if _person_mat == null:
		_person_mat = ShaderMaterial.new()
		_person_mat.shader = load("res://world/shaders/person.gdshader")
	var body: MeshInstance3D = all[0]
	body.mesh = _flat[key]
	for i in body.get_surface_override_material_count(): body.set_surface_override_material(i, null)
	body.material_override = _person_mat
	body.set_instance_shader_parameter("skin", tone)
	body.visibility_range_end = 200.0
	for mi in all.slice(1): mi.free()

static func _block_figure(rng: RandomNumberGenerator) -> Dictionary:
	if _meshes.is_empty():
		_meshes = {"torso": _capsule(0.17, 0.62), "leg": _capsule(0.075, 0.86), "arm": _capsule(0.055, 0.66),
			"head": _sphere(0.11), "hair": _sphere(0.115)}
	var body := AnimatableBody3D.new()
	body.add_to_group("pedestrian")
	body.sync_to_physics = false
	var cs := CollisionShape3D.new(); var sh := CapsuleShape3D.new(); sh.radius = 0.25; sh.height = 1.7
	cs.shape = sh; cs.position.y = 0.85; body.add_child(cs)
	var top := _mat(TOPS[rng.randi() % TOPS.size()])
	var bottom := _mat(BOTTOMS[rng.randi() % BOTTOMS.size()])
	var skin := _mat(SKIN[rng.randi() % SKIN.size()])
	var fig := Node3D.new(); fig.scale = Vector3.ONE * rng.randf_range(0.9, 1.08); body.add_child(fig)
	var parts := {
		"legL": _part(fig, "leg", bottom, Vector3(0.1, 0.45, 0), Vector3(0.1, 0.88, 0)),
		"legR": _part(fig, "leg", bottom, Vector3(-0.1, 0.45, 0), Vector3(-0.1, 0.88, 0)),
		"armL": _part(fig, "arm", top, Vector3(0.24, 1.12, 0), Vector3(0.24, 1.42, 0)),
		"armR": _part(fig, "arm", top, Vector3(-0.24, 1.12, 0), Vector3(-0.24, 1.42, 0)),
	}
	_part(fig, "torso", top, Vector3(0, 1.2, 0))
	_part(fig, "head", skin, Vector3(0, 1.64, 0.01))
	if rng.randf() < 0.85: _part(fig, "hair", _mat(HAIR[rng.randi() % HAIR.size()]), Vector3(0, 1.67, -0.015))
	return {"node": body, "parts": parts}

## Walk cycle: amp 0 = standing. Models play Walk / Idle; block figures swing their limbs.
## dt: time since the last call (models are posed only here, so far-away people cost less).
static func animate(parts: Dictionary, phase: float, amp: float, speed := 1.3, dt := 0.0) -> void:
	if parts.has("anim"):
		var ap: AnimationPlayer = parts.anim
		var want: String = "Walk" if amp > 0.0 else parts.idle
		if ap.current_animation != want: ap.play(want, 0.25)
		ap.speed_scale = speed / 1.25 if amp > 0.0 else 1.0
		var cam := ap.get_viewport().get_camera_3d() if ap.is_inside_tree() else null     # too small to see moving
		if cam == null or cam.global_position.distance_squared_to((ap.get_parent() as Node3D).global_position) < 6400.0: ap.advance(dt)
		return
	var sw := sin(phase) * amp
	parts.legL.rotation.x = lerp_angle(parts.legL.rotation.x, sw, 0.5)
	parts.legR.rotation.x = lerp_angle(parts.legR.rotation.x, -sw, 0.5)
	parts.armL.rotation.x = lerp_angle(parts.armL.rotation.x, -sw * 0.8, 0.5)
	parts.armR.rotation.x = lerp_angle(parts.armR.rotation.x, sw * 0.8, 0.5)

## Put a person on a random sidewalk near the player (out of sight unless first spawn far enough).
func _place(p: Dictionary, initial := false) -> void:
	var centre: Vector3 = traffic._centre()
	for attempt in 50:
		var ri: int = _roads[_rng.randi() % _roads.size()]
		var r: Dictionary = traffic.roads[ri]
		var d := _rng.randf_range(4.0, r.len - 4.0)
		var c := traffic.point_at(ri, d)
		var dist := c.distance_to(centre)
		if dist > (160.0 if initial else 150.0) or (not initial and (dist < 40.0 or traffic.seen(c))): continue
		if initial and dist < 12.0: continue
		var spot := {"road": ri, "d": d, "side": 1.0 if _rng.randf() < 0.5 else -1.0, "off": r.w / 2.0 + _rng.randf_range(2.1, 2.9)}   # inside the parked cars
		if not _walkable(_pos(spot)): continue
		p.merge(spot, true)
		p.dir = 1.0 if _rng.randf() < 0.5 else -1.0
		p.wait = _rng.randf_range(0.0, 6.0) if _rng.randf() < 0.3 else 0.0
		p.node.visible = true
		p.placed = true
		_apply(p, 0.0, false)
		return
	if not p.get("placed", false):                       # nowhere to go yet: stay out of the world and try again later
		p.node.visible = false
		p.node.position = Vector3(0, -200, 0)

func _pos(p: Dictionary) -> Vector3:
	var c: Vector3 = traffic.point_at(p.road, p.d)
	var left: Vector3 = traffic.dir_at(p.road, p.d).cross(Vector3.UP).normalized() * -1.0
	var q: Vector3 = c + left * p.side * p.off
	q.y = world.height_at(q.x, q.z) + 0.16
	return q

func _walkable(q: Vector3) -> bool:
	return not world.on_road(q, -1, 0.9)

## Once per drawn frame for people close by; the further away, the less often (with a bigger step).
func _process(delta: float) -> void:
	var step := minf(delta, 0.1)
	_t += step
	_tick += 1
	var centre: Vector3 = traffic._centre()
	for i in people.size():
		var p: Dictionary = people[i]
		p.lag = p.get("lag", 0.0) + step
		var away: float = p.node.global_position.distance_squared_to(centre)
		if (i + _tick) % (1 if away < 1600.0 else (2 if away < 4900.0 else 5)): continue
		var dt: float = p.lag
		p.lag = 0.0
		p.look = p.get("look", 0.0) + dt                     # once a second: still near the player?
		var check: bool = p.look > 1.0
		if check: p.look = 0.0
		if not p.get("placed", false):
			if check: _place(p)
			continue
		var moving: bool = p.wait <= 0.0
		if not moving:
			p.wait -= dt
		else:
			var r: Dictionary = traffic.roads[p.road]
			var nd: float = p.d + p.dir * p.speed * dt
			var old_d: float = p.d
			p.d = nd
			# end of the sidewalk (road end or a side street): turn round, sometimes pause first
			if nd < 2.0 or nd > r.len - 2.0 or not _walkable(_pos(p)):
				p.d = old_d
				p.dir *= -1.0
				if _rng.randf() < 0.4: p.wait = _rng.randf_range(1.0, 5.0)
			elif _rng.randf() < dt * 0.02:
				p.wait = _rng.randf_range(2.0, 10.0)         # stop to look at a shop / chat
		_apply(p, dt, moving)
		if check and p.node.global_position.distance_to(centre) > 170.0 and not traffic.seen(p.node.global_position):
			_place(p)

func _apply(p: Dictionary, dt: float, moving: bool) -> void:
	if moving or dt <= 0.0:
		var f: Vector3 = traffic.dir_at(p.road, p.d) * p.dir
		p.node.global_transform = Transform3D(Basis.looking_at(-f, Vector3.UP), _pos(p))
	if moving: p.phase += dt * p.speed * 4.2
	Pedestrians.animate(p.parts, p.phase, 0.45 if moving else 0.0, p.speed, dt)
