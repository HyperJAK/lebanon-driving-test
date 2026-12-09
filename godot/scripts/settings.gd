extends Node
## Graphics presets (Low for Intel integrated GPUs, Ultra for RTX) and game options (driving feel, camera,
## mirrors). Everything is saved to user://settings.cfg. Add an option: put a default in OPTS and a row in
## Screens.options(); read it anywhere as Settings.o.<name>.

const PRESETS := {
	"low":    {"scale": 0.75, "msaa": 0, "shadows": 1024, "ssao": false, "ssr": false, "glow": false, "sdfgi": false, "fog": false, "draw": 400.0},
	"medium": {"scale": 1.0,  "msaa": 1, "shadows": 2048, "ssao": true,  "ssr": false, "glow": true,  "sdfgi": false, "fog": true,  "draw": 700.0},
	"high":   {"scale": 1.0,  "msaa": 2, "shadows": 4096, "ssao": true,  "ssr": true,  "glow": true,  "sdfgi": false, "fog": true,  "draw": 1200.0},
	"ultra":  {"scale": 1.0,  "msaa": 2, "shadows": 4096, "ssao": true,  "ssr": true,  "glow": true,  "sdfgi": true,  "fog": true,  "draw": 2000.0},
}
## Game options and their defaults.
const OPTS := {
	# steering: "wheel" = keys turn the steering wheel gradually (like Truck Simulator), "direct" = arcade
	"steer_mode": "wheel",
	"steer_speed": 1.1,      # how fast the wheel turns while a key is held (full lock per second)
	"steer_return": 1.4,     # self-centring when you let go (0 = the wheel stays where you leave it)
	"steer_lock": 1.0,       # max road-wheel angle multiplier
	"speed_sens": 0.7,       # how much steering is reduced at high speed (0 = none)
	"throttle_rise": 1.4,    # pedal travel per second with a keyboard
	"brake_rise": 2.5,
	"grip": 1.0,             # tyre grip multiplier
	"assist": true,          # stability assist
	"mouse_sens": 0.15,
	"invert_y": false,
	"fov": 68.0,             # chase camera
	"fp_fov": 72.0,          # driver's seat
	"cam_return": 1.5,       # seconds before the chase camera swings back behind the car
	"seat_up": 0.0, "seat_fwd": 0.0, "seat_side": 0.0,   # driver's head offset (m)
	"mirrors": "high",       # off / low / high
	"hud_mirrors": true,     # show the mirrors at the top of the screen in outside views
	"show_keys": true,
}
var preset := "high"
var g: Dictionary = PRESETS["high"].duplicate()
var o: Dictionary = OPTS.duplicate()
var selected_car := "picanto"

func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		preset = cfg.get_value("gfx", "preset", preset)
		selected_car = cfg.get_value("game", "car", selected_car)
		for k in OPTS:
			o[k] = cfg.get_value("opts", k, OPTS[k])
	g = PRESETS.get(preset, PRESETS["high"]).duplicate()

func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("gfx", "preset", preset)
	cfg.set_value("game", "car", selected_car)
	for k in o:
		cfg.set_value("opts", k, o[k])
	cfg.save("user://settings.cfg")

## Apply viewport + environment settings to a scene's WorldEnvironment and sun.
func apply(viewport: Viewport, env: Environment, sun: DirectionalLight3D) -> void:
	viewport.scaling_3d_scale = g.scale
	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][g.msaa]
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if g.msaa == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	RenderingServer.directional_shadow_atlas_set_size(g.shadows, true)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0 if g.shadows < 4096 else 200.0
	env.ssao_enabled = g.ssao
	env.ssr_enabled = g.ssr
	env.glow_enabled = g.glow
	env.sdfgi_enabled = g.sdfgi
	env.volumetric_fog_enabled = false
	env.fog_enabled = g.fog
