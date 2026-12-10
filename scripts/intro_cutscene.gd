class_name IntroCutscene
extends CanvasLayer
## The opening of the game, played once per run (GameState.intro_done). Any key or button skips it.
## Shot by shot, cutting between the pilot's eyes and the camera behind them:
##
##   POV        First person, in the pilot's seat. The cabin is dark; ahead, the huge windshield.
##              Stars stream past, Araxys rises over the dash, and its glow comes in through the
##              glass and lights the cabin more and more. The nose strobe blinks out past the glass.
##              Mission Control: you are closing in on the planet.
##   OSH        Over the pilot's shoulder: helmet and antenna, the planet filling the windshield.
##              The crew before you built the base and went silent.
##   ORBIT      Outside: the ship gliding in toward the planet. Your mission: make it livable.
##   POV_FIRE   First person again: re-entry fire fills the windshield and lights the cabin
##              orange, the cabin shakes, the master alarm washes it red. A solar storm - the
##              radiation warning breaks up into static, the console sparks, the screens die.
##   OSH_FIRE   Over the shoulder, shaking hard, SIGNAL LOST.
##   OUTSIDE    White-out, then the planet: the ship streaks in out of control and ploughs into
##              the dust by the base (CrashSite plays the fall, the trench and the impact). When
##              the dust settles something thumps on the hatch, it blows off, and the astronaut
##              steps out into the doorway and hops down. A last broken call, then DAY 1.
##
## The cockpit is one 3D model rendered from both seats (tools/intro_cockpit.py), in light
## layers: <view>_base (the shapes, drawn very dark: the cabin has no lights on), _glow (what
## light through the windshield reaches: tinted by the planet, then by re-entry fire), _red
## (what the alarm lamps reach) and _emit (screens, the antenna bulb: they glow on their own).
## The glass is see-through: space, the planet or the fire is drawn behind it. intro.json gives
## each view's anchors (the vanishing point, the window, the strobe, the console lights, the
## screens, where it sparks). Every line and name is in data/bot_story.json ("intro", {PLANET}).
## The stage is drawn in screen pixels on this layer (above the world and its turn overlay,
## below the UI's own modal layers); it is UI, so DayNight never grades it.
##
## The earlier version, the cockpit as an isometric cut-away room, is IntroCutsceneRoom
## (overworld --intro-design=room). With the satellite crash design (no hatch in fx.crash) the
## cockpit shots still play; the astronaut is simply standing at the base when it is over.

signal finished

const DATA := "res://assets/intro/intro.json"
const ART := "res://assets/intro/"
const VOID := Color("#0b0915")
const BAR := 18                                   # letterbox bars, top and bottom
const RADIO_LOW := Rect2(40, 154, 304, 38)        # outside: the bot's plate, over the ground
const RADIO_HIGH := Rect2(40, 24, 304, 38)        # in the cockpit: up over the sky, clear of the dash and the hands
const CPS := 34.0                                  # letters a second on the radio
const TEXT := Color("#f2f0f8")
const ACCENT := Color("#7fe6cf")
const FAULT := Color("#ff5a4a")
const DIM := Color("#6a6385")
const STAR_COLS: Array[Color] = [Color("#fbfbff"), Color("#fbfbff"), Color("#7fe6cf"), Color("#efb950"), Color("#b8a9e8")]
const FIRE: Array[Color] = [Color("#2a0f1e"), Color("#5a1a2e"), Color("#b8322e"), Color("#ff7a3a"), Color("#ffd27a"),
		Color("#fff4d0")]
const GARBLE := "%/<>?!-:"                         # PixelFont's own symbols
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

## How the cabin's layers are tinted: the shapes very dark, then each light's colour.
const CABIN := Color(0.30, 0.27, 0.40)
const PLANET_LIGHT := Color(1.0, 0.72, 0.60)
const FIRE_LIGHT := Color(1.0, 0.56, 0.32)
const ALARM_LIGHT := Color(1.0, 0.36, 0.34)

## When each shot starts (seconds from the top). OUTSIDE's beats follow CrashSite's landing.
const T_OSH := 6.4
const T_ORBIT := 11.8
const T_DESCENT := 17.2
const T_OSH_FIRE := T_DESCENT + 5.2
const T_OUTSIDE := T_DESCENT + 7.8

enum Shot { POV, OSH, ORBIT, POV_FIRE, OSH_FIRE, OUTSIDE }

var _player: Player
var _crash: CrashSite
var _ambience: WorldAmbience
var _data: Dictionary
var _lines: Dictionary
var _shot := Shot.POV
var _t := 0.0
var _st := 0.0                                     # time in this shot
var _beats: Array = []                            # [time, Callable], soonest first
var _over := false
var _ending := -1.0                               # seconds into the closing (bars sliding out)

var _stage: Node2D                                 # everything that shakes
var _space: Node2D                                 # the void, stars, re-entry fire
var _planet: Sprite2D
var _air: Node2D                                   # additive: the planet's air, glass reflections
var _ship: Sprite2D
var _layers := {}                                  # base / glow / red / emit -> Sprite2D
var _textures := {}                                # "pov_base" -> Texture2D
var _fx: Node2D                                    # console lights, the strobe's core, sparks
var _glow: Node2D                                  # additive: halos round lights, the alarm's wash
var _top: Node2D                                   # radio, bars, fades: never shake
var _view: Dictionary = {}                         # the current cockpit view's anchors
var _stars: Array = []                            # [angle, start, speed, colour, phase]
var _streaks: Array = []                          # [angle, start, speed, length]
var _sparks: Array = []                           # [pos, vel, age, life]
var _halos := {}

var _shake := 0.0
var _fade := 1.0                                   # black over everything (the start)
var _fade_time := 0.7                              # how long the current fade from black takes
var _flash := 0.0                                  # white (the cut to the planet)
var _alarm := false
var _screens_dead := false
var _ship_from := Vector2(-70, 64)                 # in from off the left, toward the planet
var _ship_to := Vector2(156, 96)

var _say := ""                                     # the radio line on the plate
var _break := -1                                   # where it breaks up (index), -1 never
var _shown := 0.0
var _broke := false
var _lost := false
var _faint := false
var _talking := false

var _emerge := 0                                   # 0 waiting, 1 in the doorway, 2 stepping out, 3 hopping, 4 down


func setup(player: Player, crash: CrashSite, ambience: WorldAmbience) -> void:
	_player = player
	_crash = crash
	_ambience = ambience
	_data = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	_lines = GameState.story.data["intro"]
	layer = 11
	_build()


func play() -> void:
	_crash.hold = true
	_crash.prepare_intro()
	_ambience.quiet = true
	_player.controls_enabled = false
	_player.sprite.visible = false
	_player.shadow.visible = false
	_shot = Shot.POV
	_show_shot()
	_at(0.0, func() -> void: Audio.loop("intro_cockpit_hum", "intro:hum"))
	_at(1.0, func() -> void: _radio(_text("approach", 0)))
	_at(T_OSH, func() -> void: _cut(Shot.OSH, 0.0))
	_at(T_OSH + 0.5, func() -> void: _radio(_text("orbit", 0)))
	_at(T_ORBIT, func() -> void: _cut(Shot.ORBIT, 0.6))
	_at(T_ORBIT + 0.6, func() -> void: _radio(_text("orbit", 1)))
	_at(T_DESCENT, func() -> void: _cut(Shot.POV_FIRE, 0.5))
	_at(T_DESCENT + 0.5, func() -> void: _radio(_text("descent", 0)))
	_at(T_DESCENT + 1.0, func() -> void:
		_alarm = true
		Audio.loop("intro_alarm", "intro:alarm"))
	_at(T_DESCENT + 3.4, func() -> void: _radio(_text("descent", 1)))
	_at(T_OSH_FIRE, func() -> void: _cut(Shot.OSH_FIRE, 0.0))
	_at(T_OUTSIDE, func() -> void: _cut(Shot.OUTSIDE, 0.0))


func _build() -> void:
	_stage = Node2D.new()
	add_child(_stage)
	_space = Node2D.new()
	_space.draw.connect(_draw_space)
	_stage.add_child(_space)
	var p: Dictionary = _data["planet_big"]
	_planet = Sprite2D.new()
	_planet.texture = load(ART + p["file"])
	_planet.hframes = int(p["frames"])
	_planet.centered = false
	_stage.add_child(_planet)
	_ship = Sprite2D.new()
	_ship.texture = load(ART + _data["ship"]["file"])
	_ship.centered = false
	_stage.add_child(_ship)
	_air = Node2D.new()
	_air.material = _additive()
	_air.draw.connect(_draw_air)
	_stage.add_child(_air)
	for view in ["pov", "osh"]:
		for k in ["base", "glow", "red", "emit"]:
			_textures["%s_%s" % [view, k]] = load(ART + str(_data[view]["layers"][k]))
	for k in ["base", "glow", "red", "emit"]:
		var s := Sprite2D.new()
		s.centered = false
		_stage.add_child(s)
		_layers[k] = s
	_fx = Node2D.new()
	_fx.draw.connect(_draw_fx)
	_stage.add_child(_fx)
	_glow = Node2D.new()
	_glow.material = _additive()
	_glow.draw.connect(_draw_glow)
	_stage.add_child(_glow)
	_top = Node2D.new()
	_top.draw.connect(_draw_top)
	add_child(_top)
	var rs := RandomNumberGenerator.new()
	rs.seed = 7101
	for i in 150:
		_stars.append([rs.randf() * TAU, rs.randf(), rs.randf_range(0.5, 1.4), STAR_COLS[rs.randi() % STAR_COLS.size()],
				rs.randf() * TAU])
	for i in 60:
		_streaks.append([rs.randf() * TAU, rs.randf(), rs.randf_range(0.8, 1.6), rs.randf_range(8, 26)])


static func _additive() -> CanvasItemMaterial:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return add


# ---------------------------------------------------------------- the timeline
func _at(t: float, what: Callable) -> void:
	_beats.append([t, what])
	_beats.sort_custom(func(a, b): return a[0] < b[0])


## A cut to the next shot: hard (fade 0), or through black for that many seconds.
func _cut(s: Shot, fade: float) -> void:
	_shot = s
	_st = 0.0
	_fade = 1.0 if fade > 0.0 else 0.0
	_fade_time = maxf(fade, 0.01)
	_show_shot()
	match s:
		Shot.POV_FIRE:
			Audio.loop("crash_roar", "intro:roar", null, 0.5)
		Shot.OUTSIDE:
			_fade = 0.0
			_flash = 1.0                                   # white-out: the storm, the fall
			_say = ""
			_lost = false
			_alarm = false
			for key in ["intro:hum", "intro:alarm", "intro:roar", "intro:static"]:
				Audio.release(key)
			_ambience.quiet = false
			_crash.landed.connect(_on_landed, CONNECT_ONE_SHOT)
			_crash.finished.connect(_on_crash_over, CONNECT_ONE_SHOT)
			_crash.start_fall()



func _inside() -> bool:
	return _shot in [Shot.POV, Shot.OSH, Shot.POV_FIRE, Shot.OSH_FIRE]


func _fire() -> bool:
	return _shot == Shot.POV_FIRE or _shot == Shot.OSH_FIRE


func _show_shot() -> void:
	var inside := _inside()
	var view := "osh" if _shot == Shot.OSH or _shot == Shot.OSH_FIRE else "pov"
	_view = _data[view] if inside else {}
	for k in _layers:
		var s: Sprite2D = _layers[k]
		s.visible = inside
		s.texture = _textures["%s_%s" % [view, k]]
	_planet.visible = _shot == Shot.POV or _shot == Shot.OSH or _shot == Shot.ORBIT
	_ship.visible = _shot == Shot.ORBIT
	_space.visible = _shot != Shot.OUTSIDE
	_air.visible = _shot != Shot.OUTSIDE


## The wreck is down. Once the dust has thinned, the hatch.
func _on_landed() -> void:
	if not _crash.has_hatch():
		return
	var t := _t
	_at(t + 1.0, func() -> void: _player.camera.focus_override = _crash.door_point())
	_at(t + 1.4, func() -> void: _player.camera.set_level(0))
	_at(t + 2.4, func() -> void: _crash.thump(0.45))
	_at(t + 3.3, func() -> void: _crash.thump(1.0))
	_at(t + 4.1, func() -> void: _crash.pop_hatch())
	_at(t + 4.1 + CrashSite.LID_FLIGHT + 0.35, _step_into_doorway)


func _on_crash_over() -> void:
	if not _crash.has_hatch():
		_close()


func _step_into_doorway() -> void:
	var exit := _crash.exit_world()
	var door := _crash.doorway_world()
	var feet := _player.terrain.height_at(exit) + _crash.sill_height()
	_player.ignore_occlusion = true
	_player.sprite.visible = true
	_player.shadow.visible = true
	_player.puppet_raise(door, feet, exit - door)
	_player.sprite.modulate = Color(0.18, 0.16, 0.24)        # still in the dark of the cabin
	var tw := create_tween()
	tw.tween_property(_player.sprite, "modulate", Color.WHITE, 0.55)
	_emerge = 1
	_at(_t + 0.9, func() -> void: _emerge = 2)


func _emerge_step(delta: float) -> void:
	match _emerge:
		2:
			if _player.puppet_walk(_crash.exit_world(), 0.45, delta):
				_player.puppet_hop(70.0)
				_emerge = 3
		3:
			if _player.is_settled():
				_emerge = 4
				var t := _t
				_player.puppet = true
				_player.puppet_face(Vector2(-1, -1))              # looking round: the base, the trench
				_at(t + 0.4, func() -> void:
					_faint = true
					_radio(_text("after", 0)))
				_at(t + 1.1, func() -> void: _player.puppet_face(Vector2(1, -1)))
				_at(t + 2.2, func() -> void: _player.puppet_face(Vector2(0, -1)))
				_at(t + 3.6, _close)


## Hand the game over: bars out, the camera back on the astronaut, the controls on.
func _close() -> void:
	if _over:
		return
	_over = true
	_ending = 0.0
	_emerge = 0
	_say = ""
	Audio.release("intro:static")
	_crash.hold = false
	_ambience.quiet = false
	_player.ignore_occlusion = false
	_player.puppet = false
	_player.sprite.modulate = Color.WHITE
	_player.sprite.visible = true
	_player.shadow.visible = true
	# a beat later: the key that skipped (Space, F...) must not also jump or use the tool
	var player := _player
	get_tree().create_timer(0.2).timeout.connect(func() -> void: player.controls_enabled = true)
	_player.camera.release_focus()
	_player.camera.set_level(0)
	finished.emit()


## Any key or button: straight to the end - the wreck down and open, the astronaut beside it.
func _skip() -> void:
	if _over:
		return
	for key in ["intro:hum", "intro:alarm", "intro:roar", "intro:static"]:
		Audio.release(key)
	_beats.clear()
	_shot = Shot.OUTSIDE
	_show_shot()
	_crash.skip_to_end()
	if _crash.has_hatch():
		_player.teleport(_crash.exit_world())
		_player.puppet_face(Vector2(0, -1))
	_player.camera.focus_override = null
	_player.camera.snap()
	_fade = 0.0
	_flash = 0.0
	_close()
	_ending = 0.5                                       # the bars just go


func _input(event: InputEvent) -> void:
	if _over or _t < 0.4 or event.is_echo():
		return
	if (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) and event.is_pressed():
		get_viewport().set_input_as_handled()
		_skip()


func _process(delta: float) -> void:
	_t += delta
	_st += delta
	while not _beats.is_empty() and _beats[0][0] <= _t:
		var b: Array = _beats.pop_front()
		(b[1] as Callable).call()
	if _t > 0.2:
		_fade = maxf(0.0, _fade - delta / _fade_time)
	_flash = maxf(0.0, _flash - delta / 0.9)
	_emerge_step(delta)
	_type(delta)
	_light()
	var sway := Vector2.ZERO
	match _shot:
		Shot.POV:
			var k := clampf(_st / T_OSH, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 2.0)
			_planet.position = (Vector2(214, 300).lerp(Vector2(214, 196), e) - _planet_centre()).round()
			_planet.frame = int(_t * 1.4) % _planet.hframes
			sway = Vector2(sin(_t * 1.3) * 0.7, sin(_t * 1.9) * 0.6)    # the engines' hum in the seat
			_shake = 0.0
		Shot.OSH:
			_planet.position = (Vector2(292, 196).lerp(Vector2(292, 186), clampf(_st / 5.0, 0.0, 1.0)) - _planet_centre()).round()
			_planet.frame = int(_t * 1.4) % _planet.hframes
			sway = Vector2(sin(_t * 1.1) * 0.6, sin(_t * 1.7) * 0.5)
			_shake = 0.0
		Shot.ORBIT:
			_planet.position = (Vector2(326, 250) - _planet_centre()).round()
			_planet.frame = int(_t * 1.4) % _planet.hframes
			var k := clampf(_st / (T_DESCENT - T_ORBIT), 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 2.0)
			_ship.position = (_ship_from.lerp(_ship_to, e) + Vector2(0, sin(_t * 2.2) * 1.5)).round()
			_shake = 0.0
		Shot.POV_FIRE:
			_shake = 0.9 + 2.4 * clampf(_st / (T_OSH_FIRE - T_DESCENT), 0.0, 1.0)
		Shot.OSH_FIRE:
			_shake = 3.4
		Shot.OUTSIDE:
			_shake = 0.0
	if _shake > 0.4:
		_stage.position = Vector2(randf_range(-_shake, _shake), randf_range(-_shake, _shake)).round()
	else:
		_stage.position = sway.round()
	_update_sparks(delta)
	if _ending >= 0.0:
		_ending += delta
		if _ending > 1.2:
			queue_free()
	_space.queue_redraw()
	_air.queue_redraw()
	_fx.queue_redraw()
	_glow.queue_redraw()
	_top.queue_redraw()


## The cabin's light, layer by layer: dark shapes; the planet's glow (rising as it does) or the
## fire of re-entry through the glass; the alarm's red pulse; screens that flicker, then die.
func _light() -> void:
	if not _inside():
		return
	(_layers["base"] as Sprite2D).modulate = CABIN
	var glow := 0.0
	var tint := PLANET_LIGHT
	match _shot:
		Shot.POV:
			glow = 0.25 + 0.7 * clampf(_st / T_OSH, 0.0, 1.0)
		Shot.OSH:
			glow = 0.95
		Shot.POV_FIRE, Shot.OSH_FIRE:
			tint = FIRE_LIGHT
			glow = 0.6 + 0.25 * sin(_t * 13.0) + 0.15 * sin(_t * 31.0)
	(_layers["glow"] as Sprite2D).modulate = Color(tint, clampf(glow, 0.0, 1.0))
	var red := 0.0
	if _alarm:
		red = 0.62 * (0.5 + 0.5 * sin(_t * TAU * 1.5))
	(_layers["red"] as Sprite2D).modulate = Color(ALARM_LIGHT, red)
	var emit := 0.62 + 0.06 * sin(_t * 23.0)                    # the screens, turned down for flight
	if _screens_dead:
		emit = 0.18 if randf() < 0.12 else 0.0                # a dying flicker
	elif _broke:
		emit = 1.0 if randf() < 0.5 else 0.25                  # garbling as the console shorts out
	(_layers["emit"] as Sprite2D).modulate = Color(1, 1, 1, emit)


func _planet_centre() -> Vector2:
	return _v(_data["planet_big"]["centre"])


# ---------------------------------------------------------------- the radio
func _text(group: String, i: int) -> String:
	return GameState.story.text(str((_lines[group] as Array)[i]))


func _radio(line: String) -> void:
	_break = line.find("|")
	_say = line.replace("|", "")
	_shown = 0.0
	_broke = false
	_talking = true
	Audio.play("intro_radio_blip")
	Audio.loop("intro_radio_static", "intro:static")


func _type(delta: float) -> void:
	if _say == "":
		return
	var speed := CPS * (3.0 if _broke else 1.0) * (0.7 if _faint else 1.0)
	_shown = minf(_shown + speed * delta, float(_say.length()))
	if _break >= 0 and not _broke and _shown >= _break:
		_broke = true                                   # the storm takes the signal, and the console with it
		_lost = true
		Audio.play("intro_radio_glitch")
		Audio.release("intro:static")
		for p in _view.get("sparks", []):
			for i in 9:
				var a := randf_range(-PI, 0.0)
				_sparks.append([_v(p), Vector2(cos(a), sin(a)) * randf_range(30.0, 90.0), 0.0, randf_range(0.3, 0.7)])
		get_tree().create_timer(0.6).timeout.connect(func() -> void: _screens_dead = true)
	if _talking and _shown >= _say.length():
		_talking = false
		if not _lost:
			Audio.release("intro:static")


func _update_sparks(delta: float) -> void:
	var i := 0
	while i < _sparks.size():
		var s: Array = _sparks[i]
		s[2] += delta
		if s[2] >= s[3]:
			_sparks.remove_at(i)
			continue
		s[1] += Vector2(0, 160.0) * delta
		s[0] += s[1] * delta
		i += 1


# ---------------------------------------------------------------- drawing
func _vanish() -> Vector2:
	return _v(_view["vanish"]) if not _view.is_empty() else Vector2(80, 70)


## Behind the glass: the void and the stars streaming out from where the ship is heading, or the
## fire of re-entry, banded rings pouring out past the windshield.
func _draw_space() -> void:
	_space.draw_rect(Rect2(0, 0, 384, 216), VOID)
	var vp := _vanish()
	if _fire():
		_space.draw_rect(Rect2(0, 0, 384, 216), FIRE[1])
		# sheets of plasma pouring outward round the nose: wavering rings, hottest at the heart
		var rings := 14
		var spacing := 22.0
		var reach := rings * spacing
		var radii: Array[float] = []
		for i in rings:
			radii.append(fposmod(i * spacing + _st * 52.0, reach))
		radii.sort()
		for idx in range(rings - 1, -1, -1):
			var r := radii[idx] + 10.0
			var k := r / reach
			var hot := (1.0 - k) * 4.2 + 0.5 * sin(_t * 11.0 + idx * 1.9) + float(idx % 2) * 0.7
			var pts := PackedVector2Array()
			for j in 36:
				var a := j / 36.0 * TAU
				var wob := 1.0 + 0.07 * sin(a * 5.0 + _t * 4.0 + idx * 1.7) + 0.05 * sin(a * 9.0 - _t * 7.0 + idx)
				pts.append((vp + Vector2(cos(a), sin(a)) * r * wob).round())
			_space.draw_colored_polygon(pts, FIRE[clampi(int(hot), 1, 4)])
		_space.draw_circle(vp, 13.0 + 2.0 * sin(_t * 17.0), FIRE[4])
		_space.draw_circle(vp, 6.0, FIRE[5])
		for s in _streaks:
			var dir := Vector2(cos(s[0]), sin(s[0]))
			var u := fposmod(float(s[1]) + _st * 0.9 * float(s[2]), 1.0)
			var d := 10.0 + 250.0 * u * u
			var l: float = s[3] * (0.4 + u)
			_space.draw_line((vp + dir * d).round(), (vp + dir * (d + l)).round(), FIRE[4], 1.0)
			_space.draw_rect(Rect2((vp + dir * (d + l)).round(), Vector2.ONE), FIRE[5])
		return
	var speed := 0.05 if _shot == Shot.ORBIT else 0.16
	for s in _stars:
		var u := fposmod(float(s[1]) + _t * speed * float(s[2]), 1.0)
		var dir := Vector2(cos(s[0]), sin(s[0]))
		var d := 4.0 + 260.0 * u * u
		var p := (vp + dir * d).round()
		var c: Color = s[3]
		var tw := 0.6 + 0.4 * sin(_t * 1.7 + s[4])
		c.a = clampf(0.25 + u * 1.2, 0.0, 1.0) * tw
		_space.draw_rect(Rect2(p, Vector2.ONE), c)
		if u > 0.55 and _shot != Shot.ORBIT:                 # the near ones streak
			var tail := (vp + dir * (d - 3.0 - 10.0 * (u - 0.55))).round()
			_space.draw_line(tail, p, Color(c, c.a * 0.45), 1.0)


## Light on and through the glass: the planet's air, and a few faint reflections on the windshield.
func _draw_air() -> void:
	if _planet.visible:
		var c := _planet.position + _planet_centre()
		var r := int(float(_data["planet_big"]["radius"])) + 14
		_air.draw_texture(_halo(r), c - Vector2(r, r), Color(0.95, 0.45, 0.32, 0.26))
		_air.draw_arc(c, float(_data["planet_big"]["radius"]) + 1.5, 0.0, TAU, 120, Color(1.0, 0.62, 0.48, 0.35), 2.0)
	if _inside():
		var w: Array = _view["window"]
		var shine := 0.05 if not _fire() else 0.09
		for i in 3:
			var x := float(w[0]) + float(w[2]) * (0.18 + 0.1 * i)
			_air.draw_line(Vector2(x, w[1]).round(), Vector2(x - 46.0, float(w[1]) + 80.0).round(), Color(1, 1, 1, shine), 1.0)
		var x2 := float(w[0]) + float(w[2]) * 0.72
		_air.draw_line(Vector2(x2, w[1]).round(), Vector2(x2 - 30.0, float(w[1]) + 52.0).round(), Color(1, 1, 1, shine * 0.7), 1.0)


## The cockpit's small lights: console lamps blinking, the nose strobe, the antenna bulb, sparks.
func _draw_fx() -> void:
	if _inside():
		for led in _view["leds"]:
			var on := sin(_t * TAU * float(led["rate"]) + float(led["phase"])) > 0.0
			if _screens_dead:
				on = randf() < 0.05
			if on:
				var col := Color(str(led["col"]))
				if _alarm and not _screens_dead:
					col = FAULT if int(_t * 3.0) % 2 == 0 else col
				_fx.draw_rect(Rect2(_v(led["px"]).round(), Vector2(2, 1)), col)
		if _strobe_on():
			_fx.draw_rect(Rect2(_v(_view["strobe"]).round() - Vector2(1, 1), Vector2(2, 2)), Color("#ffd6bf"))
	for s in _sparks:
		var k: float = s[2] / s[3]
		var col: Color = FIRE[5] if k < 0.3 else (FIRE[4] if k < 0.65 else FIRE[3])
		_fx.draw_rect(Rect2((s[0] as Vector2).round(), Vector2.ONE), col)


## The ship's strobe: a double flash every 1.4 seconds.
func _strobe_on() -> bool:
	var ph := fposmod(_t, 1.4)
	return ph < 0.07 or (ph > 0.2 and ph < 0.27)


## Light: the strobe's flash, the console lamps' little halos, the alarm's red wash, the antenna
## bulb, the ship's engines out in space.
func _draw_glow() -> void:
	if _inside():
		if _strobe_on():
			_glow.draw_texture(_halo(10), _v(_view["strobe"]) - Vector2(10, 10), Color(1.0, 0.35, 0.25, 0.9))
		if _view.has("bulb"):
			var b := 0.6 + 0.4 * sin(_t * 3.0)
			if _alarm:
				b = 1.0 if int(_t * 4.0) % 2 == 0 else 0.2
			_glow.draw_texture(_halo(6), _v(_view["bulb"]) - Vector2(6, 6), Color(1.0, 0.8, 0.4, 0.7 * b))
		if _alarm:
			var pulse := 0.5 + 0.5 * sin(_t * TAU * 1.5)
			_glow.draw_rect(Rect2(-8, -8, 400, 232), Color(0.55, 0.05, 0.04, 0.12 * pulse))
		var w: Array = _view["window"]                        # light spilling in under the glass
		if _fire():
			_glow.draw_rect(Rect2(float(w[0]), float(w[1]) + float(w[3]) - 4.0, float(w[2]), 10.0),
					Color(0.6, 0.25, 0.08, 0.12 + 0.06 * sin(_t * 13.0)))
		elif _planet.visible:
			var a := (_layers["glow"] as Sprite2D).modulate.a
			_glow.draw_rect(Rect2(float(w[0]), float(w[1]) + float(w[3]) - 3.0, float(w[2]), 8.0), Color(0.45, 0.2, 0.12, 0.1 * a))
	if _ship.visible:
		for e in _data["ship"]["engines"]:
			var p: Vector2 = _ship.position + _v(e)
			var fl := 0.75 + 0.25 * sin(_t * 31.0)
			_glow.draw_texture(_halo(5), p - Vector2(5, 5), Color(1.0, 0.75, 0.35, fl))


## Over everything, never shaking: the radio plate, the letterbox bars, the fades.
func _draw_top() -> void:
	if _say != "":
		_draw_radio()
	var k := 1.0 if _ending < 0.0 else clampf(1.0 - _ending / 0.6, 0.0, 1.0)
	var h := roundf(BAR * k)
	if h > 0.0:
		_top.draw_rect(Rect2(0, 0, 384, h), VOID)
		_top.draw_rect(Rect2(0, 216 - h, 384, h), VOID)
		if _ending < 0.0 and _t > 0.6:
			var hint := str(_lines.get("skip", "ANY KEY: SKIP"))
			PixelFont.draw(_top, Vector2(384 - 8 - PixelFont.width(hint), 216 - 11), hint, DIM)
	if _fade > 0.0:
		_top.draw_rect(Rect2(0, 0, 384, 216), Color(VOID, clampf(_fade, 0.0, 1.0)))
	if _flash > 0.0:
		_top.draw_rect(Rect2(0, 0, 384, 216), Color(1.0, 0.95, 0.85, _flash * _flash))


## The radio in the time panel's plate style (§7.5), as the bot's dialogue draws it: the speaker
## on a tab, the line typing out; where the storm breaks the signal the letters turn to static.
## In the cockpit it sits up over the sky, clear of the dash and the pilot's hands.
func _draw_radio() -> void:
	var r := RADIO_HIGH if _inside() else RADIO_LOW
	var jolt := Vector2(randi_range(-1, 1), 0) if _lost and _shown < _say.length() else Vector2.ZERO
	r.position += jolt
	var alpha := (0.55 + 0.45 * float(int(_t * 9.0) % 3 != 0)) if _faint else 1.0
	_plate_rect(r, alpha)
	var speaker := str(_lines["lost"]) if _lost else str(_lines["speaker"])
	var tab := Rect2(r.position + Vector2(6, -6), Vector2(PixelFont.width(speaker) + 8, 9))
	if r.position.y < 40.0:
		tab.position.y = r.position.y + r.size.y - 3              # up top, the tab hangs below the plate
	_top.draw_rect(tab, Color(DayClock.EDGE, alpha))
	_top.draw_rect(tab.grow(-1), Color(Color("#2a1418") if _lost else Color("#1b2a33"), alpha))
	PixelFont.draw(_top, tab.position + Vector2(4, 2), speaker, Color(FAULT if _lost else ACCENT, alpha))
	var rows := BotDialogue.wrap_text(_say, int(r.size.x) - 16)
	var left := int(_shown)
	var at := 0
	var rs := RandomNumberGenerator.new()
	rs.seed = int(_t * 12.0)
	for i in rows.size():
		var row: String = rows[i]
		var x := r.position.x + 8
		var y := r.position.y + 9 + i * 8
		for ch in row:
			if at >= left:
				break
			var broken := _break >= 0 and at >= _break
			var glyph := ch
			var col := TEXT
			var dy := 0
			if broken:
				col = FAULT if rs.randf() < 0.5 else TEXT
				dy = rs.randi_range(-1, 1)
				if ch != " " and ch != "." and rs.randf() < 0.45:
					glyph = GARBLE[rs.randi() % GARBLE.length()]
			PixelFont.draw(_top, Vector2(x, y + dy), glyph, Color(col, alpha), 1, Color(DayClock.EDGE, alpha))
			x += PixelFont.width(glyph) + 1
			at += 1
		at += 1                                           # the space the wrap ate


func _plate_rect(r: Rect2, alpha: float) -> void:
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	_top.draw_rect(Rect2(x + 1, y + 1, w - 2, h - 2), Color(DayClock.PLATE, DayClock.PLATE.a * alpha))
	_top.draw_rect(Rect2(x + 2, y, w - 4, 1), Color(DayClock.EDGE, alpha))
	_top.draw_rect(Rect2(x + 2, y + h - 1, w - 4, 1), Color(DayClock.EDGE, alpha))
	_top.draw_rect(Rect2(x, y + 2, 1, h - 4), Color(DayClock.EDGE, alpha))
	_top.draw_rect(Rect2(x + w - 1, y + 2, 1, h - 4), Color(DayClock.EDGE, alpha))
	for c in [Vector2(x + 1, y + 1), Vector2(x + w - 2, y + 1), Vector2(x + 1, y + h - 2), Vector2(x + w - 2, y + h - 2)]:
		_top.draw_rect(Rect2(c, Vector2.ONE), Color(DayClock.EDGE, alpha))
	_top.draw_rect(Rect2(x + 2, y + 1, w - 4, 1), Color(1, 1, 1, 0.07 * alpha))
	_top.draw_rect(Rect2(x + 2, y + h - 2, w - 4, 1), Color(FAULT if _lost else ACCENT, 0.5 * alpha))


## A soft round light, dithered in steps like the rest of the game's light (cached per radius).
func _halo(r: int) -> ImageTexture:
	if not _halos.has(r):
		var size := 2 * r + 1
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var d := Vector2(x - r, y - r).length() / float(r)
				var a := clampf(1.0 - d, 0.0, 1.0)
				a = a * a
				var step := floorf(a * 4.0) / 4.0
				var frac := a * 4.0 - floorf(a * 4.0)
				if frac * 16.0 > BAYER[(y % 4) * 4 + (x % 4)]:
					step += 0.25
				img.set_pixel(x, y, Color(1, 1, 1, clampf(step, 0.0, 1.0)))
		_halos[r] = ImageTexture.create_from_image(img)
	return _halos[r]


static func _v(a: Array) -> Vector2:
	return Vector2(a[0], a[1])
