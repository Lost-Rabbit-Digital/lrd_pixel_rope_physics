extends Node2D
## The basics of PixelRope in one scene: ropes pinned at both ends (taut and slack), a rope with a
## free end, a rope carrying a weight (two-way coupling with a RigidBody2D), a rope draped over a
## box (collisions), a chunky rope with a large [member PixelRope.pixel_size], and a smooth
## [constant PixelRope.RenderMode.LINE] rope for comparison. Every rope is a plain PixelRope built in
## code; each caption names the settings that make it different.
## [br]Controls: drag any rope with the mouse (on a pinned rope, drag its ringed end to move the
## pin), R resets. With no input for a few seconds an autopilot plucks the ropes and moves a pin.

const IDLE_BEFORE_AUTOPILOT := 3.0
const PLUCK_INTERVAL := 0.8

const BEAM_COLOR := Color(0.25, 0.27, 0.3)
const PIN_COLOR := Color(0.55, 0.58, 0.62)
const HANDLE_COLOR := Color(0.95, 0.8, 0.35)
const FLOOR_COLOR := Color(0.369, 0.634, 0.678)
const CAPTION_COLOR := Color(0.6, 0.63, 0.58)
const CRATE_COLOR := Color(0.72, 0.47, 0.25)
const CRATE_EDGE := Color(0.42, 0.25, 0.12)

const TAUT_START := Vector2(80, 150)
const TAUT_END := Vector2(350, 236)

var _ropes: Array[PixelRope] = []
var _taut: PixelRope
var _weight: RigidBody2D
var _idle_time := 0.0
var _pluck_timer := 0.4
var _pluck_index := 0
var _autopilot_time := 0.0


func _ready() -> void:
	_add_scenery()

	# 1. Pinned at both ends and pulled almost straight: Bresenham steps show on the diagonal.
	_taut = _add_rope(TAUT_START, TAUT_END, 29, 10.0, Color(0.85, 0.65, 0.25))
	_caption(Vector2(80, 270), "pinned both ends, taut\n(drag the ringed end)")

	# 2. Pinned at both ends with rope to spare: it sags.
	var slack := _add_rope(Vector2(430, 150), Vector2(710, 150), 42, 10.0, Color(0.85, 0.42, 0.3))
	slack.line_algorithm = LineAlgorithms.LineAlgorithmType.DDA
	_caption(Vector2(470, 330), "pinned both ends, slack\nline_algorithm DDA")

	# 3. One end pinned, the other free: it starts out sideways and swings down.
	var free := _add_rope(Vector2(820, 80), Vector2(1030, 150), 23, 10.0, Color(0.45, 0.72, 0.4))
	free.dynamic_end_anchor = true
	_caption(Vector2(790, 330), "one end free\ndynamic_end_anchor")

	# 4. A crate on the end of a rope: the rope pulls the body and the body pulls the rope.
	_weight = _add_crate(Vector2(1215, 230), Vector2(44, 44), 3.0)
	var hung := _add_rope(Vector2(1090, 80), Vector2(1215, 208), 18, 10.0, Color(0.4, 0.6, 0.85))
	hung.end_attachment = _weight
	hung.end_attachment_offset = Vector2(0, -22)
	_caption(Vector2(1060, 330), "with a weight\nend_attachment")

	# 5. A free rope falling over a box: collisions on.
	var drape := _add_rope(Vector2(80, 420), Vector2(380, 400), 40, 10.0, Color(0.8, 0.6, 0.2))
	drape.dynamic_end_anchor = true
	drape.collision_radius = 4.0
	_caption(Vector2(40, 690 - 24), "draped over a box")

	# 6. Big pixels: the rope is drawn as 8 px squares along a Bresenham line.
	var chunky := _add_rope(Vector2(460, 430), Vector2(800, 520), 38, 10.0, Color(0.95, 0.75, 0.35))
	chunky.pixel_size = 8
	_caption(Vector2(520, 690 - 24), "pixel_size 8")

	# 7. The same rope drawn as a smooth line instead of pixels.
	var smooth := _add_rope(Vector2(880, 430), Vector2(1200, 430), 44, 10.0, Color(0.75, 0.6, 0.85))
	smooth.render_mode = PixelRope.RenderMode.LINE
	smooth.line_width = 3.0
	_caption(Vector2(950, 690 - 24), "render_mode LINE")

	_add_label()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventKey:
		_idle_time = 0.0
		_autopilot_time = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


func _physics_process(delta: float) -> void:
	_idle_time += delta
	if _idle_time >= IDLE_BEFORE_AUTOPILOT:
		_autopilot(delta)
	queue_redraw()


## Plucks the ropes in turn, swings the taut rope's end pin up and down on an arc (keeping it
## taut) and pushes the crate along with its swing.
func _autopilot(delta: float) -> void:
	_autopilot_time += delta
	var arm := TAUT_END - TAUT_START
	_taut.end_position = TAUT_START + arm.rotated(0.22 * sin(_autopilot_time * 1.3))
	if absf(_weight.linear_velocity.x) > 5.0:
		_weight.apply_central_force(Vector2(signf(_weight.linear_velocity.x) * 45.0, 0.0))
	else:
		_weight.apply_central_impulse(Vector2(60.0, 0.0))
	_pluck_timer -= delta
	if _pluck_timer > 0.0:
		return
	_pluck_timer = PLUCK_INTERVAL
	var rope := _ropes[_pluck_index % _ropes.size()]
	_pluck_index += 1
	var count := rope.get_point_count()
	if count < 3:
		return
	# A sideways kick shaped like a half sine, strongest mid-rope.
	var kick := Vector2(randf_range(-1.0, 1.0), randf_range(-0.6, -0.2)).normalized() * 380.0
	for i in range(1, count - 1):
		rope.add_point_velocity(i, kick * sin(PI * float(i) / float(count - 1)))
	if rope.end_attachment == _weight:
		_weight.apply_central_impulse(Vector2(kick.x, 0) * 1.2)


func _draw() -> void:
	for rope in _ropes:
		if rope.get_point_count() == 0:
			continue
		_draw_pin(rope.start_position, false)
		if not rope.dynamic_end_anchor and not is_instance_valid(rope.end_attachment):
			_draw_pin(rope.end_position, rope.end_anchor_draggable)


func _draw_pin(pos: Vector2, draggable: bool) -> void:
	if draggable:
		draw_arc(pos, 9.0, 0.0, TAU, 20, HANDLE_COLOR, 2.0)
	draw_rect(Rect2(pos - Vector2(4, 4), Vector2(8, 8)), PIN_COLOR)


func _add_rope(start: Vector2, end: Vector2, segments: int, seg_len: float, color: Color) -> PixelRope:
	var rope := PixelRope.new()
	rope.segment_count = segments
	rope.segment_length = seg_len
	rope.start_position = start
	rope.end_position = end
	rope.dynamic_end_anchor = false
	rope.rope_color = color
	rope.pixel_size = 4
	rope.show_anchor_debug = false
	rope.long_range_tethers = true
	add_child(rope)
	_ropes.append(rope)
	return rope


func _add_crate(pos: Vector2, size: Vector2, mass: float) -> RigidBody2D:
	var body := RigidBody2D.new()
	body.mass = mass
	body.position = pos
	body.can_sleep = false  # the autopilot pushes it
	body.angular_damp = 1.0
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	shape.shape = rect
	body.add_child(shape)
	var edge := ColorRect.new()
	edge.color = CRATE_EDGE
	edge.position = -size * 0.5
	edge.size = size
	body.add_child(edge)
	var fill := ColorRect.new()
	fill.color = CRATE_COLOR
	fill.position = -size * 0.5 + Vector2(4, 4)
	fill.size = size - Vector2(8, 8)
	body.add_child(fill)
	add_child(body)
	return body


func _add_scenery() -> void:
	var beam := ColorRect.new()
	beam.color = BEAM_COLOR
	beam.position = Vector2(760, 64)
	beam.size = Vector2(520, 16)
	add_child(beam)
	_add_static_rect(Rect2(0, 690, 1280, 30), FLOOR_COLOR)
	_add_static_rect(Rect2(250, 560, 110, 130), FLOOR_COLOR.darkened(0.35))


func _add_static_rect(rect: Rect2, color: Color) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	body.add_child(shape)
	var visual := ColorRect.new()
	visual.color = color
	visual.position = -rect.size * 0.5
	visual.size = rect.size
	body.add_child(visual)
	add_child(body)


func _caption(pos: Vector2, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", CAPTION_COLOR)
	add_child(label)


func _add_label() -> void:
	var label := Label.new()
	label.text = "Basic ropes: drag any rope with the mouse (ringed ends move the pin).  R: reset.  Idle = autopilot"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(label)
