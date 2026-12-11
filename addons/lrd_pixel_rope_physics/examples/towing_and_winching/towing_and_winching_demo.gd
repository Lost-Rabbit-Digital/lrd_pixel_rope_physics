extends Node2D
## Towing and winching. A truck (CharacterBody2D) tows a car (a RigidBody2D chassis on two
## pinned wheels) over a hill on a rope tied to both ([member PixelRope.start_attachment],
## [member PixelRope.end_attachment]); the car end is coupled, so the rope pulls the car. Above,
## a crane trolley runs along a beam and its winch reels a crate up and down by changing
## [member PixelRope.rope_length]. Both ropes are tinted by tension: how far the rope's ends
## are pulled apart past its length (slack ropes keep their colour, taut ones turn red).
## [br]Controls: A/D drive the truck, Q/E pay out / take in the tow rope, W/S winch, left/right
## arrows move the trolley, drag either rope with the mouse, R resets. With no input for a few
## seconds an autopilot drives, tows and winches.

const GROUND_Y := 640.0
const TRUCK_SPEED := 150.0
const TOW_LENGTH := 150.0
const WINCH_SPEED := 80.0
const TROLLEY_SPEED := 70.0
const BEAM_Y := 120.0
const BEAM_X := Vector2(760, 1240)
const IDLE_BEFORE_AUTOPILOT := 3.0
const GRAVITY := 980.0

const ROPE_COLOR := Color(0.85, 0.7, 0.45)
const CABLE_COLOR := Color(0.75, 0.78, 0.82)
const TAUT_COLOR := Color(0.95, 0.3, 0.2)
const GROUND_COLOR := Color(0.369, 0.634, 0.678)
const DIRT_COLOR := Color(0.2, 0.21, 0.2)
const STEEL := Color(0.55, 0.58, 0.64)
const STEEL_DARK := Color(0.2, 0.21, 0.24)

var _truck: CharacterBody2D
var _truck_wheels: Array[Node2D] = []
var _car: RigidBody2D
var _car_wheels: Array[RigidBody2D] = []
var _tow: PixelRope
var _crane: PixelRope
var _crate: RigidBody2D
var _trolley_x := 1000.0
var _trolley_dir := 1.0
var _idle_time := IDLE_BEFORE_AUTOPILOT
var _time := 0.0
var _drive := 0.0
var _status: Label


func _ready() -> void:
	_build_ground()
	_truck = _make_truck(Vector2(420, GROUND_Y - 30))
	_car = _make_car(Vector2(420 - 70 - TOW_LENGTH * 0.9, GROUND_Y - 30))
	_tow = _make_rope(ROPE_COLOR, 3)
	_tow.segment_count = 30
	_tow.rope_length = TOW_LENGTH
	_tow.start_position = _truck.global_position + Vector2(-48, 6)
	_tow.end_position = _car.global_position + Vector2(44, 2)
	_tow.start_attachment = _truck
	_tow.start_attachment_offset = Vector2(-48, 6)
	_tow.end_attachment = _car
	_tow.end_attachment_offset = Vector2(44, 2)
	# The tow rope drags along the road when slack instead of sinking into it.
	_tow.enable_collisions = true
	_crate = _make_crate(Vector2(_trolley_x, 380))
	_crane = _make_rope(CABLE_COLOR, 2)
	_crane.segment_count = 40
	_crane.rope_length = 380.0 - 24.0 - BEAM_Y - 14.0
	_crane.start_position = Vector2(_trolley_x, BEAM_Y + 14)
	_crane.end_position = _crate.global_position + Vector2(0, -24)
	_crane.end_attachment = _crate
	_crane.end_attachment_offset = Vector2(0, -24)
	_add_label()


func _physics_process(delta: float) -> void:
	_time += delta
	_idle_time += delta
	var drive := 0.0
	if Input.is_key_pressed(KEY_A):
		drive -= 1.0
	if Input.is_key_pressed(KEY_D):
		drive += 1.0
	var reel := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		reel -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		reel += 1.0
	var tow_reel := 0.0
	if Input.is_key_pressed(KEY_Q):
		tow_reel += 1.0
	if Input.is_key_pressed(KEY_E):
		tow_reel -= 1.0
	var trolley := Input.get_axis("ui_left", "ui_right")
	if drive != 0.0 or reel != 0.0 or tow_reel != 0.0 or trolley != 0.0:
		_idle_time = 0.0
	if _idle_time >= IDLE_BEFORE_AUTOPILOT:
		var auto := _autopilot()
		drive = auto[0]
		reel = auto[1]
		trolley = auto[2]

	# Truck: ramps toward the requested speed, follows the ground.
	_drive = move_toward(_drive, drive, delta * 1.5)
	_truck.velocity.x = _drive * TRUCK_SPEED
	_truck.velocity.y += GRAVITY * delta
	_truck.move_and_slide()
	for wheel in _truck_wheels:
		wheel.rotation += _truck.velocity.x * delta / 14.0
	_tow.rope_length = clampf(_tow.rope_length + tow_reel * 80.0 * delta, 60.0, 260.0)

	# Crane: the trolley carries the rope's pinned start; the winch changes its length.
	_trolley_x = clampf(_trolley_x + trolley * TROLLEY_SPEED * delta, BEAM_X.x + 40.0, BEAM_X.y - 40.0)
	_crane.start_position = Vector2(_trolley_x, BEAM_Y + 14)
	_crane.rope_length = clampf(_crane.rope_length + reel * WINCH_SPEED * delta, 100.0, 300.0)

	_wrap()
	# The car (chassis and wheels) weighs 4 kg; its rolling resistance is the chassis damping.
	var tow_t := _tint(_tow, ROPE_COLOR, _tension(_tow, _car, 4.0, 1.2, &"tow") * 4.0)
	var crane_t := _tint(_crane, CABLE_COLOR, _tension(_crane, _crate, 4.0, 0.0, &"crane"))
	_status.text = "tow rope %.0f px, tension %s      crane cable %.0f px, tension %s" % [
		_tow.rope_length, _meter(tow_t), _crane.rope_length, _meter(crane_t)]
	queue_redraw()


## Rope tension, estimated from the pulled body's motion: the rope supplies whatever force
## gravity (and, for the car, its rolling resistance) doesn't, so along the rope
## T = m (a - g) . u + drag, with u pointing from the body up the rope. Returned in units of the
## body's weight and smoothed a little; 0 when the rope is slack.
func _tension(rope: PixelRope, body: RigidBody2D, mass: float, drag: float, key: StringName) -> float:
	if rope.get_point_count() == 0:
		return 0.0
	var delta := get_physics_process_delta_time()
	var v := body.linear_velocity
	var prev: Vector2 = get_meta(key, v)
	set_meta(key, v)
	var a := (v - prev) / delta
	var hook := rope.end_attachment.global_transform * rope.end_attachment_offset
	var top: Vector2 = rope.get_point(rope.get_point_count() - 2)
	var u := (top - hook).normalized()
	var t := maxf((a - Vector2(0, GRAVITY)).dot(u) + drag * v.dot(u), 0.0) * mass
	var chord := hook.distance_to(rope.get_point(0)) / rope.rope_length
	if chord < 0.9:
		t = 0.0  # Slack.
	var smooth_key := StringName(String(key) + "_t")
	var smoothed: float = lerpf(get_meta(smooth_key, t), t, 0.15)
	set_meta(smooth_key, smoothed)
	return smoothed / (mass * GRAVITY)


## Tints [param rope] from [param base] to red as [param tension] (in body weights) rises.
func _tint(rope: PixelRope, base: Color, tension: float) -> float:
	var t := clampf(tension / 1.6, 0.0, 1.0)
	rope.rope_color = base.lerp(TAUT_COLOR, t)
	return t


func _meter(t: float) -> String:
	var bars := int(round(t * 10.0))
	return "[" + "|".repeat(bars) + ".".repeat(10 - bars) + "]"


## Truck: drive, pause, drive on (the tow rope goes slack and snaps taut again). Winch: lift and
## lower the crate while the trolley shuttles along the beam.
func _autopilot() -> Array[float]:
	var phase := fmod(_time, 7.0)
	var drive := 1.0 if phase < 4.5 else (0.0 if phase < 6.0 else 1.0)
	var reel := -1.0 if fmod(_time, 6.0) < 2.4 else (1.0 if fmod(_time, 6.0) < 4.8 else 0.0)
	if _trolley_x > BEAM_X.y - 60.0:
		_trolley_dir = -1.0
	elif _trolley_x < BEAM_X.x + 60.0:
		_trolley_dir = 1.0
	var trolley := _trolley_dir if fmod(_time, 5.0) < 3.0 else 0.0
	return [drive, reel, trolley]


## When the car has left the screen on the right, truck and car come back in on the left.
func _wrap() -> void:
	if _car.global_position.x < 1380.0:
		if _truck.global_position.x < -200.0:
			_shift(1500.0)
		return
	_shift(-1500.0)


func _shift(dx: float) -> void:
	_truck.global_position.x += dx
	_car.global_position.x += dx
	for wheel in _car_wheels:
		wheel.global_position.x += dx
	# Rebuild the rope between its (moved) ends instead of letting it stretch across the screen.
	_tow.start_position = _truck.global_transform * _tow.start_attachment_offset
	_tow.end_position = _car.global_transform * _tow.end_attachment_offset
	_tow.reset_rope()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_idle_time = 0.0
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


func _make_rope(color: Color, pixel: int) -> PixelRope:
	var rope := PixelRope.new()
	rope.segment_length = 5.0
	rope.rope_color = color
	rope.pixel_size = pixel
	rope.long_range_tethers = true
	rope.enable_collisions = false
	rope.end_anchor_draggable = false
	rope.max_stretch_factor = 10.0
	rope.show_anchor_debug = false
	add_child(rope)
	return rope


func _make_truck(pos: Vector2) -> CharacterBody2D:
	var body := CharacterBody2D.new()
	body.position = pos
	body.floor_snap_length = 12.0
	body.floor_max_angle = deg_to_rad(50.0)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(96, 40)
	shape.shape = rect
	shape.position = Vector2(0, -4)
	body.add_child(shape)
	_add_rect(body, Rect2(-48, -14, 96, 26), Color(0.1, 0.1, 0.12))
	_add_rect(body, Rect2(-46, -12, 92, 22), Color(0.85, 0.55, 0.2))
	_add_rect(body, Rect2(12, -40, 36, 30), Color(0.1, 0.1, 0.12))
	_add_rect(body, Rect2(14, -38, 32, 28), Color(0.85, 0.55, 0.2))
	_add_rect(body, Rect2(28, -34, 14, 12), Color(0.45, 0.65, 0.75))
	# Tow boom at the back.
	_add_rect(body, Rect2(-46, -34, 6, 24), STEEL_DARK)
	_add_rect(body, Rect2(-50, 2, 8, 8), STEEL_DARK)
	for x in [-28.0, 28.0]:
		var wheel := _wheel_visual(14.0)
		wheel.position = Vector2(x, 12)
		body.add_child(wheel)
		_truck_wheels.append(wheel)
	add_child(body)
	return body


func _make_car(pos: Vector2) -> RigidBody2D:
	var chassis := RigidBody2D.new()
	chassis.mass = 3.0
	chassis.position = pos
	# Rolling resistance, so the car slows down by itself and the tow rope has to pull it.
	chassis.linear_damp = 1.2
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(88, 22)
	shape.shape = rect
	chassis.add_child(shape)
	_add_rect(chassis, Rect2(-44, -11, 88, 22), Color(0.1, 0.1, 0.12))
	_add_rect(chassis, Rect2(-42, -9, 84, 18), Color(0.35, 0.55, 0.8))
	_add_rect(chassis, Rect2(-24, -28, 46, 19), Color(0.1, 0.1, 0.12))
	_add_rect(chassis, Rect2(-22, -26, 42, 17), Color(0.35, 0.55, 0.8))
	_add_rect(chassis, Rect2(-18, -23, 16, 11), Color(0.45, 0.65, 0.75))
	_add_rect(chassis, Rect2(2, -23, 16, 11), Color(0.45, 0.65, 0.75))
	add_child(chassis)
	for x in [-28.0, 28.0]:
		var wheel := RigidBody2D.new()
		wheel.mass = 0.5
		wheel.position = pos + Vector2(x, 14)
		wheel.angular_damp = 2.0
		var material := PhysicsMaterial.new()
		material.friction = 1.0
		wheel.physics_material_override = material
		var wshape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 12.0
		wshape.shape = circle
		wheel.add_child(wshape)
		wheel.add_child(_wheel_visual(12.0))
		add_child(wheel)
		var joint := PinJoint2D.new()
		joint.position = wheel.position
		add_child(joint)
		joint.node_a = joint.get_path_to(chassis)
		joint.node_b = joint.get_path_to(wheel)
		joint.disable_collision = true
		_car_wheels.append(wheel)
	return chassis


func _make_crate(pos: Vector2) -> RigidBody2D:
	var body := RigidBody2D.new()
	body.mass = 4.0
	body.position = pos
	body.angular_damp = 3.0
	body.linear_damp = 0.3
	body.can_sleep = false
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(56, 48)
	shape.shape = rect
	body.add_child(shape)
	_add_rect(body, Rect2(-28, -24, 56, 48), Color(0.42, 0.25, 0.12))
	_add_rect(body, Rect2(-25, -21, 50, 42), Color(0.72, 0.47, 0.25))
	_add_rect(body, Rect2(-25, -3, 50, 6), Color(0.42, 0.25, 0.12))
	add_child(body)
	return body


func _wheel_visual(radius: float) -> Node2D:
	var wheel := Node2D.new()
	var tyre := Polygon2D.new()
	tyre.polygon = _circle(radius, 14)
	tyre.color = Color(0.1, 0.1, 0.12)
	wheel.add_child(tyre)
	var hub := Polygon2D.new()
	hub.polygon = _circle(radius * 0.5, 8)
	hub.color = STEEL
	wheel.add_child(hub)
	var spoke := Polygon2D.new()
	spoke.polygon = PackedVector2Array([Vector2(-1.5, -radius * 0.5), Vector2(1.5, -radius * 0.5),
			Vector2(1.5, radius * 0.5), Vector2(-1.5, radius * 0.5)])
	spoke.color = STEEL_DARK
	wheel.add_child(spoke)
	return wheel


## A road with a hill in the middle of the towing stretch.
func _build_ground() -> void:
	var points := PackedVector2Array([Vector2(-400, GROUND_Y), Vector2(460, GROUND_Y),
			Vector2(560, GROUND_Y - 40), Vector2(640, GROUND_Y - 56), Vector2(720, GROUND_Y - 40),
			Vector2(820, GROUND_Y), Vector2(1700, GROUND_Y), Vector2(1700, 760), Vector2(-400, 760)])
	var body := StaticBody2D.new()
	var shape := CollisionPolygon2D.new()
	shape.polygon = points
	body.add_child(shape)
	add_child(body)
	var dirt := Polygon2D.new()
	dirt.polygon = points
	dirt.color = DIRT_COLOR
	add_child(dirt)
	var top := Line2D.new()
	top.points = points.slice(0, 7)
	top.width = 6.0
	top.default_color = GROUND_COLOR
	add_child(top)


## Crane frame, trolley and hook block. Drawn by the root node, behind the ropes and bodies.
func _draw() -> void:
	for x in [BEAM_X.x, BEAM_X.y - 14.0]:
		draw_rect(Rect2(x, BEAM_Y, 14, GROUND_Y - BEAM_Y), Color(0.22, 0.23, 0.26))
	draw_rect(Rect2(BEAM_X.x, BEAM_Y - 16, BEAM_X.y - BEAM_X.x, 16), Color(0.3, 0.32, 0.36))
	var x := BEAM_X.x + 8.0
	while x < BEAM_X.y - 8.0:
		draw_rect(Rect2(x, BEAM_Y - 12, 10, 8), Color(0.85, 0.7, 0.2))
		x += 28.0
	# Trolley with its winch drum.
	var t := Vector2(_trolley_x, BEAM_Y)
	draw_rect(Rect2(t.x - 22, t.y - 4, 44, 18), STEEL_DARK)
	draw_rect(Rect2(t.x - 20, t.y - 2, 40, 14), STEEL)
	var drum_angle := _crane.rope_length / 8.0
	draw_circle(t + Vector2(0, 5), 7.0, STEEL_DARK)
	draw_line(t + Vector2(0, 5), t + Vector2(0, 5) + Vector2.from_angle(drum_angle) * 6.0, CABLE_COLOR, 2.0)
	# Hook block on the crate.
	var hook := _crate.global_transform * Vector2(0, -24)
	draw_rect(Rect2(hook - Vector2(5, 5), Vector2(10, 7)), STEEL_DARK)


func _add_rect(parent: Node, rect: Rect2, color: Color) -> void:
	var r := ColorRect.new()
	r.position = rect.position
	r.size = rect.size
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)


func _circle(radius: float, count: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in count:
		points.append(Vector2(radius, 0).rotated(TAU * float(i) / float(count)))
	return points


func _add_label() -> void:
	var label := Label.new()
	label.text = "Towing & winching: A/D drive, Q/E tow rope, W/S winch, arrows trolley, drag ropes, R reset.  Idle = autopilot"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(label)
	_status = Label.new()
	_status.position = Vector2(16, 32)
	_status.add_theme_color_override("font_color", Color(0.6, 0.62, 0.58))
	add_child(_status)

