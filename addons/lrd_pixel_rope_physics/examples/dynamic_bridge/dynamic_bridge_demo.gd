extends Node2D
## A rope bridge: RigidBody2D planks joined end to end by short PixelRopes with two-way coupling
## at both ends, tied to posts on two cliffs. It sags under its own weight and bounces as a
## walker and falling crates cross it. Each rope is tinted by its tension (how far the planks
## are pulled apart past the rope's length) and snaps ([method PixelRope.break_rope]) when held
## overloaded; a few seconds later the bridge is rebuilt. A plain handrail rope hangs above.
## [br]Controls: left click drops a crate, right click drops a heavy iron weight, drag the
## handrail with the mouse, R resets.
## With no input for a few seconds an autopilot drops crates (and now and then a weight).

const PLANK_COUNT := 8
const PLANK_SIZE := Vector2(64, 10)
const LINK_LENGTH := 14.0
const LINK_SEGMENTS := 4
const LEFT_POST := Vector2(330, 424)
const RIGHT_POST := Vector2(950, 424)
const CLIFF_TOP := 420.0
const LINK_BREAK_STRETCH := 1.45
const OVERLOAD_TIME := 0.15
const MAX_CRATES := 7
const IDLE_BEFORE_AUTOPILOT := 3.0
const REBUILD_DELAY := 3.0

const ROPE_COLOR := Color(0.85, 0.7, 0.45)
const ROPE_TAUT_COLOR := Color(0.95, 0.3, 0.2)
const PLANK_COLOR := Color(0.62, 0.42, 0.24)
const PLANK_EDGE := Color(0.33, 0.21, 0.11)
const CRATE_COLOR := Color(0.72, 0.47, 0.25)
const CRATE_EDGE := Color(0.42, 0.25, 0.12)
const ROCK_COLOR := Color(0.27, 0.29, 0.31)
const ROCK_TOP := Color(0.369, 0.634, 0.678)

var _planks: Array[RigidBody2D] = []
var _links: Array[PixelRope] = []
var _crates: Array[RigidBody2D] = []
var _walker: CharacterBody2D
var _walker_dir := 1.0
var _idle_time := IDLE_BEFORE_AUTOPILOT
var _drop_timer := 1.0
var _drops := 0
var _broken_time := -1.0
var _bridge_age := 0.0
var _saved_tick_rate := 60
## Seconds each rope has spent over its break point, so a short impact spike doesn't snap it.
var _overload: Dictionary = {}
var _status: Label


func _ready() -> void:
	seed(7)  # Same autopilot drops on every run.
	# A coupled rope corrects its bodies once per physics tick, so a chain of eight planks gives
	# under load. A 120 Hz tick (restored on exit) makes the bridge about four times stiffer; at
	# the default 60 Hz it sags more and the crates alone snap it.
	_saved_tick_rate = Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = 120
	_add_backdrop()
	_add_cliff(Rect2(0, CLIFF_TOP, LEFT_POST.x, 720 - CLIFF_TOP), true)
	_add_cliff(Rect2(RIGHT_POST.x, CLIFF_TOP, 1280 - RIGHT_POST.x, 720 - CLIFF_TOP), false)
	_add_post(LEFT_POST)
	_add_post(RIGHT_POST)
	_add_handrail()
	_build_bridge()
	_walker = _make_walker(Vector2(120, CLIFF_TOP - 16))
	add_child(_walker)
	_add_label()


func _exit_tree() -> void:
	Engine.physics_ticks_per_second = _saved_tick_rate


func _physics_process(delta: float) -> void:
	_idle_time += delta
	_update_walker(delta)
	_update_links(delta)
	if _idle_time >= IDLE_BEFORE_AUTOPILOT:
		_drop_timer -= delta
		if _drop_timer <= 0.0:
			_drops += 1
			var x := randf_range(LEFT_POST.x + 80.0, RIGHT_POST.x - 80.0)
			# Every fifth drop is a heavy weight, which may snap the bridge.
			_drop(Vector2(x, -30.0), _drops % 5 == 0)
			_drop_timer = randf_range(1.4, 2.2)
	for crate in _crates.duplicate():
		if crate.global_position.y > 800.0:
			_crates.erase(crate)
			crate.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_idle_time = 0.0
			_drop(get_global_mouse_position(), event.button_index == MOUSE_BUTTON_RIGHT)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


## Planks laid out along a circular arc as long as the bridge (so no rope starts stretched),
## each joined to the next by a short rope coupled at both ends. The end ropes are pinned at
## the posts.
func _build_bridge() -> void:
	var chord := RIGHT_POST.x - LEFT_POST.x
	var length := PLANK_COUNT * PLANK_SIZE.x + (PLANK_COUNT + 1) * LINK_LENGTH
	# Solve 2 R sin(a / 2) = chord with R a = length for the arc angle a (bisection).
	var lo := 0.001
	var hi := PI
	for _i in 40:
		var mid := (lo + hi) * 0.5
		if 2.0 * sin(mid * 0.5) / mid * length > chord:
			lo = mid
		else:
			hi = mid
	var angle := (lo + hi) * 0.5
	var radius := length / angle
	var center := (LEFT_POST + RIGHT_POST) * 0.5 - Vector2(0, radius * cos(angle * 0.5))
	for i in PLANK_COUNT:
		var along := (i + 1) * LINK_LENGTH + (i + 0.5) * PLANK_SIZE.x
		var a := -angle * 0.5 + angle * along / length
		var plank := _make_plank(center + Vector2(sin(a), cos(a)) * radius)
		plank.rotation = -a
		_planks.append(plank)
	var half := Vector2(PLANK_SIZE.x * 0.5, 0)
	_links.append(_make_link(LEFT_POST, null, Vector2.ZERO, _planks[0], -half))
	for i in PLANK_COUNT - 1:
		_links.append(_make_link(Vector2.ZERO, _planks[i], half, _planks[i + 1], -half))
	_links.append(_make_link(RIGHT_POST, null, Vector2.ZERO, _planks[PLANK_COUNT - 1], half))
	_broken_time = -1.0
	_bridge_age = 0.0


func _clear_bridge() -> void:
	for rope in _links:
		rope.queue_free()
	for plank in _planks:
		plank.queue_free()
	_links.clear()
	_planks.clear()
	_overload.clear()


## Tension: the rope keeps its points at their rest length and pulls the coupled planks back
## onto it, so under load the planks sit a little further apart than the rope is long. That
## gap (attachment distance / [member PixelRope.rope_length]) tints the rope from its rest
## colour to red, and held past [constant LINK_BREAK_STRETCH] the rope snaps
## ([method PixelRope.break_rope]). A few seconds later the bridge is rebuilt.
func _update_links(delta: float) -> void:
	var any_broken := false
	var worst := 1.0
	# Ropes start simulating a frame after they're added; give the new bridge a moment to settle.
	_bridge_age += delta
	var can_snap := _bridge_age > 1.0
	for rope in _links:
		if rope.get_state() == PixelRope.RopeState.BROKEN:
			any_broken = true
			continue
		var tension := _link_tension(rope)
		worst = maxf(worst, tension)
		var over: float = _overload.get(rope, 0.0)
		over = over + delta if tension >= LINK_BREAK_STRETCH and can_snap else 0.0
		_overload[rope] = over
		if over >= OVERLOAD_TIME:
			rope.break_rope()
			any_broken = true
			continue
		var t := clampf((tension - 1.0) / (LINK_BREAK_STRETCH - 1.0), 0.0, 1.0)
		rope.rope_color = ROPE_COLOR.lerp(ROPE_TAUT_COLOR, t)
	if any_broken:
		if _broken_time < 0.0:
			_broken_time = 0.0
		_broken_time += delta
		if _broken_time >= REBUILD_DELAY:
			_clear_bridge()
			for crate in _crates:
				crate.queue_free()
			_crates.clear()
			_build_bridge()
	_status.text = "rope tension %.2f / %.2f%s" % [worst, LINK_BREAK_STRETCH,
			"   SNAPPED: rebuilding..." if any_broken else ""]


## Distance between the rope's two attachment points over its rest length.
func _link_tension(rope: PixelRope) -> float:
	var a: Vector2 = rope.to_global(rope.start_position)
	if rope.start_attachment:
		a = rope.start_attachment.global_transform * rope.start_attachment_offset
	var b: Vector2 = rope.end_attachment.global_transform * rope.end_attachment_offset
	return a.distance_to(b) / rope.rope_length


## The walker strolls from cliff to cliff. A CharacterBody2D doesn't push rigid bodies by
## itself, so its weight is applied to the plank it stands on as an impulse.
func _update_walker(delta: float) -> void:
	_walker.velocity.y += 980.0 * delta
	_walker.velocity.x = _walker_dir * 70.0
	_walker.move_and_slide()
	for i in _walker.get_slide_collision_count():
		var hit := _walker.get_slide_collision(i)
		var body := hit.get_collider() as RigidBody2D
		if body and hit.get_normal().y < -0.5:
			body.apply_impulse(Vector2(0, 980.0 * 3.0 * delta), hit.get_position() - body.global_position)
	var x := _walker.global_position.x
	if _walker.is_on_wall():
		_walker_dir = -_walker_dir
	elif x > 1200.0:
		_walker_dir = -1.0
	elif x < 80.0:
		_walker_dir = 1.0
	if _walker.global_position.y > 800.0:
		_walker.global_position = Vector2(80.0, CLIFF_TOP - 16.0)
		_walker.velocity = Vector2.ZERO
		_walker_dir = 1.0
	(_walker.get_node("Body") as Node2D).scale.x = _walker_dir


func _drop(pos: Vector2, heavy: bool) -> void:
	var crate: RigidBody2D
	if heavy:
		crate = _make_box(pos, Vector2(34, 26), 20.0, Color(0.35, 0.37, 0.42), Color(0.16, 0.17, 0.2))
	else:
		var s := randf_range(26.0, 40.0)
		crate = _make_box(pos, Vector2(s, s), s * 0.04, CRATE_COLOR, CRATE_EDGE)
	crate.rotation = randf_range(-0.4, 0.4)
	_crates.append(crate)
	if _crates.size() > MAX_CRATES:
		_crates.pop_front().queue_free()


func _make_link(pin: Vector2, a: RigidBody2D, a_offset: Vector2, b: RigidBody2D,
		b_offset: Vector2) -> PixelRope:
	var rope := PixelRope.new()
	rope.segment_count = LINK_SEGMENTS
	rope.segment_length = LINK_LENGTH / float(LINK_SEGMENTS)
	rope.start_position = a.global_transform * a_offset if a else pin
	rope.end_position = b.global_transform * b_offset
	if a:
		rope.start_attachment = a
		rope.start_attachment_offset = a_offset
	rope.end_attachment = b
	rope.end_attachment_offset = b_offset
	rope.long_range_tethers = true
	rope.attachment_stiffness = 1.0
	# Snapping is decided by _update_links from the gap between the planks.
	rope.max_stretch_factor = 10.0
	rope.pixel_size = 3
	rope.rope_color = ROPE_COLOR
	rope.enable_collisions = false
	rope.interaction_mode = PixelRope.GrabMode.NONE
	rope.show_anchor_debug = false
	add_child(rope)
	return rope


## A handrail between the post tops: a plain rope (not coupled to the deck) that you can drag.
func _add_handrail() -> void:
	var rope := PixelRope.new()
	var from := LEFT_POST + Vector2(0, -54)
	var to := RIGHT_POST + Vector2(0, -54)
	rope.segment_count = 40
	rope.segment_length = from.distance_to(to) * 1.06 / 40.0
	rope.start_position = from
	rope.end_position = to
	rope.dynamic_end_anchor = false
	rope.long_range_tethers = true
	rope.pixel_size = 3
	rope.rope_color = ROPE_COLOR.darkened(0.15)
	rope.enable_collisions = false
	rope.end_anchor_draggable = false
	rope.max_stretch_factor = 10.0
	rope.show_anchor_debug = false
	add_child(rope)


func _make_plank(pos: Vector2) -> RigidBody2D:
	var body := _make_box(pos, PLANK_SIZE, 2.0, PLANK_COLOR, PLANK_EDGE)
	body.angular_damp = 2.0
	body.linear_damp = 0.3
	return body


func _make_box(pos: Vector2, size: Vector2, mass: float, fill_color: Color, edge_color: Color) -> RigidBody2D:
	var body := RigidBody2D.new()
	body.mass = mass
	body.position = pos
	# Crates fall fast onto thin planks: sweep their shapes so they don't tunnel through.
	body.continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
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
	fill.position = -size * 0.5 + Vector2(2, 2)
	fill.size = size - Vector2(4, 4)
	body.add_child(fill)
	add_child(body)
	return body


func _make_walker(pos: Vector2) -> CharacterBody2D:
	var body := CharacterBody2D.new()
	body.position = pos
	body.floor_snap_length = 6.0
	# Keep the walker on the bridge when a plank drops away under it, instead of launching it.
	body.platform_on_leave = CharacterBody2D.PLATFORM_ON_LEAVE_DO_NOTHING
	var shape := CollisionShape2D.new()
	# Rounded feet step over the gaps between planks.
	var capsule := CapsuleShape2D.new()
	capsule.radius = 13.0
	capsule.height = 28.0
	shape.shape = capsule
	body.add_child(shape)
	var visual := Node2D.new()
	visual.name = "Body"
	body.add_child(visual)
	for part in [[Vector2(-12, -14), Vector2(24, 28), Color(0.1, 0.1, 0.12)],
			[Vector2(-10, -12), Vector2(20, 24), Color(0.45, 0.75, 0.55)],
			[Vector2(2, -7), Vector2(4, 4), Color(0.1, 0.1, 0.12)]]:
		var r := ColorRect.new()
		r.position = part[0]
		r.size = part[1]
		r.color = part[2]
		visual.add_child(r)
	return body


func _add_cliff(rect: Rect2, left: bool) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	# A ragged rock face below a flat top.
	var face := Polygon2D.new()
	var edge_x := rect.end.x if left else rect.position.x
	var outer_x := rect.position.x if left else rect.end.x
	var points := PackedVector2Array([Vector2(outer_x, rect.position.y), Vector2(edge_x, rect.position.y)])
	var y := rect.position.y
	var step := 0
	while y < 720.0:
		y += 28.0
		step += 1
		var jag := (12.0 if step % 2 == 0 else -6.0) + float(step) * 3.0
		points.append(Vector2(edge_x + (-jag if left else jag), y))
	points.append(Vector2(outer_x, 720))
	face.polygon = points
	face.color = ROCK_COLOR
	add_child(face)
	var grass := ColorRect.new()
	grass.color = ROCK_TOP
	grass.position = rect.position
	grass.size = Vector2(rect.size.x, 8)
	add_child(grass)


func _add_post(pos: Vector2) -> void:
	var post := ColorRect.new()
	post.color = PLANK_EDGE
	post.position = pos + Vector2(-5, -50)
	post.size = Vector2(10, 50)
	add_child(post)
	var cap := ColorRect.new()
	cap.color = PLANK_COLOR
	cap.position = pos + Vector2(-7, -56)
	cap.size = Vector2(14, 8)
	add_child(cap)


func _add_backdrop() -> void:
	var far := Polygon2D.new()
	var points := PackedVector2Array([Vector2(0, 720)])
	for i in 17:
		var x := float(i) * 80.0
		points.append(Vector2(x, 300.0 + 70.0 * sin(float(i) * 1.7) + 40.0 * cos(float(i) * 0.6)))
	points.append(Vector2(1280, 720))
	far.polygon = points
	far.color = Color(0.13, 0.15, 0.16)
	add_child(far)
	var river := ColorRect.new()
	river.color = Color(0.16, 0.3, 0.38)
	river.position = Vector2(0, 670)
	river.size = Vector2(1280, 50)
	add_child(river)


func _add_label() -> void:
	var label := Label.new()
	label.text = "Rope bridge: planks joined by coupled ropes.  Click: drop a crate (right: iron weight), drag the handrail.  R: reset"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(label)
	_status = Label.new()
	_status.position = Vector2(16, 32)
	_status.add_theme_color_override("font_color", Color(0.6, 0.62, 0.58))
	add_child(_status)


