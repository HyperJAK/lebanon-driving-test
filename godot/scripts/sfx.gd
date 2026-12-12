class_name Sfx
## Small synthesized cabin sounds (no audio files needed). Each is built once and shared.

const RATE := 22050
static var _cache := {}
static var _gen: AudioStreamGenerator

## The stream behind every sound that is computed while it plays (engine, siren). One for the whole game, never freed:
## a Godot playback only keeps a bare pointer to its generator, and the audio thread goes on reading it for a moment
## after the player is gone. Freeing the generator together with the car crashed the game now and then when leaving a drive.
static func generator() -> AudioStreamGenerator:
	if _gen == null:
		_gen = AudioStreamGenerator.new()
		_gen.mix_rate = RATE
		_gen.buffer_length = 0.1
	return _gen

static func _make(key: String, seconds: float, f: Callable, loop := false) -> AudioStreamWAV:
	if _cache.has(key): return _cache[key]
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n: data.encode_s16(i * 2, int(clampf(f.call(i / float(RATE)), -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n
	_cache[key] = w
	return w

## gear lever dropping into its slot
static func clunk() -> AudioStreamWAV:
	return _make("clunk", 0.12, func(t): return (sin(t * TAU * 140.0) * exp(-t * 60.0) * 0.8 + (randf() - 0.5) * exp(-t * 180.0) * 0.9))

## indicator relay: tick (on) and tock (off)
static func tick(on: bool) -> AudioStreamWAV:
	var f := 2300.0 if on else 1700.0
	return _make("tick%s" % on, 0.03, func(t): return (sin(t * TAU * f) * 0.5 + (randf() - 0.5) * 0.6) * exp(-t * 320.0))

## two-tone car horn, loops while held
static func horn() -> AudioStreamWAV:
	return _make("horn", 0.2, func(t): return (_saw(t * 420.0) + _saw(t * 505.0)) * 0.32, true)

static func _saw(x: float) -> float:
	var p := x - floorf(x)
	return lerpf(sin(p * TAU), 2.0 * p - 1.0, 0.45)

## handbrake ratchet / button
static func ratchet() -> AudioStreamWAV:
	return _make("ratchet", 0.22, func(t): return (randf() - 0.5) * exp(-fmod(t, 0.045) * 190.0) * 0.8)

## buckle
static func buckle() -> AudioStreamWAV:
	return _make("buckle", 0.1, func(t): return (sin(t * TAU * 1900.0) * 0.4 + (randf() - 0.5) * 0.7) * exp(-fmod(t, 0.05) * 160.0))

## body hit
static func thud() -> AudioStreamWAV:
	return _make("thud", 0.4, func(t): return (sin(t * TAU * 62.0) * 0.8 + (randf() - 0.5) * 0.9 * exp(-t * 25.0)) * exp(-t * 11.0))
