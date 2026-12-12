class_name Vehicle
extends RigidBody3D
## Raycast-suspension car: per-wheel springs/dampers, Pacejka-style tyre grip with a friction circle,
## anti-roll bars, engine torque curve and an automatic gearbox (P R N D) with creep.
## Forward = +Z, left = +X (car local). Tuning values live in TUNE and data/cars.json.

const G_ACC := 9.81
signal driver_action(name: String)          # every control the exam rules care about

const TUNE := {
	"susp_freq": 1.55, "susp_damping": 0.38, "travel_up": 0.12, "travel_down": 0.16,
	"mu": 0.96, "mu_rear": 1.05, "B": 9.0, "C": 1.45, "E": 0.95,            # tyre curve (peak ~7 deg of slip)
	"arb": 0.28, "drag": 0.36, "roll_res": 0.013, "brake_g": 0.97, "brake_front": 0.66,
	"handbrake_grip": 0.42, "creep_speed": 1.9, "creep_g": 0.085, "reverse_max": 7.0, "idle_rpm": 850.0,
	"shift_time": 0.28, "cog_height": 0.48, "esc": 3.5, "esc_slip": 0.06, "stall_rpm": 1900.0, "stall_boost": 0.5, "driveline": 0.8,
}

var spec: Dictionary
var car_id := ""
var wheels: Array = []        # each: {pos, steer, drive, front, left, node, comp, prev_comp, Fz, slip, contact, spin}
var model: Node3D
var ai := false
var controls_enabled := true

# driver inputs (0..1, steer -1..1, +left)
var throttle := 0.0
var brake := 0.0
var steer_in := 0.0
var steer := 0.0
var handbrake := true
# drivetrain
var gear_mode := "P"
var gear := 0
var rpm := 850.0
var shift_timer := 0.0
var engine_on := false
var ignition := false        # key on: the instruments work (engine running, or the dashboard check)
var night := false           # dims the instruments
var cabin: Cabin             # the moving parts of the cabin (player's car only)
# cabin state used by rules / HUD
var belt := false
var indicator := ""          # "", "L", "R"
var hazards := false
var lights := 0              # 0 off, 1 low, 2 high
var look := 0.0
var action_log: Array = []   # [{t, a}]
var t := 0.0
var speed := 0.0             # signed forward speed m/s
var sliding := 0.0           # 0..1 how much the tyres are sliding (for sound/smoke)
var strain := false          # revving against the handbrake / in N (exam: wheelspin fault)
var pull := 0.0              # extra steer angle (tyre burst scenario)
var extra_drag := 0.0        # extra resistance in g (burst tyre)
signal crashed(body: Node)   # hit an obstacle, another car or a pedestrian
var _engine_audio: AudioStreamPlayer3D
var _sounds := {}
var _blink_t := 0.0
var _blink_on := false
var _turned := false         # the wheel went well into the signalled direction (indicator cancels on the way back)
var _rays: Array[PhysicsRayQueryParameters3D] = []
var _audio_phase := 0.0
var _head: Array = []              # beams on the road: dipped, main
var _fill: SpotLight3D             # the same beams on everything that stands up

func setup(id: String, s: Dictionary) -> void:
	car_id = id
	spec = s
	mass = s.mass
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	can_sleep = false
	linear_damp_mode = DAMP_MODE_REPLACE       # the engine's default damping acts like a strong headwind
	linear_damp = 0.0
	angular_damp_mode = DAMP_MODE_REPLACE
	angular_damp = 0.05
	continuous_cd = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(s.W * 0.94, s.H * 0.62, s.L * 0.96)
	shape.shape = box
	shape.position.y = s.wheelR * 0.75 + box.size.y * 0.5
	add_child(shape)
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(func(b: Node) -> void:
		if not ai and absf(speed) > 0.4: _play("thud", clampf(absf(speed) * 2.0 - 14.0, -14.0, 4.0))
		if b.is_in_group("obstacle") or b is Vehicle or b.is_in_group("pedestrian"): crashed.emit(b))
	_load_model(s)
	_balance()
	if not ai: cabin = Cabin.attach(self)      # cuts parts out of the body, so it goes before materials are set
	_find_lamps()
	if ai:
		contact_monitor = false
		return
	_build_lights()
	_build_plates()
	_build_audio()

func _ready() -> void:
	if ai: set_physics_process(false)      # moved by the traffic system, which calls ai_visuals()

## Weight distribution: engine over the driven front wheels, or nearly even for rear drive. Every spring is
## sized for the weight it carries, so the car stands level.
func _balance() -> void:
	var zf := 0.0
	var zr := 0.0
	for w in wheels:
		if w.front: zf += w.rest_pos.z * 0.5
		else: zr += w.rest_pos.z * 0.5
	var share: float = spec.get("front_weight", 0.61 if spec.drive == "fwd" else 0.53)
	center_of_mass = Vector3(0, TUNE.cog_height * spec.H / 1.5, lerpf(zr, zf, share))
	for w in wheels: w["load"] = mass * (share if w.front else 1.0 - share) * 0.5
	spec["wheelbase_real"] = zf - zr

func _load_model(s: Dictionary) -> void:
	var wheel_nodes := {}
	var light := "res://assets/cars/lite/%s.scn" % car_id
	lite = ai and ResourceLoader.exists(light)
	if lite or (s.has("model") and ResourceLoader.exists(s.model)):
		model = (load(light if lite else s.model) as PackedScene).instantiate()
		if not lite: retouch(model, s.get("looks", []))
		add_child(model)
		for n in ["WHEEL_FL", "WHEEL_FR", "WHEEL_RL", "WHEEL_RR"]:
			var w := model.find_child(n, true, false)
			if w: wheel_nodes[n] = w
	var hz: float = s.wheelbase / 2.0
	var hx: float = s.track / 2.0
	for corner in ["FL", "FR", "RL", "RR"]:
		var front: bool = corner[0] == "F"
		var left: bool = corner[1] == "L"
		var node: Node3D = wheel_nodes.get("WHEEL_" + corner)
		var pos := Vector3(hx if left else -hx, s.wheelR, hz if front else -hz)
		if node:
			pos = node.position
		elif s.get("staticWheels", false):
			node = Node3D.new()        # the model's wheels are part of the body: invisible pivot only
			node.position = pos
			add_child(node)
		else:
			node = _make_wheel(s.wheelR)
			node.position = pos
			add_child(node)
		var drive: bool = (s.drive == "awd") or (s.drive == "fwd" and front) or (s.drive == "rwd" and not front)
		wheels.append({"name": corner, "pos": pos, "rest_pos": pos, "steer": front, "drive": drive, "front": front, "left": left,
			"node": node, "basis": node.transform.basis, "comp": 0.0, "prev_comp": 0.0, "Fz": 0.0, "slip": 0.0, "contact": false, "spin": 0.0, "r": s.wheelR})

## Corrects materials the model file got wrong ("looks" in cars.json). Very smooth surfaces are roughened a touch:
## a perfect mirror turns the sun into a point so bright that the glow around it whites out the picture.
static func retouch(root: Node3D, looks: Array) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m = mi.mesh.surface_get_material(i)
			if not m is StandardMaterial3D: continue
			if m.roughness < 0.12 and m.roughness_texture == null: m.roughness = 0.12
			for l in looks:
				if RegEx.create_from_string(l.mat).search(m.resource_name) == null: continue
				m.albedo_color = Color(l.set, m.albedo_color.a)
				m.roughness = l.get("rough", m.roughness)
				m.metallic = l.get("metal", 0.0)

var _tail_mats: Array = []
var lite := false                # traffic uses the light model: one surface, coloured per vertex
var _lite_tail := -1.0
static var _lite_mat: ShaderMaterial
var _paint_mats: Array = []

## Materials named by the Blender pipeline: TAIL_LIGHT glows when braking, PAINT can be recoloured.
func _find_lamps() -> void:
	if model == null: return
	if lite:
		for mi in model.get_children():
			mi.material_override = lite_mat()
			mi.visibility_range_end = 320.0
			mi.set_instance_shader_parameter("paint", Color(1, 1, 1, 0))
			mi.set_instance_shader_parameter("tail", 0.0)
			mi.set_instance_shader_parameter("head", 0.0)
		return
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		for i in m3.mesh.get_surface_count():
			var mat := m3.mesh.surface_get_material(i)
			if mat == null: continue
			if (mat.resource_name == "TAIL_LIGHT" or mat.resource_name in spec.get("tailMats", [])) and mat is StandardMaterial3D:
				var dup: StandardMaterial3D = mat.duplicate()
				dup.emission_enabled = true
				dup.emission = Color(1.0, 0.05, 0.02)
				m3.set_surface_override_material(i, dup)
				_tail_mats.append(dup)
			elif mat.resource_name == "INDICATOR" and mat is StandardMaterial3D: continue
			elif mat.resource_name.begins_with("GLASS") or mat.resource_name == spec.get("glassMat", "GLASS"):
				m3.set_surface_override_material(i, _glass_mat())
			elif mat.resource_name == "PAINT":
				_paint_mats.append([m3, i, mat])

# ---------------------------------------------------------------- lamps
static var _glow_mats := {}
var _glows := {}             # lamp group -> [MeshInstance3D], created the first time it lights up

static func _glow_mat(c: Color) -> StandardMaterial3D:
	if _glow_mats.has(c): return _glow_mats[c]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.16, 0.45, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1), Color(0.75, 0.75, 0.75), Color(0.12, 0.12, 0.12), Color(0, 0, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g; t.fill = GradientTexture2D.FILL_RADIAL; t.fill_from = Vector2(0.5, 0.5); t.fill_to = Vector2(1.0, 0.5)
	t.width = 64; t.height = 64
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = t
	m.albedo_color = c
	_glow_mats[c] = m
	return m

## Lights a pair (or one side) of lamps: "brake", "tail", "reverse", "head", "left", "right".
func _lamp(group: String, on: bool) -> void:
	if not _glows.has(group):
		if not on: return
		var l: Dictionary = spec.get("lamps", {})
		var back: Array = l.get("rear", [spec.W * 0.39, spec.H * 0.55, -spec.L * 0.49])
		var front: Array = l.get("front", [spec.W * 0.37, spec.H * 0.45, spec.L * 0.48])
		var at := []
		var col := Color(1.0, 0.06, 0.03)
		var px := 0.3
		match group:
			"brake", "tail": at = [Vector3(back[0], back[1], back[2]), Vector3(-back[0], back[1], back[2])]
			"reverse": at = [Vector3(back[0] * 0.9, back[1] - 0.08, back[2])]; col = Color(0.9, 0.95, 1.0)
			"head": at = [Vector3(front[0], front[1], front[2]), Vector3(-front[0], front[1], front[2])]; col = Color(1.0, 0.95, 0.82); px = 0.42
			"left": at = [Vector3(back[0] + 0.02, back[1], back[2]), Vector3(front[0] + 0.06, front[1], front[2] - 0.06)]; col = Color(1.0, 0.45, 0.02)
			"right": at = [Vector3(-back[0] - 0.02, back[1], back[2]), Vector3(-front[0] - 0.06, front[1], front[2] - 0.06)]; col = Color(1.0, 0.45, 0.02)
		if group == "brake": px = 0.5
		if group == "tail": col = Color(0.8, 0.05, 0.025); px = 0.34
		_glows[group] = []
		for p in at:
			var q := QuadMesh.new()
			q.size = Vector2(px, px)
			var mi := MeshInstance3D.new()
			mi.mesh = q
			mi.material_override = _glow_mat(col)
			mi.position = p + Vector3(0, 0, 0.1 * signf(p.z))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 220.0
			add_child(mi)
			_glows[group].append(mi)
	for mi in _glows[group]: mi.visible = on

func blink_left() -> bool: return _blink_on and (hazards or indicator == "L")
func blink_right() -> bool: return _blink_on and (hazards or indicator == "R")

func _update_lamps(dt: float) -> void:
	var was := _blink_on
	if hazards or indicator != "":
		_blink_t += dt
		_blink_on = fmod(_blink_t, 0.7) < 0.36
	else:
		_blink_t = 0.0
		_blink_on = false
	if not ai and was != _blink_on: _play("tick" if _blink_on else "tock", -13.0)
	_lamp("left", blink_left())
	_lamp("right", blink_right())
	var braking := brake > 0.05
	_lamp("brake", braking)
	_lamp("tail", lights > 0 and not braking)
	_lamp("reverse", gear_mode == "R" and engine_on)
	_lamp("head", lights > 0)
	if ai and lights > 0 and _head.is_empty(): _build_lights()      # only at night, so by day they cost nothing
	for k in _head.size(): _head[k].visible = lights > k
	if _fill:
		_fill.visible = lights > 0
		_fill.light_energy = 8.0 if lights == 2 else 3.5
		_fill.spot_range = 130.0 if lights == 2 else 60.0
	if lite:
		var glow := 3.0 if braking else (0.7 if lights else 0.0)
		if glow != _lite_tail:
			_lite_tail = glow
			model.get_node("BODY").set_instance_shader_parameter("tail", glow)
			model.get_node("BODY").set_instance_shader_parameter("head", 2.5 if lights else 0.0)
	for m in _tail_mats:
		m.emission_energy_multiplier = 3.5 if braking else (0.8 if lights else 0.0)

static var _glass: StandardMaterial3D
## Real see-through car glass: clear with a slight green-grey tint and sharp reflections.
static func _glass_mat() -> StandardMaterial3D:
	if _glass: return _glass
	var m := StandardMaterial3D.new()
	m.resource_name = "GLASS"
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.16, 0.2, 0.2, 0.22)
	m.metallic = 0.0
	m.roughness = 0.08
	m.metallic_specular = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_glass = m
	return m

## One material for every light car (see world/shaders/car_lite.gdshader).
static func lite_mat() -> ShaderMaterial:
	if _lite_mat == null:
		_lite_mat = ShaderMaterial.new()
		_lite_mat.shader = load("res://world/shaders/car_lite.gdshader")
	return _lite_mat

static var _parked_mat: ShaderMaterial
## The same look for parked cars (MultiMesh): paint from the custom data, lamps off.
static func parked_mat() -> ShaderMaterial:
	if _parked_mat == null:
		var sh := Shader.new()
		sh.code = (load("res://world/shaders/car_lite.gdshader") as Shader).code.replace("#define SINGLE", "")
		_parked_mat = ShaderMaterial.new()
		_parked_mat.shader = sh
	return _parked_mat

## Colours seen on Lebanese streets: mostly white, silver, grey and black. Alpha 0 keeps the model's own paint.
static func street_paint(id: String, rng: RandomNumberGenerator) -> Color:
	if id == "taxi" or rng.randf() < 0.2: return Color(0, 0, 0, 0)
	return Color(["e9e9e6", "e9e9e6", "b9bcc0", "b9bcc0", "5c6066", "17181b", "17181b", "23324f", "6d1519", "8d8471", "36594f"][rng.randi() % 11])

func set_paint(c: Color) -> void:
	if lite:
		model.get_node("BODY").set_instance_shader_parameter("paint", c)
		return
	for e in _paint_mats:
		var dup: StandardMaterial3D = e[2].duplicate()
		dup.albedo_color = c
		e[0].set_surface_override_material(e[1], dup)

func _make_wheel(r: float) -> Node3D:
	var root := Node3D.new()
	var tyre := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = r; cyl.bottom_radius = r; cyl.height = 0.22; cyl.radial_segments = 24
	tyre.mesh = cyl
	tyre.rotation.z = PI / 2
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.06, 0.06, 0.06); m.roughness = 0.9
	tyre.material_override = m
	var rim := MeshInstance3D.new()
	var rc := CylinderMesh.new(); rc.top_radius = r * 0.62; rc.bottom_radius = r * 0.62; rc.height = 0.235; rc.radial_segments = 12
	rim.mesh = rc; rim.rotation.z = PI / 2
	var rm := StandardMaterial3D.new(); rm.albedo_color = Color(0.7, 0.7, 0.72); rm.metallic = 0.9; rm.roughness = 0.3
	rim.material_override = rm
	root.add_child(tyre); root.add_child(rim)
	return root

## Lebanese number plates: white with a blue band (red on a taxi). spec.plates = {rear/front: [y, z, width, height, tilt]}
func _build_plates() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = hash(car_id)
	var text := "%s %d" % [["B", "G", "M", "N", "S", "T", "Z"][rng.randi() % 7], rng.randi_range(102000, 698000)]
	for side in spec.get("plates", {}):
		var p: Array = spec.plates[side]
		var back: bool = side == "rear"
		var root := Node3D.new()
		root.position = Vector3(0, p[0], -p[1] if back else p[1])
		root.basis = Basis(Vector3.UP, PI if back else 0.0) * Basis(Vector3.RIGHT, deg_to_rad(-p[4]))
		add_child(root)
		var w: float = p[2]
		var h: float = p[3]
		var band := w * 0.11
		for e in [[Vector2(w, h), Vector3.ZERO, Color(0.03, 0.03, 0.03)],
				[Vector2(w - 0.01, h - 0.01), Vector3(0, 0, 0.0012), Color(0.86, 0.86, 0.84)],
				[Vector2(band, h - 0.01), Vector3(-w * 0.5 + 0.005 + band * 0.5, 0, 0.0024), Color(0.6, 0.04, 0.04) if car_id == "taxi" else Color(0.03, 0.1, 0.4)]]:
			var q := QuadMesh.new(); q.size = e[0]
			var m := StandardMaterial3D.new(); m.albedo_color = e[2]; m.roughness = 0.5
			var mi := MeshInstance3D.new(); mi.mesh = q; mi.material_override = m; mi.position = e[1]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
		for e in [[text, Vector3(band * 0.5, 0, 0.0036), minf(h * 0.76, (w - band) * 0.2), Color(0.02, 0.02, 0.02)],
				["RL", Vector3(-w * 0.5 + 0.005 + band * 0.5, -h * 0.22, 0.0036), band * 0.62, Color(0.9, 0.9, 0.9)]]:
			var l := Label3D.new()
			l.text = e[0]; l.position = e[1]; l.modulate = e[3]
			l.font_size = 96; l.outline_size = 0; l.pixel_size = e[2] / 96.0
			l.shaded = true; l.double_sided = false
			l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
			l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(l)

const BEAM_ANGLE := 40.0
static var _beam_tex: ImageTexture

## The light pattern of dipped headlamps: wide, brightest just under the horizon, a sharp cut-off above it that
## rises on the right (the kerb side), and dim close to the car, where the road is much nearer to the lamp.
static func _beam_pattern() -> ImageTexture:
	if _beam_tex: return _beam_tex
	const N := 192
	var im := Image.create(N, N, false, Image.FORMAT_RGB8)
	var k := tan(deg_to_rad(BEAM_ANGLE))
	for y in N:
		var up := rad_to_deg(atan((1.0 - (y + 0.5) / N * 2.0) * k))
		for x in N:
			var right := rad_to_deg(atan(((x + 0.5) / N * 2.0 - 1.0) * k))
			var cut := -0.5 + clampf(right * 0.27, 0.0, 2.5)
			var below := smoothstep(cut + 0.5, cut - 0.5, up)
			var fall := 0.05 + 0.95 * exp(-maxf(cut - up, 0.0) / 4.0)
			var wide := 0.7 * exp(-pow(right / 13.0, 2.0)) + 0.3 * exp(-pow(right / 27.0, 2.0))
			var v := (below * fall + (1.0 - below) * 0.025) * wide
			im.set_pixel(x, y, Color(v, v, v).linear_to_srgb())
	_beam_tex = ImageTexture.create_from_image(im)
	return _beam_tex

## Dipped beam (one lamp with the pattern of both) and main beam. Other cars get one plain, cheap light.
## A road is hit at a very flat angle, so a beam that shows on it would turn the back of the car ahead into a
## white blaze. These lamps therefore only light the ground (OsmWorld.GROUND_LAYER) and a soft one does the rest.
func _build_lights() -> void:
	var fancy := not ai and Settings.preset != "low"      # the pattern needs a shadow-casting light
	for k in (1 if ai else 2):
		var sp := SpotLight3D.new()
		sp.position = Vector3(0, 1.05, spec.L / 2.0 + 0.12)
		sp.rotation.y = PI                                  # SpotLight points along -Z; car front is +Z
		sp.light_color = Color(1.0, 0.94, 0.84)
		sp.spot_attenuation = 0.6
		sp.light_specular = 0.4
		sp.light_cull_mask = OsmWorld.GROUND_LAYER
		if k == 1:                                          # main beam: a narrow spot straight ahead
			sp.spot_angle = 13.0; sp.spot_range = 150.0; sp.light_energy = 110.0
			sp.spot_angle_attenuation = 0.7
			sp.rotation.x = deg_to_rad(-1.0)
		elif fancy:
			sp.spot_angle = BEAM_ANGLE; sp.spot_range = 75.0; sp.light_energy = 130.0
			sp.spot_angle_attenuation = 6.0              # flat: the pattern does the shaping
			sp.light_projector = _beam_pattern()
			sp.shadow_enabled = true
			sp.shadow_bias = 0.05
		else:
			# no pattern to hold it down, so it shines from higher up, which lights the road and not just what stands on it
			sp.position += Vector3(0, 0.85, 0.4)
			sp.spot_angle = 25.0; sp.spot_angle_attenuation = 0.45; sp.spot_range = 45.0; sp.light_energy = 13.0 if ai else 26.0
			sp.rotation.x = deg_to_rad(-13.0)
			if ai:
				sp.distance_fade_enabled = true
				sp.distance_fade_begin = 70.0; sp.distance_fade_length = 25.0
		sp.visible = false
		add_child(sp)
		_head.append(sp)
	if ai: return
	_fill = SpotLight3D.new()
	_fill.position = Vector3(0, 0.9, spec.L / 2.0 + 0.1)
	_fill.rotation = Vector3(deg_to_rad(-8.0), PI, 0)
	_fill.light_color = Color(1.0, 0.94, 0.84)
	_fill.spot_angle = 28.0; _fill.spot_angle_attenuation = 0.8; _fill.spot_attenuation = 0.5
	_fill.light_specular = 0.3
	_fill.light_cull_mask = 0xFFFFF & ~OsmWorld.GROUND_LAYER
	_fill.visible = false
	add_child(_fill)

# ---------------------------------------------------------------- driver controls
func act(a: String) -> void:
	action_log.append({"t": t, "a": a})
	driver_action.emit(a)

func did(a: String, within := 1e9) -> bool:
	for e in action_log:
		if e.a == a and t - e.t <= within: return true
	return false

func _read_player_input(dt: float) -> void:
	if Input.is_action_just_pressed("ignition"):
		if engine_on:
			engine_on = false
			ignition = false
			act("engineOff")
		elif gear_mode in ["P", "N"]:
			engine_on = true
			ignition = true
			rpm = 1350.0
			act("engineOnBrake" if Input.is_action_pressed("brake") else "engineOnNoBrake")
		else: act("noStart")
	for g in ["P", "R", "N", "D"]:
		if Input.is_action_just_pressed("gear_" + g.to_lower()):
			# like a real automatic: the lever only leaves P with a foot on the brake
			if gear_mode == "P" and g != "P" and not Input.is_action_pressed("brake") and not handbrake and engine_on:
				act("shiftLock")
			else: shift_to(g)
	if Input.is_action_just_pressed("handbrake"):
		handbrake = not handbrake
		_play("ratchet", -10.0)
		act("handbrakeOn" if handbrake else "handbrakeOff")
	if Input.is_action_just_pressed("ind_left"):
		indicator = "" if indicator == "L" else "L"
		_blink_t = 0.0; _turned = false
		act("indL" if indicator else "indOff")
	if Input.is_action_just_pressed("ind_right"):
		indicator = "" if indicator == "R" else "R"
		_blink_t = 0.0; _turned = false
		act("indR" if indicator else "indOff")
	if Input.is_action_just_pressed("hazards"):
		hazards = not hazards
		act("hazOn" if hazards else "hazOff")
	if Input.is_action_just_pressed("lights"):
		lights = 0 if lights else 1
		act("lightsOn" if lights else "lightsOff")
	if Input.is_action_just_pressed("high_beam") and lights:
		lights = 1 if lights == 2 else 2
		act("highBeam" if lights == 2 else "lowBeam")
	if Input.is_action_just_pressed("seatbelt"):
		belt = not belt
		_play("buckle", -9.0)
		act("belt" if belt else "unbelt")
	for pair in [["mirrors", "mirrors"], ["look_left", "blindL"], ["look_right", "blindR"], ["horn", "horn"]]:
		if Input.is_action_just_pressed(pair[0]):
			act(pair[1])
	_horn(Input.is_action_pressed("horn"))
	look = Input.get_action_strength("look_right") - Input.get_action_strength("look_left")
	# analog-friendly pedals: keyboard ramps, gamepad triggers pass straight through
	var thr := Input.get_action_strength("throttle")
	var brk := Input.get_action_strength("brake")
	var o: Dictionary = Settings.o
	var pad := Input.get_connected_joypads().size() > 0 and absf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT)) + absf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)) > 0.05
	throttle = thr if pad else move_toward(throttle, thr, dt * (o.throttle_rise if thr > throttle else 5.0))
	brake = brk if pad else move_toward(brake, brk, dt * (o.brake_rise if brk > brake else 6.0))
	_steer_wheel(dt, o)

## Keyboard turns the steering wheel gradually (Truck Simulator style); releasing lets it self-centre,
## faster at speed like a real car. A gamepad stick or "direct" mode sets the wheel straight from the input.
func _steer_wheel(dt: float, o: Dictionary) -> void:
	var key := Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	var stick := absf(Input.get_joy_axis(0, JOY_AXIS_LEFT_X)) > 0.15 if Input.get_connected_joypads().size() > 0 else false
	if o.steer_mode == "direct" or stick:
		steer_in = move_toward(steer_in, key, dt * 5.0)
	elif absf(key) > 0.01:
		var against := signf(key) != signf(steer_in) and absf(steer_in) > 0.02
		steer_in = move_toward(steer_in, signf(key), dt * o.steer_speed * (1.5 if against else 1.0) * absf(key))
	else:
		# the road straightens the wheels, so a standing car keeps the wheel where you leave it
		steer_in = move_toward(steer_in, 0.0, dt * o.steer_return * clampf(absf(speed) / 6.0, 0.0, 1.2))
	# the indicator clicks off by itself when the wheel comes back after a turn
	if indicator != "":
		var into := steer_in * (1.0 if indicator == "L" else -1.0)
		if into > 0.45 and absf(speed) > 2.5: _turned = true
		elif _turned and into < 0.08:
			_turned = false
			indicator = ""
			act("indCancel")

func shift_to(g: String) -> void:
	if g == gear_mode: return
	if absf(speed) > 0.5 and (g == "P" or (g == "R" and speed > 0) or (g == "D" and speed < 0)):
		act("wrongGear")
		if g == "P" or absf(speed) > 1.5:      # the gearbox refuses it
			_play("ratchet", -6.0)
			return
	gear_mode = g
	gear = 0
	act("gear" + g)

# ---------------------------------------------------------------- physics
func _physics_process(dt: float) -> void:
	t += dt
	if not ai and controls_enabled:
		_read_player_input(dt)
	elif not controls_enabled:
		throttle = 0.0
		_horn(false)
	# speed-sensitive steering with self-centring
	var v := absf(speed)
	var o: Dictionary = Settings.o
	var sens: float = o.speed_sens if not ai else 0.7
	var max_steer: float = deg_to_rad(spec.steerMax) * (o.steer_lock if not ai else 1.0) * lerpf(1.0, 1.0 - minf(sens * 1.03, 0.9), clampf(v / 33.0, 0.0, 1.0))
	var target: float = steer_in * max_steer
	if ai or o.steer_mode == "direct":
		var rate := (3.2 if absf(target) < absf(steer) else 1.9 - clampf(v / 40.0, 0.0, 0.9)) * dt
		steer = move_toward(steer, target, rate)
	else:
		steer = move_toward(steer, target, dt * 4.0)   # the wheel itself is already rate-limited
	_update_visuals(dt)
	if _engine_audio: _update_audio()

## road wheel angle of a steered wheel: the inner one turns more than the outer one (Ackermann)
func _wheel_angle(w: Dictionary) -> float:
	var a := steer + pull
	if not w.steer: return 0.0
	if absf(a) < 0.01: return a
	var wb: float = spec.wheelbase_real
	var radius := wb / tan(absf(a))
	var inner: bool = (a > 0.0) == bool(w.left)
	return signf(a) * atan(wb / maxf(radius + (-0.5 if inner else 0.5) * float(spec.track), 0.5))

func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	if freeze: return
	var dt := st.step
	var xf := st.transform
	var up := xf.basis.y
	speed = st.linear_velocity.dot(xf.basis.z)
	var space := st.get_space_state()
	const G := 9.81
	var w0: float = TAU * TUNE.susp_freq * sqrt(float(spec.get("susp", 1.0)))
	var static_def := G / (w0 * w0)
	var ray_len: float = TUNE.travel_up + TUNE.travel_down
	if _rays.is_empty():
		for i in 3:
			var q := PhysicsRayQueryParameters3D.new()
			q.collision_mask = collision_mask
			q.exclude = [get_rid()]
			_rays.append(q)
	# ---- drivetrain force available this step
	var drive_force := _drivetrain(dt)
	var brake_total: float = brake * mass * G * TUNE.brake_g
	if gear_mode == "P": brake_total = mass * G * 1.5
	sliding = 0.0
	# ---- suspension: three rays under each wheel (front, middle, back of the tyre) so it rolls up kerbs
	var driven := 0
	var braked_mass := 0.0
	for w in wheels:
		var anchor: Vector3 = xf * (w.rest_pos + Vector3.UP * TUNE.travel_up)
		var yaw := _wheel_angle(w)
		var roll: Vector3 = xf.basis * Vector3(sin(yaw), 0, cos(yaw))
		w.contact = false
		var best := 0.0
		for i in 3:
			var off: float = (i - 1) * 0.6 * w.r
			var lift: float = w.r * (0.2 if i != 1 else 0.0)       # the tyre is round: its ends sit higher
			var q := _rays[i]
			q.from = anchor + roll * off
			q.to = q.from - up * (ray_len + w.r)
			var hit := space.intersect_ray(q)
			if hit.is_empty(): continue
			var comp: float = ray_len + w.r - lift - q.from.distance_to(hit.position)
			if comp <= 0.0 or (w.contact and comp <= best + 0.002): continue
			best = comp
			w.contact = true
			w.hit_pos = hit.position - roll * off * 0.5
			w.normal = hit.normal if hit.normal.dot(up) > 0.6 else up
		w.comp = minf(best, ray_len)
		if not w.contact:
			w.Fz = 0.0
			continue
		if w.drive: driven += 1
		if brake_total > 0.0 or (handbrake and not w.front): braked_mass += w.load
	# anti-roll bars: transfer load between left/right of each axle
	for axle in [[0, 1], [2, 3]]:
		var a: Dictionary = wheels[axle[0]]
		var b: Dictionary = wheels[axle[1]]
		var d: float = (a.comp - b.comp) * a.load * w0 * w0 * TUNE.arb
		a["arb"] = d      # more upward force on the compressed side resists body roll
		b["arb"] = -d
	# ---- tyre forces
	var mu: float = TUNE.mu * Settings.o.grip
	var gvec := Vector3.DOWN * G
	for w in wheels:
		if not w.contact: continue
		var rel: Vector3 = w.hit_pos - xf.origin
		var n: Vector3 = w.normal
		var m_w: float = w.load                                    # kg carried by this wheel at rest
		var vel := st.get_velocity_at_local_position(rel)
		var k: float = m_w * w0 * w0
		var spring: float = k * (w.comp - (TUNE.travel_down - static_def))
		if w.comp > ray_len - 0.035: spring += k * 7.0 * (w.comp - ray_len + 0.035)      # bump stop
		# damping from the real closing speed; capped so a kerb is a thump, not an explosion
		var damper: float = clampf(-vel.dot(n) * 2.0 * TUNE.susp_damping * m_w * w0, -m_w * G * 1.4, m_w * G * 2.2)
		var Fz := clampf(spring + damper + w.get("arb", 0.0), 0.0, m_w * G * 5.0)
		w.Fz = Fz
		st.apply_force(n.lerp(up, 0.5).normalized() * Fz, rel)
		# wheel frame on the ground
		var yaw := _wheel_angle(w)
		var wf: Vector3 = xf.basis * Vector3(sin(yaw), 0, cos(yaw))
		wf = (wf - n * wf.dot(n)).normalized()
		var side := n.cross(wf).normalized()          # points to the car's left
		var v_long := vel.dot(wf)
		var v_lat := vel.dot(side)
		# longitudinal: drive, rolling resistance, brakes, handbrake
		var fx := 0.0
		if w.drive and driven > 0: fx += drive_force / driven
		fx -= clampf(v_long * 3.0, -1.0, 1.0) * Fz * TUNE.roll_res
		var bforce: float = brake_total * (TUNE.brake_front if w.front else 1.0 - TUNE.brake_front) / 2.0
		var locked: bool = handbrake and not w.front
		if locked: bforce = maxf(bforce, mu * Fz * 0.9)
		if bforce > 0.0:
			if absf(v_long) > 0.6:
				fx -= signf(v_long) * minf(bforce, absf(v_long) * m_w / dt)
			else:
				# (almost) standing: hold the car against the slope and the creep, as far as the brakes can
				var part: float = m_w / maxf(braked_mass, 1.0)
				var need := -(v_long * 0.35 / dt + gvec.dot(wf)) * mass * part - fx - (drive_force * part if not w.drive else 0.0)
				fx += clampf(need, -bforce, bforce)
		# lateral: Pacejka-style curve on slip angle, static friction at very low speed
		var slip := atan2(v_lat, maxf(absf(v_long), 1.5))
		var x: float = TUNE.B * slip
		var shape := sin(TUNE.C * atan(x - TUNE.E * (x - atan(x))))
		var limit: float = mu * Fz * (1.0 if w.front else TUNE.mu_rear)      # the back holds on a little longer than the front
		var fy := -limit * shape
		var lowv := clampf(1.0 - vel.length() / 3.0, 0.0, 1.0)
		fy = lerpf(fy, clampf(-(v_lat / dt * 0.6 + gvec.dot(side)) * m_w, -limit, limit), lowv)
		if locked and absf(v_long) > 0.6: fy *= TUNE.handbrake_grip
		# friction circle (combined slip): sliding when over the limit
		var total := Vector2(fx, fy).length()
		if total > limit and total > 0.0:
			var s := limit / total
			fx *= s; fy *= s
			sliding = maxf(sliding, clampf((total - limit) / maxf(limit, 1.0), 0.0, 1.0) * clampf(vel.length() - 1.0, 0.0, 1.0))
		w.slip = slip
		w.spin = 0.0 if locked else v_long / w.r
		st.apply_force(wf * fx + side * fy, rel)
	# aero drag + light downforce
	var lv := st.linear_velocity
	st.apply_central_force(-lv * lv.length() * TUNE.drag - up * lv.length_squared() * 0.4 - lv.normalized() * mass * 9.81 * extra_drag * minf(1.0, lv.length()))
	# stability assist: pulls the car back in line when it turns more than the front wheels ask for, or slides sideways
	if not handbrake and speed > 5.0 and (ai or Settings.o.assist):
		var av := st.angular_velocity
		var want := clampf(speed * tan(steer + pull) / spec.wheelbase_real, -mu * G / speed, mu * G / speed)
		if absf(av.y) > absf(want) or av.y * want < 0.0: av.y = lerpf(av.y, want, minf(TUNE.esc * dt, 1.0))
		var drift := atan2(lv.dot(xf.basis.x), speed)
		if absf(drift) > TUNE.esc_slip: av.y += (drift - signf(drift) * TUNE.esc_slip) * TUNE.esc * 2.5 * dt
		st.angular_velocity = av

## Engine, automatic gearbox, creep and engine braking. Returns the total drive force (N) at the road.
func _drivetrain(dt: float) -> float:
	var ratios: Array = spec.gears
	var r: float = spec.wheelR
	var idle: float = TUNE.idle_rpm
	var max_rpm: float = spec.maxRpm
	var v := speed
	if not engine_on:
		rpm = move_toward(rpm, 0.0, dt * 3000.0)
		return 0.0
	strain = throttle > 0.5 and (handbrake or gear_mode in ["P", "N"])
	if gear_mode in ["P", "N"]:
		rpm = move_toward(rpm, idle + throttle * (max_rpm - idle) * 0.85, dt * 6000.0)
		return 0.0
	var reverse := gear_mode == "R"
	var ratio: float = 3.3 if reverse else ratios[gear]
	var final: float = spec.final
	var wheel_rpm := absf(v) / r * 60.0 / TAU
	# torque converter: the engine revs up a little before the wheels catch up, and never drops below idle
	var slip_rpm: float = idle + throttle * (TUNE.stall_rpm - idle) * clampf(1.0 - absf(v) / 9.0, 0.0, 1.0)
	rpm = move_toward(rpm, clampf(maxf(wheel_rpm * ratio * final, slip_rpm), idle, max_rpm), dt * 9000.0)
	# automatic shifting
	shift_timer = maxf(0.0, shift_timer - dt)
	if not reverse and shift_timer == 0.0:
		var up_at := max_rpm * (0.42 + 0.48 * throttle)
		var down_at := idle * 1.5 + throttle * max_rpm * 0.42
		var road_rpm := wheel_rpm * final
		if road_rpm * ratio > up_at and gear < ratios.size() - 1:
			gear += 1
			shift_timer = TUNE.shift_time
		# change down only when the lower gear would not make it change straight back up
		elif gear > 0 and road_rpm * ratio < down_at and road_rpm * ratios[gear - 1] < up_at * 0.8:
			gear -= 1
			shift_timer = TUNE.shift_time * 0.6
	# torque curve (peak around 60% of max rpm) limited by power
	var tq: float = spec.torque * (0.72 + 0.28 * sin(clampf(rpm / max_rpm, 0.0, 1.0) * PI * 0.85))
	var omega := rpm * TAU / 60.0
	tq = minf(tq, spec.power * 1000.0 / maxf(omega, 1.0))
	if shift_timer > 0.0: tq *= 0.35
	tq *= 1.0 + TUNE.stall_boost * clampf(1.0 - absf(v) / 7.0, 0.0, 1.0)      # the converter helps when pulling away
	var dir := -1.0 if reverse else 1.0
	var f: float = dir * tq * ratio * final * TUNE.driveline / r * throttle
	if reverse and v < -TUNE.reverse_max: f = 0.0
	# creep: an automatic pulls gently at idle, also when it rolls the wrong way; braking fades it out
	var along := v * dir
	if along < TUNE.creep_speed:
		var creep: float = mass * G_ACC * TUNE.creep_g * clampf(1.0 - along / TUNE.creep_speed, 0.0, 1.4) * clampf(1.0 - brake * 3.0, 0.0, 1.0)
		if absf(f) < creep: f = dir * creep
	elif throttle < 0.05:
		f -= signf(v) * mass * 0.28 * (rpm / max_rpm)      # engine braking
	return f

# ---------------------------------------------------------------- visuals & audio
func _update_visuals(dt: float) -> void:
	for w in wheels:
		var y_off: float = w.comp - TUNE.travel_down if w.contact else -TUNE.travel_down
		w["y"] = lerpf(w.get("y", y_off), y_off, 1.0 - exp(-dt * 45.0))
		var node: Node3D = w.node
		w.spin_angle = fmod(w.get("spin_angle", 0.0) + w.spin * dt, TAU)
		node.transform = Transform3D(Basis(Vector3.UP, _wheel_angle(w)) * Basis(Vector3.RIGHT, w.spin_angle) * w.basis, w.rest_pos + Vector3.UP * w.y)
	_update_lamps(dt)

## Wheels and lamps of a car moved by the traffic system.
func ai_visuals(dt: float, near: bool) -> void:
	_update_lamps(dt)
	if not near: return
	for w in wheels:
		w.spin_angle = fmod(w.get("spin_angle", 0.0) + speed / w.r * dt, TAU)
		w.node.transform.basis = Basis(Vector3.UP, steer if w.steer else 0.0) * Basis(Vector3.RIGHT, w.spin_angle) * w.basis

func _play(key: String, db := -8.0) -> void:
	if not _sounds.has(key):
		var p := AudioStreamPlayer3D.new()
		match key:
			"tick": p.stream = Sfx.tick(true)
			"tock": p.stream = Sfx.tick(false)
			"ratchet": p.stream = Sfx.ratchet()
			"buckle": p.stream = Sfx.buckle()
			"horn": p.stream = Sfx.horn()
			_: p.stream = Sfx.thud()
		p.unit_size = 6.0
		p.position = Vector3(0, 0.8, 0.5)
		add_child(p)
		_sounds[key] = p
	_sounds[key].volume_db = db
	_sounds[key].play()

func _horn(on: bool) -> void:
	var playing: bool = _sounds.has("horn") and _sounds.horn.playing
	if on and not playing: _play("horn", -2.0)
	elif playing and not on: _sounds.horn.stop()

func _build_audio() -> void:
	_engine_audio = AudioStreamPlayer3D.new()
	_engine_audio.stream = Sfx.generator()
	_engine_audio.unit_size = 8.0
	_engine_audio.volume_db = -6.0
	add_child(_engine_audio)

## Tiny synthesized engine: firing pulses at rpm-dependent frequency + some noise.
func _update_audio() -> void:
	if not _engine_audio.playing:
		if _engine_audio.is_inside_tree(): _engine_audio.play()
		return
	var pb := _engine_audio.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null: return
	var frames := pb.get_frames_available()
	var f0 := (maxf(rpm, 1.0) / 60.0) * 2.0           # 4-cylinder: 2 firings per revolution
	var engine_load := 0.35 + throttle * 0.65
	var vol := 0.0 if not engine_on else 0.25 + engine_load * 0.3
	for i in frames:
		_audio_phase = fmod(_audio_phase + f0 / 22050.0, 1.0)
		var pulse := pow(1.0 - _audio_phase, 6.0) - 0.15
		var s := (pulse * 0.8 + sin(_audio_phase * TAU * 0.5) * 0.3 + (randf() - 0.5) * 0.08 * engine_load) * vol
		s += (randf() - 0.5) * 0.25 * sliding        # tyre noise
		pb.push_frame(Vector2(s, s))

func corners(margin := 0.0) -> Array:
	var xf := global_transform
	var hl: float = spec.L / 2.0 + margin
	var hw: float = spec.W / 2.0 + margin
	var out := []
	for p in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1)]:
		out.append(xf * Vector3(p.y * hw, 0, p.x * hl))
	return out

func heading() -> float:
	var f := global_transform.basis.z
	return atan2(f.x, f.z)

func front_bumper() -> Vector3:
	return global_transform * Vector3(0, 0, spec.L / 2.0)

## wheel contact points (FL, FR, RL, RR) in world space
func wheel_points() -> Array:
	var out := []
	for w in wheels: out.append(global_transform * Vector3(w.rest_pos.x, 0, w.rest_pos.z))
	return out

func kmh() -> float:
	return absf(speed) * 3.6
