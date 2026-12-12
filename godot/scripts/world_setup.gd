class_name WorldSetup
## Shared sky / sun / post-processing for every driving scene (day or night), using the graphics preset.

static func create(parent: Node, night: bool) -> Array:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = load("res://assets/hdri/" + ("moonless_golf.hdr" if night else "kloofendal_48d_partly_cloudy_puresky.hdr"))
	pano.energy_multiplier = 0.35 if night else 1.0
	sky.sky_material = pano
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6 if night else 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.1 if night else 1.05
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.15
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.ssil_enabled = false
	env.glow_intensity = 0.6 if night else 0.35
	env.glow_bloom = 0.08
	env.fog_light_color = Color(0.08, 0.1, 0.14) if night else Color(0.74, 0.79, 0.86)
	env.fog_density = 0.0012 if night else 0.0007
	env.fog_aerial_perspective = 0.7
	env.sdfgi_use_occlusion = true
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0) if not night else Vector3(-60, 40, 0)
	sun.light_energy = 0.08 if night else 1.35
	sun.light_color = Color(0.6, 0.7, 1.0) if night else Color(1.0, 0.95, 0.88)
	sun.shadow_bias = 0.03
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	parent.add_child(sun)
	Settings.apply(parent.get_viewport(), env, sun)
	return [env, sun]
