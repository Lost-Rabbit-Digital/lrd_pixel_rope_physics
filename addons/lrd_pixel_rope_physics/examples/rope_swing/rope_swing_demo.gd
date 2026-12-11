extends Node2D
## A CharacterBody2D swinging from rope to rope. Each hook has a PixelRope hanging from it; the
## player grabs one by setting it as the rope's [member PixelRope.end_attachment], and the rope
## keeps the player within its length so they swing like a pendulum.
## [br]Controls: A/D (or arrows) pump the swing or walk, W/S climb up/down (changes
## [member PixelRope.rope_length] at runtime), Space lets go or grabs the nearest rope,
## R resets. With no input for a few seconds an autopilot swings along the ropes.

const HOOKS: Array[Vector2] = [Vector2(170, 90), Vector2(450, 90), Vector2(730, 90), Vector2(1010, 90)]
const ROPE_LENGTH := 300.0
const ROPE_COLORS: Array[Color] = [
	Color(0.8, 0.6, 0.2), Color(0.85, 0.42, 0.3), Color(0.45, 0.72, 0.4), Color(0.4, 0.6, 0.85),
]
const GRAVITY := 980.0
const PUMP_ACCEL := 520.0
const WALK_SPEED := 220.0
const JUMP_SPEED := 820.0
const CLIMB_SPEED := 120.0
const GRAB_REACH := 1.08
const IDLE_BEFORE_AUTOPILOT := 3.0

var _player: CharacterBody2D
var _ropes: Array[PixelRope] = []
var _held: PixelRope
var _last_released: PixelRope
var _idle_time := IDLE_BEFORE_AUTOPILOT
var _regrab_cooldown := 0.0


func _ready() -> void:
	_add_floor()
	_add_label()
	_player = _make_player(HOOKS[0] + Vector2(-200, 224))
	add_child(_player)
	for i in HOOKS.size():
		_ropes.append(_add_hook_rope(HOOKS[i], ROPE_COLORS[i]))
	# Start on the first rope, pulled back so the swing is already going.
	_grab(_ropes[0])


func _physics_process(delta: float) -> void:
	_regrab_cooldown = maxf(_regrab_cooldown - delta, 0.0)
	var input := Input.get_axis("ui_left", "ui_right")
	if Input.is_key_pressed(KEY_A):
		input -= 1.0
	if Input.is_key_pressed(KEY_D):
		input += 1.0
	var climb := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		climb -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		climb += 1.0

	if input != 0.0 or climb != 0.0:
		_idle_time = 0.0
	else:
		_idle_time += delta
	var autopilot := _idle_time >= IDLE_BEFORE_AUTOPILOT
	if autopilot:
		input = _autopilot_input()

	_player.velocity.y += GRAVITY * delta
	if _held:
		_pump(input, delta)
		if climb != 0.0:
			_held.rope_length = clampf(_held.rope_length + climb * CLIMB_SPEED * delta, 60.0, 380.0)
	elif _player.is_on_floor():
		_player.velocity.x = input * WALK_SPEED
		if autopilot:
			_player.velocity = Vector2(160.0, -JUMP_SPEED)
	else:
		_player.velocity.x += input * 200.0 * delta
		_try_auto_grab(autopilot)

	_player.move_and_slide()

	# Wrap around the screen edges so the autopilot can keep going.
	if _player.global_position.x > 1310.0:
		_release()
		_player.global_position.x = -30.0
	elif _player.global_position.x < -40.0:
		_release()
		_player.global_position.x = 1300.0


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_SPACE:
		_idle_time = 0.0
		if _held:
			_release()
		else:
			var rope := _nearest_reachable_rope()
			if rope:
				_grab(rope)
			elif _player.is_on_floor():
				_player.velocity.y = -JUMP_SPEED
	elif event.keycode == KEY_R:
		get_tree().reload_current_scene()


## Pumping pushes along the swing's tangent in the direction of travel, like leaning on a swing.
func _pump(input: float, _delta: float) -> void:
	var hook := _hook_of(_held)
	var radial := (_player.global_position - hook).normalized()
	var tangent := Vector2(-radial.y, radial.x)
	if input != 0.0 and radial.y > 0.0:
		var push := tangent * signf(tangent.x) * input
		_player.velocity += push * PUMP_ACCEL * get_physics_process_delta_time()


## The rope's pinned start, in global coordinates (valid before the rope's first physics frame).
func _hook_of(rope: PixelRope) -> Vector2:
	return rope.to_global(rope.start_position)


func _grab(rope: PixelRope) -> void:
	_held = rope
	# Hold the rope at the player's hands (top of the body), not the centre.
	rope.end_attachment_offset = Vector2(0, -12)
	rope.end_attachment = _player
	rope.wake_up()


func _release() -> void:
	if not _held:
		return
	_held.end_attachment = null
	# The free end carries on with some of the player's velocity instead of stopping dead.
	_held.add_point_velocity(_held.segment_count, _player.velocity * 0.4)
	_last_released = _held
	_held = null
	_regrab_cooldown = 0.25


func _nearest_reachable_rope() -> PixelRope:
	var best: PixelRope = null
	var best_d := INF
	for rope in _ropes:
		var d := _player.global_position.distance_to(_hook_of(rope))
		if d <= rope.rope_length * GRAB_REACH and d < best_d:
			best = rope
			best_d = d
	return best


## Autopilot: pump with the swing; let go when swinging forward and up past the hook; grab the
## next rope to the right when it's in reach.
func _autopilot_input() -> float:
	if not _held:
		return 0.6
	var hook := _hook_of(_held)
	var offset := _player.global_position - hook
	var moving_right := _player.velocity.x > 0.0
	if moving_right and offset.x > _held.rope_length * 0.55 and _player.velocity.y < 0.0:
		_release()
		return 0.0
	return 1.0 if moving_right else -1.0


func _try_auto_grab(autopilot: bool) -> void:
	if not autopilot or _regrab_cooldown > 0.0:
		return
	for rope in _ropes:
		if rope == _last_released:
			continue
		var hook := _hook_of(rope)
		if hook.x < _player.global_position.x - 40.0:
			continue
		if _player.global_position.distance_to(hook) <= rope.rope_length:
			_grab(rope)
			return


func _make_player(pos: Vector2) -> CharacterBody2D:
	var body := CharacterBody2D.new()
	body.position = pos
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(18, 26)
	shape.shape = rect
	body.add_child(shape)
	var outline := ColorRect.new()
	outline.color = Color(0.1, 0.1, 0.12)
	outline.position = Vector2(-11, -15)
	outline.size = Vector2(22, 30)
	body.add_child(outline)
	var fill := ColorRect.new()
	fill.color = Color(0.95, 0.85, 0.35)
	fill.position = Vector2(-9, -13)
	fill.size = Vector2(18, 26)
	body.add_child(fill)
	var eye := ColorRect.new()
	eye.color = Color(0.1, 0.1, 0.12)
	eye.position = Vector2(2, -8)
	eye.size = Vector2(4, 4)
	body.add_child(eye)
	return body


func _add_hook_rope(hook: Vector2, color: Color) -> PixelRope:
	var plate := ColorRect.new()
	plate.color = Color(0.3, 0.32, 0.36)
	plate.position = hook - Vector2(10, 10)
	plate.size = Vector2(20, 12)
	add_child(plate)

	var rope := PixelRope.new()
	rope.segment_count = 36
	rope.segment_length = ROPE_LENGTH / 36.0
	rope.start_position = hook
	rope.end_position = hook + Vector2(0, ROPE_LENGTH)
	rope.rope_color = color
	rope.pixel_size = 3
	rope.long_range_tethers = true
	rope.sleep_velocity = 5.0
	rope.show_anchor_debug = false
	rope.end_anchor_draggable = false
	# Gameplay ropes: never snap, and only the floor to collide with.
	rope.max_stretch_factor = 10.0
	add_child(rope)
	return rope


func _add_floor() -> void:
	var body := StaticBody2D.new()
	body.position = Vector2(640, 700)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(1400, 40)
	shape.shape = rect
	body.add_child(shape)
	var visual := ColorRect.new()
	visual.color = Color(0.369, 0.634, 0.678)
	visual.position = Vector2(-700, -20)
	visual.size = Vector2(1400, 40)
	body.add_child(visual)
	add_child(body)
	var ceiling := ColorRect.new()
	ceiling.color = Color(0.25, 0.27, 0.3)
	ceiling.position = Vector2(0, 64)
	ceiling.size = Vector2(1280, 16)
	add_child(ceiling)


func _add_label() -> void:
	var label := Label.new()
	label.text = "Rope swing: A/D pump, W/S climb, Space let go / grab, R reset.  Idle = autopilot"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(label)
