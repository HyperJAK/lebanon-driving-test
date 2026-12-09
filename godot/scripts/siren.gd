class_name Siren
## Flashing light bar + synthesized two-tone siren for emergency vehicles.

static func attach(car: Vehicle) -> void:
	var bar = Node3D.new()
	bar.position = Vector3(0, car.spec.H + 0.08, 0)
	var lights = []
	for side in [-1, 1]:
		var mi = MeshInstance3D.new(); var bm = BoxMesh.new(); bm.size = Vector3(0.5, 0.14, 0.25); mi.mesh = bm
		var m = StandardMaterial3D.new(); m.albedo_color = Color.RED if side < 0 else Color(0.1, 0.3, 1.0)
		m.emission_enabled = true; m.emission = m.albedo_color; mi.material_override = m
		mi.position.x = side * 0.28; bar.add_child(mi)
		var ol = OmniLight3D.new(); ol.light_color = m.albedo_color; ol.omni_range = 12.0; ol.position = mi.position + Vector3.UP * 0.2
		bar.add_child(ol)
		lights.append([m, ol])
	car.add_child(bar)
	var snd = AudioStreamPlayer3D.new()
	var gen = AudioStreamGenerator.new(); gen.mix_rate = 22050.0; gen.buffer_length = 0.1
	snd.stream = gen; snd.unit_size = 25.0; snd.volume_db = -4.0
	car.add_child(snd); snd.play()
	var phase = [0.0, 0.0]
	var t = Timer.new(); t.wait_time = 0.02; t.autostart = true; car.add_child(t)
	t.timeout.connect(func() -> void:
		phase[1] += 0.02
		var on = fmod(phase[1], 0.5) < 0.25
		lights[0][0].emission_energy_multiplier = 6.0 if on else 0.0; lights[0][1].light_energy = 3.0 if on else 0.0
		lights[1][0].emission_energy_multiplier = 0.0 if on else 6.0; lights[1][1].light_energy = 0.0 if on else 3.0
		var pb = snd.get_stream_playback() as AudioStreamGeneratorPlayback
		if pb == null: return
		var f = 650.0 + 250.0 * (1.0 if fmod(phase[1], 1.2) < 0.6 else 0.0)
		for i in pb.get_frames_available():
			phase[0] = fmod(phase[0] + f / 22050.0, 1.0)
			var v = (1.0 if phase[0] < 0.5 else -1.0) * 0.12
			pb.push_frame(Vector2(v, v)))
