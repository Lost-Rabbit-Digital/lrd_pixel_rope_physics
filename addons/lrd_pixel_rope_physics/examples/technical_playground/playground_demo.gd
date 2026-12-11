extends Node2D
## A sandbox for PixelRope's settings. Three ropes (one hanging free, one pinned at both ends
## whose end you can drag until it snaps, one draped over pegs) share the settings in the panel
## on the right; every change is applied live. The debug view draws each simulated point,
## colour-coded awake/asleep, with the rope's stretch ratio and state.
## [br]Controls: click the panel's arrows or press the key shown next to each setting (Shift
## steps backwards); drag any rope or the pinned rope's end with the mouse; R resets.
## With no input for a few seconds an autopilot drags the pinned rope and tours the settings.

const CHAIN_LINK := preload("res://addons/lrd_pixel_rope_physics/examples/rigid_bodies/chain_link.png")
const TWISTED_ROPE := preload("res://addons/lrd_pixel_rope_physics/examples/rigid_bodies/twisted_rope.png")
const IDLE_BEFORE_AUTOPILOT := 3.0
const STAGE_WIDTH := 880.0
const FLOOR_Y := 680.0
const ROPE_LENGTH := 260.0
const PINNED_START := Vector2(380, 150)
const PINNED_END := Vector2(700, 170)

## Each setting: label, hotkey, option names, option values. Index 0 of _choice is the default.
var _settings: Array[Dictionary] = [
	{"name": "Render mode", "key": KEY_1, "labels": ["PIXEL", "LINE", "LINE + texture", "SEGMENT_SPRITES"],
		"values": [0, 1, 2, 3]},
	{"name": "Line algorithm", "key": KEY_A, "labels": ["Bresenham", "DDA"],
		"values": [LineAlgorithms.LineAlgorithmType.BRESENHAM, LineAlgorithms.LineAlgorithmType.DDA]},
	{"name": "Pixel size", "key": KEY_P, "labels": ["3", "4", "6", "2"], "values": [3, 4, 6, 2]},
	{"name": "Segments", "key": KEY_N, "labels": ["30", "60", "12", "6"], "values": [30, 60, 12, 6]},
	{"name": "Substeps", "key": KEY_U, "labels": ["20", "40", "8", "2"], "values": [20, 40, 8, 2]},
	{"name": "Iterations", "key": KEY_I, "labels": ["1", "4", "10"], "values": [1, 4, 10]},
	{"name": "Gravity", "key": KEY_G, "labels": ["980 down", "300 down", "zero", "wind"],
		"values": [Vector2(0, 980), Vector2(0, 300), Vector2.ZERO, Vector2(500, 700)]},
	{"name": "Damping", "key": KEY_D, "labels": ["0.98", "0.995", "0.9", "1.0 (none)"],
		"values": [0.98, 0.995, 0.9, 1.0]},
	{"name": "Long-range tethers", "key": KEY_T, "labels": ["off", "on"], "values": [false, true]},
	{"name": "Sleeping", "key": KEY_S, "labels": ["off", "5 px/s"], "values": [0.0, 5.0]},
	{"name": "Break at stretch", "key": KEY_B, "labels": ["2.0x", "1.5x", "1.2x", "never"],
		"values": [2.0, 1.5, 1.2, 100.0]},
	{"name": "Collisions", "key": KEY_C, "labels": ["on", "off"], "values": [true, false]},
	{"name": "Debug view", "key": KEY_V, "labels": ["points", "off", "collision"], "values": [1, 0, 2]},
]
var _choice: Array[int] = []
var _value_labels: Array[Label] = []
var _rows: Array[Control] = []

var _ropes: Array[PixelRope] = []
var _pinned: PixelRope
var _hanging: PixelRope
var _overlay: Node2D
var _status: Label
var _idle_time := IDLE_BEFORE_AUTOPILOT
var _time := 0.0
var _tour_timer := 2.0
var _tour_step := 0
var _broken_time := 0.0
var _flash_row := -1
var _flash_time := 0.0


func _ready() -> void:
	for _s in _settings:
		_choice.append(0)
	_build_stage()
	_build_panel()
	_overlay = Node2D.new()
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_apply_all()


func _physics_process(delta: float) -> void:
	_time += delta
	_idle_time += delta
	if _idle_time >= IDLE_BEFORE_AUTOPILOT:
		_autopilot(delta)

	# A snapped rope comes back after a moment (or as soon as you let go of it).
	if _pinned.get_state() == PixelRope.RopeState.BROKEN:
		_broken_time += delta
		if _broken_time > 1.2 and _idle_time >= IDLE_BEFORE_AUTOPILOT:
			_pinned.end_position = PINNED_END
			_pinned.reset_rope()
	else:
		_broken_time = 0.0

	_flash_time = maxf(_flash_time - delta, 0.0)
	for i in _rows.size():
		_rows[i].modulate = Color(1.6, 1.4, 0.8) if i == _flash_row and _flash_time > 0.0 else Color.WHITE
	var awake := 0
	for rope in _ropes:
		if not rope.is_sleeping():
			awake += 1
	_status.text = "pinned rope: stretch %.2f  %s     awake ropes: %d / %d" % [
		_pinned.get_stretch_ratio() if _pinned.get_point_count() > 0 else 1.0,
		["NORMAL", "STRETCHED", "BROKEN"][_pinned.get_state()], awake, _ropes.size()]
	_overlay.queue_redraw()


## Drags the pinned rope's end around a loop that sometimes stretches it past its break point,
## plucks the hanging rope, and every few seconds changes one setting.
func _autopilot(delta: float) -> void:
	var t := _time * 0.8
	var reach := 200.0 + 170.0 * maxf(sin(_time * 0.37), 0.0)
	_pinned.end_position = PINNED_START + Vector2(150.0 + cos(t) * reach, 90.0 + sin(t * 1.3) * 120.0)
	if fmod(_time, 2.5) < delta and _hanging.get_point_count() > 0:
		_hanging.add_point_velocity(_hanging.segment_count, Vector2(700, -200))
	_tour_timer -= delta
	if _tour_timer <= 0.0:
		_tour_timer = 2.5
		# Tour: render modes, algorithm, segments, gravity, debug; then back to the defaults.
		var tour := [[0, 1], [0, 2], [0, 3], [0, 0], [1, 1], [3, 2], [3, 0], [6, 3], [6, 0],
				[8, 1], [12, 2], [12, 0], [1, 0], [8, 0]]
		var step: Array = tour[_tour_step % tour.size()]
		_tour_step += 1
		_set_choice(step[0], step[1])


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		if event is InputEventMouseButton or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_idle_time = 0.0
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_R:
		get_tree().reload_current_scene()
		return
	for i in _settings.size():
		if event.keycode == _settings[i]["key"]:
			_idle_time = 0.0
			_step(i, -1 if event.shift_pressed else 1)
			return


func _step(index: int, direction: int) -> void:
	var count: int = _settings[index]["values"].size()
	_set_choice(index, posmod(_choice[index] + direction, count))


func _set_choice(index: int, choice: int) -> void:
	_choice[index] = choice
	_value_labels[index].text = _settings[index]["labels"][choice]
	_flash_row = index
	_flash_time = 0.6
	_apply_all()


func _value(name: String) -> Variant:
	for i in _settings.size():
		if _settings[i]["name"] == name:
			return _settings[i]["values"][_choice[i]]
	return null


## Writes every setting to every rope. All of these can change while the rope runs.
func _apply_all() -> void:
	var mode: int = _value("Render mode")
	for rope in _ropes:
		match mode:
			0:
				rope.render_mode = PixelRope.RenderMode.PIXEL
			1:
				rope.render_mode = PixelRope.RenderMode.LINE
				rope.rope_texture = null
			2:
				rope.render_mode = PixelRope.RenderMode.LINE
				rope.rope_texture = TWISTED_ROPE
			3:
				rope.render_mode = PixelRope.RenderMode.SEGMENT_SPRITES
				rope.rope_texture = CHAIN_LINK
		rope.line_width = 6.0 if mode >= 2 else 3.0
		rope.line_algorithm = _value("Line algorithm")
		rope.pixel_size = _value("Pixel size")
		# Keep the rope's total length when the segment count changes.
		var length := rope.rope_length
		rope.segment_count = _value("Segments")
		rope.rope_length = length
		rope.physics_substeps = _value("Substeps")
		rope.iterations = _value("Iterations")
		rope.gravity = _value("Gravity")
		rope.damping = _value("Damping")
		rope.long_range_tethers = _value("Long-range tethers")
		rope.sleep_velocity = _value("Sleeping")
		rope.max_stretch_factor = _value("Break at stretch")
		rope.enable_collisions = _value("Collisions")
		rope.show_collision_debug = _value("Debug view") == 2
		rope.wake_up()


func _build_stage() -> void:
	_add_static_rect(Rect2(0, FLOOR_Y, STAGE_WIDTH, 40))
	_add_static_rect(Rect2(0, 70, STAGE_WIDTH, 14))
	for peg in [Vector2(170, 470), Vector2(250, 520), Vector2(560, 560), Vector2(660, 600)]:
		_add_peg(peg, 16.0)
	_add_static_rect(Rect2(380, 600, 90, 80))

	_hanging = _make_rope(Vector2(120, 84), Vector2(120, 84 + ROPE_LENGTH), Color(0.8, 0.6, 0.2))
	_hanging.dynamic_end_anchor = true
	_pinned = _make_rope(PINNED_START, PINNED_END, Color(0.45, 0.72, 0.4))
	_pinned.dynamic_end_anchor = false
	_pinned.end_anchor_draggable = true
	var drape := _make_rope(Vector2(200, 360), Vector2(200 + ROPE_LENGTH * 1.4, 360), Color(0.4, 0.6, 0.85))
	drape.dynamic_end_anchor = true
	drape.rope_length = ROPE_LENGTH * 1.4


func _make_rope(from: Vector2, to: Vector2, color: Color) -> PixelRope:
	var rope := PixelRope.new()
	rope.segment_count = 30
	rope.segment_length = ROPE_LENGTH / 30.0
	rope.start_position = from
	rope.end_position = to
	rope.rope_color = color
	rope.show_anchor_debug = false
	add_child(rope)
	_ropes.append(rope)
	return rope


func _add_peg(pos: Vector2, radius: float) -> void:
	var body := StaticBody2D.new()
	body.position = pos
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	body.add_child(shape)
	var visual := Polygon2D.new()
	var points := PackedVector2Array()
	for i in 16:
		points.append(Vector2(radius, 0).rotated(TAU * float(i) / 16.0))
	visual.polygon = points
	visual.color = Color(0.369, 0.634, 0.678)
	body.add_child(visual)
	add_child(body)


func _add_static_rect(rect: Rect2) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	body.add_child(shape)
	var visual := ColorRect.new()
	visual.color = Color(0.25, 0.27, 0.3) if rect.position.y < 200.0 else Color(0.369, 0.634, 0.678)
	visual.position = -rect.size * 0.5
	visual.size = rect.size
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(visual)
	add_child(body)


## Debug view: every simulated point (green awake, blue asleep, red broken), every tenth
## index, and the rope's stretch next to its last point.
func _draw_overlay() -> void:
	var mode: int = _value("Debug view")
	if mode == 0:
		return
	var font := ThemeDB.fallback_font
	for rope in _ropes:
		var n := rope.get_point_count()
		if n == 0:
			continue
		var broken := rope.get_state() == PixelRope.RopeState.BROKEN
		var color := Color(0.4, 0.6, 1.0) if rope.is_sleeping() else Color(0.4, 1.0, 0.5)
		if broken:
			color = Color(1.0, 0.35, 0.3)
		for i in n:
			var p := rope.get_point(i)
			_overlay.draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), Color(color, 0.8))
			if i % 10 == 0:
				_overlay.draw_string(font, p + Vector2(5, -4), str(i), HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
						Color(0.85, 0.87, 0.8, 0.8))
		var last := rope.get_point(n - 1)
		var text := "x%.2f%s" % [rope.get_stretch_ratio(), " zzz" if rope.is_sleeping() else ""]
		_overlay.draw_string(font, last + Vector2(8, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)


func _build_panel() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var label := Label.new()
	label.text = "Technical playground: every setting applies live.  Keys or arrows in the panel (Shift = back), drag ropes, R reset.  Idle = autopilot"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	layer.add_child(label)
	_status = Label.new()
	_status.position = Vector2(16, 32)
	_status.add_theme_color_override("font_color", Color(0.6, 0.62, 0.58))
	layer.add_child(_status)

	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.13, 0.10, 0.95)
	style.border_color = Color(0.8, 0.6, 0.2, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = Vector2(STAGE_WIDTH + 14, 70)
	panel.size = Vector2(1280 - STAGE_WIDTH - 28, 0)
	layer.add_child(panel)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	panel.add_child(list)
	var title := Label.new()
	title.text = "PixelRope settings"
	title.add_theme_color_override("font_color", Color(0.8, 0.6, 0.2))
	list.add_child(title)
	for i in _settings.size():
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = "%s  [%s]" % [_settings[i]["name"], OS.get_keycode_string(_settings[i]["key"])]
		name_label.custom_minimum_size = Vector2(178, 0)
		name_label.add_theme_font_size_override("font_size", 13)
		name_label.add_theme_color_override("font_color", Color(0.7, 0.72, 0.66))
		row.add_child(name_label)
		row.add_child(_arrow_button("<", i, -1))
		var value := Label.new()
		value.text = _settings[i]["labels"][0]
		value.custom_minimum_size = Vector2(122, 0)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 13)
		value.add_theme_color_override("font_color", Color(0.95, 0.92, 0.8))
		row.add_child(value)
		row.add_child(_arrow_button(">", i, 1))
		list.add_child(row)
		_value_labels.append(value)
		_rows.append(row)


func _arrow_button(text: String, index: int, direction: int) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(24, 22)
	# Keep keyboard focus off the buttons, so Space/arrows don't press them.
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void:
		_idle_time = 0.0
		_step(index, direction))
	return button
