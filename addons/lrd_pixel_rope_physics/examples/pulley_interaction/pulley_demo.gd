extends Node2D
## Pulleys. A PixelRope can't wrap around a wheel by itself, so each pulley here is built in this
## script: every straight run of rope between a wheel and a body is its own PixelRope (pinned at
## the wheel, tied to the body with [member PixelRope.end_attachment]), and a small solver below
## couples the runs: their lengths always add up to the whole rope, so the bodies trade height.
## [br]Left: a counterweight lifting a crate over one wheel (an Atwood machine). Right: a 2:1
## block and tackle; a winch reels the rope in and out ([member PixelRope.rope_length] of the
## runs follows it) and the moving pulley lifts the load half as far, with half the force.
## [br]Controls: drag the counterweight, the crates or the moving pulley with the mouse; W/S run
## the winch; R resets. With no input for a few seconds an autopilot works both.

const GRAVITY := 980.0
## Fraction of the length error corrected per physics frame (Baumgarte).
const BIAS := 0.25
const IDLE_BEFORE_AUTOPILOT := 3.0
const WINCH_SPEED := 160.0
const FLOOR_Y := 680.0
const BEAM_Y := 96.0

const ROPE_COLOR := Color(0.85, 0.7, 0.45)
const STEEL := Color(0.55, 0.58, 0.64)
const STEEL_DARK := Color(0.2, 0.21, 0.24)
const BEAM_COLOR := Color(0.25, 0.27, 0.3)
const FLOOR_COLOR := Color(0.369, 0.634, 0.678)
const CRATE_COLOR := Color(0.72, 0.47, 0.25)
const CRATE_EDGE := Color(0.42, 0.25, 0.12)


## One straight run of a rope: from [member fixed] (where it leaves a wheel or an anchor) to
## [member offset] on [member body], drawn by [member rope].
class Run:
	var fixed: Vector2
	var body: RigidBody2D
	var offset: Vector2
	var rope: PixelRope

	func attach_point() -> Vector2:
		return body.global_transform * offset

	func length() -> float:
		return fixed.distance_to(attach_point())


## A rope made of runs whose lengths must add up to at most [member total].
class Pulley:
	var runs: Array[Run] = []
	var total := 0.0
	var slack := 0.0


# Atwood machine
const WHEEL_A := Vector2(340, 150)
const WHEEL_A_R := 24.0
var _atwood := Pulley.new()
var _counterweight: RigidBody2D
var _wheel_a_angle := 0.0

# Block and tackle
const ANCHOR := Vector2(818, BEAM_Y + 6)
const WHEEL_F := Vector2(880, 150)
const WHEEL_R := 20.0
const DRUM := Vector2(920, 636)
const DRUM_R := 18.0
var _tackle := Pulley.new()
var _block: RigidBody2D
var _winch_run: PixelRope
var _wound := 0.0
var _wheel_f_angle := 0.0
var _block_angle := 0.0
var _prev_d1 := 0.0

var _dragged: RigidBody2D
var _mouse_drag := false
var _drag_offset := Vector2.ZERO
var _drag_target := Vector2.ZERO
var _idle_time := IDLE_BEFORE_AUTOPILOT
var _time := 0.0
var _label: Label


func _ready() -> void:
	_add_static(Rect2(0, FLOOR_Y, 1280, 40))
	_build_atwood()
	_build_tackle()
	_add_labels()


func _physics_process(delta: float) -> void:
	_time += delta
	_idle_time += delta
	var winch := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		winch -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		winch += 1.0
	if winch != 0.0:
		_idle_time = 0.0
	if _idle_time >= IDLE_BEFORE_AUTOPILOT:
		winch = _autopilot()

	# The winch pays out (or takes in) rope: the tackle's two runs share what's left of it.
	var before := _tackle.total
	_tackle.total = clampf(_tackle.total + winch * WINCH_SPEED * delta, 220.0, 900.0)
	_wound -= _tackle.total - before

	_apply_drag()
	_solve(_atwood, delta)
	_solve(_tackle, delta)
	_update_runs(_atwood)
	_update_runs(_tackle)

	# Wheels turn with the rope running over them.
	var d_a := _atwood.runs[0].length()
	_wheel_a_angle = d_a / WHEEL_A_R
	_wheel_f_angle = -_wound / WHEEL_R
	var d1 := _tackle.runs[0].length()
	_block_angle += (d1 - _prev_d1) / WHEEL_R
	_prev_d1 = d1

	var load_weight := 6.0 + 1.5
	_label.text = "winch: %+.0f px rope   block and tackle 2:1: each run holds %.1f of %.1f kg%s" % [
		-_wound, load_weight * 0.5, load_weight,
		"   (slack)" if _tackle.slack > 1.0 else ""]
	queue_redraw()


## Rope can only pull: if the runs are longer than the rope (C > 0) or are moving apart while
## taut, one impulse along each run, shared by inverse mass, brings their total back to the
## rope's length. Gravity for this frame is included in the predicted velocities.
func _solve(pulley: Pulley, delta: float) -> void:
	var c := -pulley.total
	for run in pulley.runs:
		c += run.length()
	pulley.slack = maxf(-c, 0.0)
	if c < -0.5:
		return
	# Gather each body's linear and angular Jacobian (several runs may share a body).
	var bodies: Array[RigidBody2D] = []
	var lin: Array[Vector2] = []
	var ang: Array[float] = []
	var jv := 0.0
	for run in pulley.runs:
		var p := run.attach_point()
		var u := (p - run.fixed).normalized()
		var r := p - run.body.global_position
		var v := run.body.linear_velocity + Vector2(-r.y, r.x) * run.body.angular_velocity
		v.y += GRAVITY * run.body.gravity_scale * delta
		jv += u.dot(v)
		var k := bodies.find(run.body)
		if k < 0:
			bodies.append(run.body)
			lin.append(Vector2.ZERO)
			ang.append(0.0)
			k = bodies.size() - 1
		lin[k] += u
		ang[k] += r.cross(u)
	var eff := 0.0
	for k in bodies.size():
		var state := PhysicsServer2D.body_get_direct_state(bodies[k].get_rid())
		var inv_m := state.inverse_mass if state else 1.0 / bodies[k].mass
		var inv_i := state.inverse_inertia if state else 0.0
		eff += inv_m * lin[k].length_squared() + inv_i * ang[k] * ang[k]
	if eff <= 0.0:
		return
	var lambda := -(jv + BIAS * maxf(c, 0.0) / delta) / eff
	if lambda >= 0.0:
		return
	for k in bodies.size():
		bodies[k].apply_central_impulse(lin[k] * lambda)
		bodies[k].apply_torque_impulse(ang[k] * lambda)


## Each run's PixelRope gets its current length plus a share of any slack, so a slack rope sags.
func _update_runs(pulley: Pulley) -> void:
	var share := pulley.slack / float(pulley.runs.size())
	for run in pulley.runs:
		run.rope.rope_length = maxf(run.length() + share, 4.0)


## Counterweight: hauled up, then let go to lift the crate. Winch: a slow sine.
func _autopilot() -> float:
	var cycle := fmod(_time, 9.0)
	if _mouse_drag:
		return 0.0
	if cycle < 3.0:
		if not _dragged:
			_dragged = _counterweight
			_drag_offset = Vector2(0, 10)
		_drag_target = Vector2(WHEEL_A.x - WHEEL_A_R, 300.0)
	elif _dragged == _counterweight:
		_dragged = null
	return sin(_time * 0.7) * 0.9


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_idle_time = 0.0
		if event.pressed:
			var query := PhysicsPointQueryParameters2D.new()
			query.position = get_global_mouse_position()
			for hit in get_world_2d().direct_space_state.intersect_point(query):
				if hit["collider"] is RigidBody2D:
					_dragged = hit["collider"]
					_mouse_drag = true
					_drag_offset = _dragged.global_transform.affine_inverse() * query.position
					break
		elif _mouse_drag:
			_dragged = null
			_mouse_drag = false
	elif event is InputEventMouseMotion:
		if _mouse_drag:
			_idle_time = 0.0
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


## A damped spring from the grabbed point to the mouse (or the autopilot's target).
func _apply_drag() -> void:
	if not _dragged:
		return
	if _mouse_drag:
		_drag_target = get_global_mouse_position()
	var p := _dragged.global_transform * _drag_offset
	var r := p - _dragged.global_position
	var v := _dragged.linear_velocity + Vector2(-r.y, r.x) * _dragged.angular_velocity
	var force := ((_drag_target - p) * 60.0 - v * 10.0) * _dragged.mass
	_dragged.apply_force(force.limit_length(_dragged.mass * 4000.0), r)


func _build_atwood() -> void:
	_counterweight = _make_box(Vector2(WHEEL_A.x - WHEEL_A_R, 330), Vector2(40, 56), 6.0,
			STEEL, STEEL_DARK)
	var crate := _make_box(Vector2(WHEEL_A.x + WHEEL_A_R, FLOOR_Y - 26), Vector2(52, 52), 5.0,
			CRATE_COLOR, CRATE_EDGE)
	_atwood.runs.append(_make_run(WHEEL_A + Vector2(-WHEEL_A_R, 0), _counterweight, Vector2(0, -28)))
	_atwood.runs.append(_make_run(WHEEL_A + Vector2(WHEEL_A_R, 0), crate, Vector2(0, -26)))
	_atwood.total = _atwood.runs[0].length() + _atwood.runs[1].length()


func _build_tackle() -> void:
	# The moving pulley: a wheel that can't spin (its rope runs over it), a hook below.
	_block = RigidBody2D.new()
	_block.mass = 1.5
	_block.lock_rotation = true
	_block.can_sleep = false
	_block.position = Vector2(ANCHOR.x + WHEEL_R, 380)
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = WHEEL_R
	shape.shape = circle
	_block.add_child(shape)
	add_child(_block)

	var cargo := _make_box(_block.position + Vector2(0, 110), Vector2(76, 48), 6.0, CRATE_COLOR, CRATE_EDGE)
	# The load hangs from the block on a short rope coupled at both ends.
	var sling := PixelRope.new()
	sling.segment_count = 12
	sling.segment_length = 5.0
	sling.start_position = _block.position + Vector2(0, WHEEL_R)
	sling.end_position = cargo.position + Vector2(0, -24)
	sling.start_attachment = _block
	sling.start_attachment_offset = Vector2(0, WHEEL_R)
	sling.end_attachment = cargo
	sling.end_attachment_offset = Vector2(0, -24)
	_style_rope(sling)
	sling.rope_color = STEEL
	add_child(sling)

	_tackle.runs.append(_make_run(ANCHOR, _block, Vector2(-WHEEL_R, 0)))
	_tackle.runs.append(_make_run(WHEEL_F + Vector2(-WHEEL_R, 0), _block, Vector2(WHEEL_R, 0)))
	_tackle.total = _tackle.runs[0].length() + _tackle.runs[1].length()
	_prev_d1 = _tackle.runs[0].length()

	# The run from the fixed wheel down to the winch drum: both ends fixed, always taut.
	_winch_run = PixelRope.new()
	_winch_run.segment_count = 40
	_winch_run.start_position = WHEEL_F + Vector2(WHEEL_R, 0)
	_winch_run.end_position = DRUM + Vector2(-DRUM_R, 0)
	_winch_run.segment_length = _winch_run.start_position.distance_to(_winch_run.end_position) / 40.0
	_winch_run.dynamic_end_anchor = false
	_style_rope(_winch_run)
	add_child(_winch_run)


func _make_run(fixed: Vector2, body: RigidBody2D, offset: Vector2) -> Run:
	var run := Run.new()
	run.fixed = fixed
	run.body = body
	run.offset = offset
	var rope := PixelRope.new()
	rope.segment_count = 30
	rope.start_position = fixed
	rope.end_position = body.global_transform * offset
	rope.segment_length = maxf(fixed.distance_to(rope.end_position), 8.0) / 30.0
	rope.end_attachment = body
	rope.end_attachment_offset = offset
	# The pulley solver pulls the bodies; the rope just follows them.
	rope.pull_attached_bodies = false
	_style_rope(rope)
	add_child(rope)
	run.rope = rope
	return run


func _style_rope(rope: PixelRope) -> void:
	rope.rope_color = ROPE_COLOR
	rope.pixel_size = 3
	rope.long_range_tethers = true
	rope.enable_collisions = false
	rope.interaction_mode = PixelRope.GrabMode.NONE
	rope.max_stretch_factor = 10.0
	rope.show_anchor_debug = false


func _make_box(pos: Vector2, size: Vector2, mass: float, fill_color: Color, edge_color: Color) -> RigidBody2D:
	var body := RigidBody2D.new()
	body.mass = mass
	body.position = pos
	body.angular_damp = 1.0
	# The pulley solver only acts on awake bodies; a counterweight that fell asleep while held
	# still would hang in the air.
	body.can_sleep = false
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	shape.shape = rect
	body.add_child(shape)
	var edge := ColorRect.new()
	edge.color = edge_color
	edge.position = -size * 0.5
	edge.size = size
	body.add_child(edge)
	var fill := ColorRect.new()
	fill.color = fill_color
	fill.position = -size * 0.5 + Vector2(3, 3)
	fill.size = size - Vector2(6, 6)
	body.add_child(fill)
	add_child(body)
	return body


func _add_static(rect: Rect2) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	body.add_child(shape)
	add_child(body)


## Beam, wheels, the rope over the wheels, the winch drum and the drag line. Drawn by the root
## node, so behind the ropes and bodies.
func _draw() -> void:
	# A faint brick wall behind the workshop.
	for row in range(int((FLOOR_Y - BEAM_Y) / 24.0) + 1):
		var y := BEAM_Y + float(row) * 24.0
		var shift := 0.0 if row % 2 == 0 else 32.0
		for col in 21:
			draw_rect(Rect2(float(col) * 64.0 - shift + 2.0, y + 2.0, 60.0, 20.0), Color(0.1, 0.105, 0.09))
	draw_rect(Rect2(0, BEAM_Y - 40, 1280, 40), BEAM_COLOR)
	draw_rect(Rect2(0, FLOOR_Y, 1280, 40), FLOOR_COLOR)
	# Wheel brackets.
	for c in [WHEEL_A, WHEEL_F]:
		draw_rect(Rect2(c.x - 4, BEAM_Y, 8, c.y - BEAM_Y), STEEL_DARK)
	draw_rect(Rect2(ANCHOR.x - 6, BEAM_Y, 12, 8), STEEL_DARK)

	_draw_wheel(WHEEL_A, WHEEL_A_R, _wheel_a_angle)
	draw_arc(WHEEL_A, WHEEL_A_R, PI, TAU, 24, ROPE_COLOR, 3.0)
	_draw_wheel(WHEEL_F, WHEEL_R, _wheel_f_angle)
	draw_arc(WHEEL_F, WHEEL_R, PI, TAU, 24, ROPE_COLOR, 3.0)
	_draw_wheel(_block.global_position, WHEEL_R, _block_angle)
	draw_arc(_block.global_position, WHEEL_R, 0.0, PI, 24, ROPE_COLOR, 3.0)

	# Winch: a stand, a drum with the wound rope, and a crank.
	draw_rect(Rect2(DRUM.x - 26, DRUM.y - 6, 52, FLOOR_Y - DRUM.y + 6), STEEL_DARK)
	draw_circle(DRUM, DRUM_R + 4.0, STEEL_DARK)
	draw_circle(DRUM, DRUM_R, ROPE_COLOR.darkened(0.25))
	var turn := _wound / DRUM_R
	for i in 3:
		var a := turn + TAU * float(i) / 3.0
		draw_line(DRUM, DRUM + Vector2.from_angle(a) * DRUM_R, ROPE_COLOR.darkened(0.5), 2.0)
	var crank := DRUM + Vector2.from_angle(turn) * (DRUM_R + 12.0)
	draw_line(DRUM, crank, STEEL, 3.0)
	draw_circle(crank, 4.0, STEEL)

	if _dragged:
		var p := _dragged.global_transform * _drag_offset
		draw_line(p, _drag_target, Color(0.95, 0.8, 0.35, 0.7), 1.5)
		draw_circle(_drag_target, 4.0, Color(0.95, 0.8, 0.35))


func _draw_wheel(center: Vector2, radius: float, angle: float) -> void:
	draw_circle(center, radius, STEEL_DARK)
	draw_circle(center, radius - 3.0, STEEL)
	for i in 3:
		var a := angle + TAU * float(i) / 3.0
		draw_line(center - Vector2.from_angle(a) * (radius - 4.0), center + Vector2.from_angle(a) * (radius - 4.0),
				STEEL_DARK, 3.0)
	draw_circle(center, 4.0, STEEL_DARK)


func _add_labels() -> void:
	var label := Label.new()
	label.text = "Pulleys: drag the counterweight, crates or pulley block with the mouse.  W/S: winch.  R: reset.  Idle = autopilot"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(label)
	_label = Label.new()
	_label.position = Vector2(16, 32)
	_label.add_theme_color_override("font_color", Color(0.6, 0.62, 0.58))
	add_child(_label)
	for caption in [["counterweight", Vector2(WHEEL_A.x - 60.0, 640)],
			["2:1 block and tackle", Vector2(ANCHOR.x - 60.0, 640)]]:
		var l := Label.new()
		l.text = caption[0]
		l.position = caption[1] + Vector2(0, 46)
		l.add_theme_color_override("font_color", Color(0.1, 0.12, 0.12))
		add_child(l)
