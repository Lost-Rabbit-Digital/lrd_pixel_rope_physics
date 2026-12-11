extends Node2D
## Ropes tied to RigidBody2D nodes with two-way coupling: a wrecking ball on a chain
## (SEGMENT_SPRITES), crates on a pixel rope and a textured cable (LINE), and a sign hung from
## two ropes that tilts and spins. Drag any rope with the mouse; R resets the scene.

const CHAIN_LINK := preload("res://addons/lrd_pixel_rope_physics/examples/rigid_bodies/chain_link.png")
const TWISTED_ROPE := preload("res://addons/lrd_pixel_rope_physics/examples/rigid_bodies/twisted_rope.png")

const GROUND_COLOR := Color(0.369, 0.634, 0.678)
const CRATE_COLOR := Color(0.72, 0.47, 0.25)
const CRATE_EDGE := Color(0.42, 0.25, 0.12)
const BEAM_COLOR := Color(0.25, 0.27, 0.3)


func _ready() -> void:
	_add_static_rect(Rect2(0, 680, 1280, 40), GROUND_COLOR)
	_add_beam(Rect2(0, 40, 1280, 16))
	_add_label()

	# Wrecking ball: 52 chain links (520 px) from a pivot, released from the left so it swings
	# through the crate stack at the bottom of its arc.
	var pivot := Vector2(560, 56)
	var ball := _add_ball(pivot + Vector2(-520, 0).rotated(deg_to_rad(-40.0)), 30.0, 10.0)
	var chain := _add_rope(pivot, ball, Vector2.ZERO, 52, 10.0)
	chain.render_mode = PixelRope.RenderMode.SEGMENT_SPRITES
	chain.rope_texture = CHAIN_LINK
	chain.line_width = 8.0

	for column in 2:
		for row in 3:
			_add_crate(Vector2(530 + column * 46, 658 - row * 46), Vector2(44, 44), 1.5)

	# A crate on a pixel rope, pulled out to the side so it swings.
	var crate := _add_crate(Vector2(920, 230), Vector2(40, 40), 2.0)
	var pixel_rope := _add_rope(Vector2(820, 56), crate, Vector2(0, -20), 40, 5.0)
	pixel_rope.rope_color = Color(0.8, 0.6, 0.2)

	# A heavier crate on a textured cable.
	var barrel := _add_crate(Vector2(1070, 350), Vector2(48, 36), 4.0)
	var cable := _add_rope(Vector2(1000, 56), barrel, Vector2(0, -18), 30, 10.0)
	cable.render_mode = PixelRope.RenderMode.LINE
	cable.rope_texture = TWISTED_ROPE
	cable.line_width = 6.0

	# A sign hung from two ropes: the off-centre attachment points make it tilt and spin.
	var sign_board := _add_crate(Vector2(1150, 225), Vector2(150, 34), 3.0)
	sign_board.rotation = deg_to_rad(18.0)
	_add_rope(Vector2(1090, 56), sign_board, Vector2(-65, -17), 30, 5.5).rope_color = Color(0.85, 0.85, 0.8)
	_add_rope(Vector2(1210, 56), sign_board, Vector2(65, -17), 30, 5.5).rope_color = Color(0.85, 0.85, 0.8)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


## A rope pinned at [param pin] whose end is tied to [param body] at [param offset].
func _add_rope(pin: Vector2, body: RigidBody2D, offset: Vector2, segments: int, seg_len: float) -> PixelRope:
	var rope := PixelRope.new()
	rope.segment_count = segments
	rope.segment_length = seg_len
	rope.start_position = pin
	rope.end_position = body.global_transform * offset
	rope.end_attachment = body
	rope.end_attachment_offset = offset
	rope.long_range_tethers = true
	rope.show_anchor_debug = false
	add_child(rope)
	return rope


func _add_ball(pos: Vector2, radius: float, mass: float) -> RigidBody2D:
	var body := RigidBody2D.new()
	body.mass = mass
	body.position = pos
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	body.add_child(shape)
	var outline := Polygon2D.new()
	outline.polygon = _circle_points(radius, 20)
	outline.color = Color(0.12, 0.13, 0.15)
	body.add_child(outline)
	var fill := Polygon2D.new()
	fill.polygon = _circle_points(radius - 3.0, 20)
	fill.color = Color(0.33, 0.35, 0.4)
	body.add_child(fill)
	var shine := Polygon2D.new()
	shine.polygon = _circle_points(radius * 0.3, 10)
	shine.position = Vector2(-radius * 0.35, -radius * 0.35)
	shine.color = Color(0.55, 0.58, 0.64)
	body.add_child(shine)
	add_child(body)
	return body


func _add_crate(pos: Vector2, size: Vector2, mass: float) -> RigidBody2D:
	var body := RigidBody2D.new()
	body.mass = mass
	body.position = pos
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
	fill.position = -size * 0.5 + Vector2(3, 3)
	fill.size = size - Vector2(6, 6)
	body.add_child(fill)
	add_child(body)
	return body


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


func _add_beam(rect: Rect2) -> void:
	var beam := ColorRect.new()
	beam.color = BEAM_COLOR
	beam.position = rect.position
	beam.size = rect.size
	add_child(beam)


func _add_label() -> void:
	var label := Label.new()
	label.text = "Rigid bodies: ropes pull RigidBody2D both ways.  Drag a rope with the mouse.  R: reset"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	add_child(label)


func _circle_points(radius: float, count: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in count:
		points.append(Vector2(radius, 0).rotated(TAU * float(i) / float(count)))
	return points
