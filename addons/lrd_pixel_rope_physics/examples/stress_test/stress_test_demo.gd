extends Node2D
## A curtain of 100 ropes x 50 segments. Move the mouse through it to stir the ropes (each
## touched point gets [method PixelRope.add_point_velocity]); ropes that have settled fall
## asleep ([member PixelRope.sleep_velocity]) and cost nothing until touched again.
## [br]Keys: 1/2/3 render mode (pixel / line / segment sprites), T toggles sleeping, R resets.
## With the mouse still for a few seconds, an automatic brush sweeps through the curtain.

const CHAIN_LINK := preload("res://addons/lrd_pixel_rope_physics/examples/rigid_bodies/chain_link.png")
const ROPE_COUNT := 100
const SEGMENTS := 50
const SEGMENT_LENGTH := 11.0
const TOP := 70.0
const BRUSH_RADIUS := 70.0
const IDLE_BEFORE_AUTO_BRUSH := 2.0

var _ropes: Array[PixelRope] = []
var _label: Label
var _brush := Vector2(-1000, -1000)
var _brush_velocity := Vector2.ZERO
var _mouse_idle := IDLE_BEFORE_AUTO_BRUSH
var _time := 0.0
var _sleep_enabled := true
var _render_mode := PixelRope.RenderMode.LINE


func _ready() -> void:
	var spacing := 1280.0 / float(ROPE_COUNT)
	for i in ROPE_COUNT:
		var rope := PixelRope.new()
		var x := spacing * (float(i) + 0.5)
		rope.segment_count = SEGMENTS
		rope.segment_length = SEGMENT_LENGTH
		rope.start_position = Vector2(x, TOP)
		rope.end_position = Vector2(x, TOP + SEGMENTS * SEGMENT_LENGTH)
		rope.rope_color = Color.from_hsv(fmod(0.08 + float(i) / float(ROPE_COUNT) * 0.75, 1.0), 0.55, 0.95)
		rope.line_width = 3.0
		rope.pixel_size = 2
		rope.render_mode = _render_mode
		# Cheaper settings for a crowd: fewer substeps, tethers keep the ropes from stretching.
		rope.physics_substeps = 8
		rope.long_range_tethers = true
		rope.sleep_velocity = 5.0
		rope.enable_collisions = false
		rope.interaction_mode = PixelRope.GrabMode.NONE
		rope.show_anchor_debug = false
		add_child(rope)
		_ropes.append(rope)

	var rail := ColorRect.new()
	rail.color = Color(0.25, 0.27, 0.3)
	rail.position = Vector2(0, TOP - 14)
	rail.size = Vector2(1280, 14)
	add_child(rail)

	_label = Label.new()
	_label.position = Vector2(16, 8)
	_label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(_label)


func _physics_process(delta: float) -> void:
	_time += delta
	_mouse_idle += delta
	var previous := _brush
	if _mouse_idle >= IDLE_BEFORE_AUTO_BRUSH:
		# Automatic brush: a slow figure-eight through the curtain.
		_brush = Vector2(640.0 + 560.0 * sin(_time * 0.7), 380.0 + 170.0 * sin(_time * 1.4))
	else:
		_brush = get_global_mouse_position()
	_brush_velocity = (_brush - previous) / delta if previous.x > -999.0 else Vector2.ZERO
	_stir()

	var awake := 0
	for rope in _ropes:
		if not rope.is_sleeping():
			awake += 1
	var stats := "%d ropes x %d segments   awake %d   mode %s   sleeping %s" % [
		ROPE_COUNT, SEGMENTS, awake, ["pixel", "line", "sprites"][_render_mode],
		"on" if _sleep_enabled else "off"]
	# Timings are meaningless while recording with --write-movie, so leave them out there.
	if not OS.has_feature("movie"):
		stats += "   FPS %d   physics %.1f ms" % [Engine.get_frames_per_second(),
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0]
	_label.text = stats + "   (1/2/3 mode, T sleep, R reset)"


## Pushes rope points near the brush along with it. Only ropes whose top is within reach are
## checked, and only the points close to the brush get velocity (which wakes the rope).
func _stir() -> void:
	if _brush_velocity.length_squared() < 100.0:
		return
	var push := _brush_velocity.limit_length(1500.0) * 0.35
	var radius_sq := BRUSH_RADIUS * BRUSH_RADIUS
	for rope in _ropes:
		if absf(rope.start_position.x - _brush.x) > BRUSH_RADIUS + 200.0 or rope.get_point_count() == 0:
			continue
		for i in range(1, rope.get_point_count()):
			var d_sq := rope.get_point(i).distance_squared_to(_brush)
			if d_sq < radius_sq:
				rope.add_point_velocity(i, push * (1.0 - d_sq / radius_sq) * 0.2)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_idle = 0.0
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_1:
			_set_render_mode(PixelRope.RenderMode.PIXEL)
		KEY_2:
			_set_render_mode(PixelRope.RenderMode.LINE)
		KEY_3:
			_set_render_mode(PixelRope.RenderMode.SEGMENT_SPRITES)
		KEY_T:
			_sleep_enabled = not _sleep_enabled
			for rope in _ropes:
				rope.sleep_velocity = 5.0 if _sleep_enabled else 0.0
		KEY_R:
			get_tree().reload_current_scene()


func _set_render_mode(mode: PixelRope.RenderMode) -> void:
	_render_mode = mode
	for rope in _ropes:
		rope.render_mode = mode
		rope.rope_texture = CHAIN_LINK if mode == PixelRope.RenderMode.SEGMENT_SPRITES else null
		rope.line_width = 5.0 if mode == PixelRope.RenderMode.SEGMENT_SPRITES else 3.0
