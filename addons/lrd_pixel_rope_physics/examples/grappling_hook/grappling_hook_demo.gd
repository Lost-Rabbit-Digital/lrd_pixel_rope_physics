extends Node2D
## A grappling hook for a CharacterBody2D. Clicking fires a hook toward the mouse; it flies out
## (a ray cast each physics frame) trailing a PixelRope, and where it hits the ceiling the rope's
## start is pinned there and its end is tied to the player ([member PixelRope.end_attachment]),
## so the rope holds the player within [member PixelRope.rope_length] and they swing.
## Letting go reels the hook back in.
## [br]Controls: left click fire, right click or Space let go, A/D pump the swing (walk on the
## floor), W/S or the mouse wheel reel in/out ([member PixelRope.rope_length]), R resets.
## With no input for a few seconds an autopilot swings from hook to hook.

enum Hook { IDLE, FLYING, ATTACHED }

const GRAVITY := 980.0
const HOOK_SPEED := 1900.0
const HOOK_RANGE := 560.0
const REEL_SPEED := 260.0
const MIN_LENGTH := 50.0
const MAX_LENGTH := 560.0
const PUMP_ACCEL := 560.0
const WALK_SPEED := 220.0
const JUMP_SPEED := 560.0
const IDLE_BEFORE_AUTOPILOT := 3.0
const HAND := Vector2(0, -12)

const LEVEL_COLOR := Color(0.25, 0.27, 0.3)
const LEVEL_EDGE := Color(0.369, 0.634, 0.678)
const ROPE_COLOR := Color(0.85, 0.85, 0.8)

var _player: CharacterBody2D
var _rope: PixelRope
var _hook_sprite: Polygon2D
var _state := Hook.IDLE
var _tip := Vector2.ZERO
var _tip_dir := Vector2.ZERO
var _idle_time := IDLE_BEFORE_AUTOPILOT
var _autopilot := true
var _auto_target := Vector2.ZERO
var _auto_cooldown := 0.0
var _rays: PhysicsRayQueryParameters2D
var _stuck_time := 0.0
var _retracting := false


func _ready() -> void:
	_add_backdrop()
	_build_level()
	_player = _make_player(Vector2(150, 420))
	add_child(_player)
	_rope = _make_rope()
	_hook_sprite = _make_hook_sprite()
	_add_label()
	_rays = PhysicsRayQueryParameters2D.new()
	_rays.exclude = [_player.get_rid()]
	# Start already swinging from the first ceiling block.
	_attach(Vector2(330, 196))
	_player.velocity = Vector2(-120, 260)


func _physics_process(delta: float) -> void:
	var input := Input.get_axis("ui_left", "ui_right")
	if Input.is_key_pressed(KEY_A):
		input -= 1.0
	if Input.is_key_pressed(KEY_D):
		input += 1.0
	var reel := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		reel -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		reel += 1.0
	if input != 0.0 or reel != 0.0:
		_idle_time = 0.0
	_idle_time += delta
	_autopilot = _idle_time >= IDLE_BEFORE_AUTOPILOT
	_auto_cooldown = maxf(_auto_cooldown - delta, 0.0)
	if _autopilot:
		var auto := _autopilot_step()
		input = auto.x
		reel = auto.y

	_player.velocity.y += GRAVITY * delta
	match _state:
		Hook.ATTACHED:
			_pump(input, delta)
			if reel != 0.0:
				_rope.rope_length = clampf(_rope.rope_length + reel * REEL_SPEED * delta, MIN_LENGTH, MAX_LENGTH)
		_:
			if _player.is_on_floor():
				_player.velocity.x = move_toward(_player.velocity.x, input * WALK_SPEED, 1600.0 * delta)
			else:
				_player.velocity.x += input * 260.0 * delta
	_player.move_and_slide()
	if _state == Hook.FLYING:
		_fly(delta)
	elif _retracting:
		_retract(delta)
	_wrap_player()
	_update_hook_sprite()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_idle_time = 0.0
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_fire(get_global_mouse_position())
			MOUSE_BUTTON_RIGHT:
				_release()
			MOUSE_BUTTON_WHEEL_UP:
				if _state == Hook.ATTACHED:
					_rope.rope_length = maxf(_rope.rope_length - 20.0, MIN_LENGTH)
			MOUSE_BUTTON_WHEEL_DOWN:
				if _state == Hook.ATTACHED:
					_rope.rope_length = minf(_rope.rope_length + 20.0, MAX_LENGTH)
	elif event is InputEventMouseMotion:
		_idle_time = 0.0
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			_idle_time = 0.0
			if _state == Hook.ATTACHED:
				_release()
			elif _player.is_on_floor():
				_player.velocity.y = -JUMP_SPEED
		elif event.keycode == KEY_R:
			get_tree().reload_current_scene()


func _hand() -> Vector2:
	return _player.global_position + HAND


## Fires the hook toward [param target]: the rope is rebuilt at the player's hand and its pinned
## start then flies out with the hook tip.
func _fire(target: Vector2) -> void:
	_release()
	_tip = _hand()
	_tip_dir = (target - _tip).normalized()
	if _tip_dir == Vector2.ZERO:
		return
	_state = Hook.FLYING
	_retracting = false
	_rope.visible = true
	# The rope node sits at the origin, so its local anchor positions are global ones. Both ends
	# start at the hand, so the rebuilt rope isn't stretched across the screen.
	_rope.start_position = _tip
	_rope.end_position = _tip
	_rope.end_attachment = _player
	_rope.rope_length = 8.0
	_rope.reset_rope()


## Moves the tip and ray casts the step it covered; on a hit the hook sticks, past its range
## it falls back.
func _fly(delta: float) -> void:
	var next := _tip + _tip_dir * HOOK_SPEED * delta
	_rays.from = _tip
	_rays.to = next
	var hit := get_world_2d().direct_space_state.intersect_ray(_rays)
	if not hit.is_empty():
		_attach(hit["position"])
		return
	_tip = next
	_rope.start_position = _tip
	# Keep the flying rope a little slack behind the hook.
	_rope.rope_length = _tip.distance_to(_hand()) * 1.04
	if _tip.distance_to(_hand()) > HOOK_RANGE:
		_release()


func _attach(point: Vector2) -> void:
	_state = Hook.ATTACHED
	_tip = point
	_rope.visible = true
	_rope.start_position = point
	_rope.end_attachment = _player
	_rope.rope_length = clampf(point.distance_to(_hand()), MIN_LENGTH, MAX_LENGTH)
	if _rope.get_point_count() == 0:
		return
	_rope.wake_up()


## Lets go: the rope stays hooked in the ceiling and its free end falls away with some of the
## player's velocity.
func _release() -> void:
	if _state == Hook.IDLE:
		return
	_state = Hook.IDLE
	_retracting = true


## After letting go the hook comes loose and is reeled back to the hand; the rope stays slack
## (its length kept above the distance) so it no longer holds the player.
func _retract(delta: float) -> void:
	var hand := _hand()
	_tip = _tip.move_toward(hand, HOOK_SPEED * 0.6 * delta)
	_rope.start_position = _tip
	_rope.rope_length = maxf(_tip.distance_to(hand) * 1.1, 8.0)
	if _tip.distance_to(hand) < 12.0:
		_stow_rope()


## Unties the rope from the player (a tied rope with a pinned start would hold them) and hides it.
func _stow_rope() -> void:
	_retracting = false
	_rope.end_attachment = null
	_rope.visible = false


## Pumping pushes along the swing's tangent in the direction of travel.
func _pump(input: float, delta: float) -> void:
	var radial := (_player.global_position - _tip).normalized()
	var tangent := Vector2(-radial.y, radial.x)
	if input != 0.0 and radial.y > 0.0:
		_player.velocity += tangent * signf(tangent.x) * input * PUMP_ACCEL * delta


## Autopilot: aim up and ahead for a ceiling within reach and fire; swing with the motion; reel
## in a little on the downswing; let go moving right and up past the hook. Returns (pump, reel).
func _autopilot_step() -> Vector2:
	match _state:
		Hook.ATTACHED:
			var offset := _player.global_position - _tip
			var right := _player.velocity.x > 0.0
			# Wedged against a wall or barely moving: let go and try again.
			_stuck_time = _stuck_time + get_physics_process_delta_time() if _player.velocity.length() < 60.0 else 0.0
			if _stuck_time > 1.5:
				_stuck_time = 0.0
				_release()
				return Vector2.ZERO
			if right and offset.x > _rope.rope_length * 0.45 and _player.velocity.y < -60.0 \
					and _auto_cooldown <= 0.0:
				_release()
				_auto_cooldown = 0.35
				return Vector2.ZERO
			var reel := -0.4 if offset.y > _rope.rope_length * 0.8 and _rope.rope_length > 200.0 else 0.0
			return Vector2(1.0 if right else -1.0, reel)
		Hook.IDLE:
			if _auto_cooldown > 0.0:
				return Vector2(0.5, 0.0)
			if _player.is_on_floor() or _player.velocity.y > -80.0:
				var target := _find_auto_target()
				if target != Vector2.INF:
					_auto_target = target
					_fire(target)
					_auto_cooldown = 0.2
			return Vector2(0.6 if _player.is_on_floor() else 0.3, 0.0)
	return Vector2.ZERO


## The first ceiling hit along rays fanned up and to the right of the player.
func _find_auto_target() -> Vector2:
	var space := get_world_2d().direct_space_state
	for deg in [-55.0, -65.0, -45.0, -75.0, -35.0, -85.0]:
		_rays.from = _hand()
		_rays.to = _hand() + Vector2.from_angle(deg_to_rad(deg)) * (HOOK_RANGE - 20.0)
		var hit := space.intersect_ray(_rays)
		# Only the undersides of the ceiling, and not so close that the swing is tiny.
		if not hit.is_empty() and hit["normal"].y > 0.7 and hit["position"].distance_to(_hand()) > 200.0:
			return hit["position"]
	return Vector2.INF


func _wrap_player() -> void:
	var p := _player.global_position
	if p.x > 1300.0 or p.x < -20.0 or p.y > 760.0:
		_release()
		_stow_rope()
		_player.global_position = Vector2(-10.0 if p.x > 1300.0 else 60.0, clampf(p.y, 320.0, 600.0))
		if p.y > 760.0:
			_player.global_position = Vector2(60, 600)
			_player.velocity = Vector2.ZERO


func _update_hook_sprite() -> void:
	_hook_sprite.visible = _rope.visible
	_hook_sprite.position = _tip
	if _state == Hook.FLYING:
		_hook_sprite.rotation = _tip_dir.angle()
	else:
		_hook_sprite.rotation = (_tip - _hand()).angle()


## Aim line and crosshair (the autopilot's target while it plays).
func _draw() -> void:
	if _state != Hook.IDLE and not _autopilot:
		return
	var target := _auto_target if _autopilot else get_global_mouse_position()
	if _autopilot and _state == Hook.IDLE:
		return
	var from := _hand()
	var dir := (target - from).normalized()
	var length := minf(from.distance_to(target), HOOK_RANGE)
	var t := 12.0
	while t < length:
		draw_rect(Rect2(from + dir * t - Vector2(1.5, 1.5), Vector2(3, 3)), Color(0.85, 0.87, 0.8, 0.35))
		t += 14.0
	var c := Color(0.95, 0.8, 0.35, 0.9)
	draw_rect(Rect2(target + Vector2(-9, -1.5), Vector2(6, 3)), c)
	draw_rect(Rect2(target + Vector2(3, -1.5), Vector2(6, 3)), c)
	draw_rect(Rect2(target + Vector2(-1.5, -9), Vector2(3, 6)), c)
	draw_rect(Rect2(target + Vector2(-1.5, 3), Vector2(3, 6)), c)


func _make_rope() -> PixelRope:
	var rope := PixelRope.new()
	rope.segment_count = 40
	rope.segment_length = 2.0
	rope.start_position = Vector2(0, -100)
	rope.end_position = Vector2(0, 0)
	rope.rope_color = ROPE_COLOR
	rope.pixel_size = 3
	rope.long_range_tethers = true
	# No collisions: the first points sit right on the surface the hook bit into, and pushing
	# them out of the thick ceiling could pop them through to its far side.
	rope.enable_collisions = false
	rope.interaction_mode = PixelRope.GrabMode.NONE
	rope.end_anchor_draggable = false
	rope.show_anchor_debug = false
	rope.max_stretch_factor = 10.0
	rope.visible = false
	add_child(rope)
	return rope


func _make_hook_sprite() -> Polygon2D:
	var hook := Polygon2D.new()
	hook.polygon = PackedVector2Array([Vector2(6, 0), Vector2(-4, -6), Vector2(-1, 0), Vector2(-4, 6)])
	hook.color = Color(0.95, 0.8, 0.35)
	add_child(hook)
	return hook


func _make_player(pos: Vector2) -> CharacterBody2D:
	var body := CharacterBody2D.new()
	body.position = pos
	body.platform_on_leave = CharacterBody2D.PLATFORM_ON_LEAVE_DO_NOTHING
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(18, 26)
	shape.shape = rect
	body.add_child(shape)
	for part in [[Vector2(-11, -15), Vector2(22, 30), Color(0.1, 0.1, 0.12)],
			[Vector2(-9, -13), Vector2(18, 26), Color(0.95, 0.55, 0.35)],
			[Vector2(2, -8), Vector2(4, 4), Color(0.1, 0.1, 0.12)],
			[Vector2(-9, 2), Vector2(18, 4), Color(0.45, 0.3, 0.2)]]:
		var r := ColorRect.new()
		r.position = part[0]
		r.size = part[1]
		r.color = part[2]
		body.add_child(r)
	return body


## A cave: a ceiling with blocks hanging to different depths, a floor and a few ledges.
func _build_level() -> void:
	_add_block(Rect2(0, 0, 1280, 56))
	for b in [Rect2(260, 56, 140, 140), Rect2(560, 56, 110, 90), Rect2(780, 56, 160, 170),
			Rect2(1060, 56, 120, 120), Rect2(0, 56, 110, 110), Rect2(450, 56, 50, 210)]:
		_add_block(b)
	_add_block(Rect2(0, 680, 1280, 40))
	_add_block(Rect2(600, 600, 120, 80))
	_add_block(Rect2(980, 560, 90, 120))


func _add_block(rect: Rect2) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	body.add_child(shape)
	var fill := ColorRect.new()
	fill.color = LEVEL_COLOR
	fill.position = -rect.size * 0.5
	fill.size = rect.size
	body.add_child(fill)
	add_child(body)
	# A light edge on the faces the hook bites into (bottoms) and the floors (tops).
	var edge := ColorRect.new()
	edge.color = LEVEL_EDGE
	edge.size = Vector2(rect.size.x, 4)
	edge.position = Vector2(rect.position.x, rect.end.y - 4 if rect.position.y < 300 else rect.position.y)
	add_child(edge)


func _add_backdrop() -> void:
	# Distant stalactites, in a darker tone than the level.
	var far := Polygon2D.new()
	var points := PackedVector2Array([Vector2(0, 0)])
	for i in 33:
		var x := float(i) * 40.0
		points.append(Vector2(x, 120.0 + 90.0 * absf(sin(float(i) * 1.3)) + 30.0 * cos(float(i) * 0.7)))
		points.append(Vector2(x + 20.0, 90.0))
	points.append(Vector2(1280, 0))
	far.polygon = points
	far.color = Color(0.13, 0.15, 0.16)
	add_child(far)


func _add_label() -> void:
	var label := Label.new()
	label.text = "Grappling hook: click to fire, right click/Space let go, A/D swing, W/S or wheel reel, R reset.  Idle = autopilot"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(label)
