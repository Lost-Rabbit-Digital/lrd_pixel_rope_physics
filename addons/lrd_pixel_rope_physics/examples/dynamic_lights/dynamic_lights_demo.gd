extends Node2D
## Lanterns on ropes in a dark room. Each lantern is a RigidBody2D hanging from a PixelRope
## (two-way coupled) and carries a PointLight2D with shadows; pillars, crates and the ropes
## themselves cast shadows through LightOccluder2D nodes, so the light and shadows move as the
## lanterns swing. Each rope's occluder is a polyline rebuilt from [method PixelRope.get_points]
## every frame. Works with the Compatibility renderer.
## [br]Controls: drag a lantern (or any rope) with the mouse and let go to swing it; R resets.
## With no input for a few seconds, draughts push the lanterns about.

const CEILING_Y := 60.0
const FLOOR_Y := 660.0
const IDLE_BEFORE_AUTOPILOT := 3.0
## [x, rope length, light colour]
const LANTERNS := [
	[230.0, 250.0, Color(1.0, 0.72, 0.38)],
	[520.0, 360.0, Color(1.0, 0.55, 0.3)],
	[800.0, 210.0, Color(0.55, 0.75, 1.0)],
	[1060.0, 320.0, Color(1.0, 0.8, 0.5)],
]

var _lanterns: Array[RigidBody2D] = []
var _ropes: Array[PixelRope] = []
var _rope_occluders: Array[LightOccluder2D] = []
var _lights: Array[PointLight2D] = []
var _dragged: RigidBody2D
var _idle_time := IDLE_BEFORE_AUTOPILOT
var _gust_timer := 0.4
var _time := 0.0
var _light_texture: GradientTexture2D


func _ready() -> void:
	seed(3)
	var dark := CanvasModulate.new()
	dark.color = Color(0.07, 0.07, 0.09)
	add_child(dark)
	_light_texture = _make_light_texture()
	_build_room()
	for i in LANTERNS.size():
		_add_lantern(i, LANTERNS[i][0], LANTERNS[i][1], LANTERNS[i][2])
	# Start them swinging.
	_lanterns[0].linear_velocity = Vector2(260, 0)
	_lanterns[1].linear_velocity = Vector2(-200, 0)
	_lanterns[3].linear_velocity = Vector2(150, 0)
	_add_label()


func _physics_process(delta: float) -> void:
	_time += delta
	_idle_time += delta
	if _dragged:
		var target := get_global_mouse_position()
		var force := ((target - _dragged.global_position) * 80.0 - _dragged.linear_velocity * 12.0) * _dragged.mass
		_dragged.apply_central_force(force.limit_length(_dragged.mass * 5000.0))
	elif _idle_time >= IDLE_BEFORE_AUTOPILOT:
		_gust_timer -= delta
		if _gust_timer <= 0.0:
			_gust_timer = randf_range(1.2, 2.4)
			var lantern := _lanterns[randi() % _lanterns.size()]
			lantern.apply_central_impulse(Vector2(randf_range(-1.0, 1.0) * 260.0, -40.0) * lantern.mass)

	for i in _ropes.size():
		var rope := _ropes[i]
		if rope.get_point_count() > 1:
			_rope_occluders[i].occluder.polygon = rope.get_points()
		# A candle-like flicker.
		_lights[i].energy = 1.1 + 0.07 * sin(_time * 13.0 + float(i) * 2.1) + 0.04 * sin(_time * 31.0 + float(i))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_idle_time = 0.0
		if event.pressed:
			var mouse := get_global_mouse_position()
			for lantern in _lanterns:
				if lantern.global_position.distance_to(mouse) < 26.0:
					_dragged = lantern
					get_viewport().set_input_as_handled()
					return
		else:
			_dragged = null
	elif event is InputEventMouseMotion and _dragged:
		_idle_time = 0.0
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


func _add_lantern(index: int, x: float, length: float, color: Color) -> void:
	var top := Vector2(x, CEILING_Y)
	var body := RigidBody2D.new()
	body.mass = 1.2
	body.position = top + Vector2(0, length + 16.0)
	body.angular_damp = 2.0
	body.linear_damp = 0.05
	body.can_sleep = false
	# Lanterns only bump the room, not each other's light paths.
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(22, 30)
	shape.shape = rect
	body.add_child(shape)
	body.add_child(_lantern_visual(color))

	var light := PointLight2D.new()
	light.texture = _light_texture
	light.texture_scale = 3.0
	light.color = color
	light.energy = 1.2
	light.shadow_enabled = true
	light.shadow_color = Color(0, 0, 0, 0.85)
	light.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	light.shadow_filter_smooth = 1.5
	# Every rope's occluder is on its own light-mask bit (2..5); a lantern ignores its own rope,
	# which would otherwise throw a shadow straight up from the lantern.
	light.shadow_item_cull_mask = 0xFFFFF & ~(1 << (index + 1))
	body.add_child(light)
	add_child(body)
	_lanterns.append(body)
	_lights.append(light)

	var rope := PixelRope.new()
	rope.segment_count = int(length / 8.0)
	rope.segment_length = length / float(rope.segment_count)
	rope.start_position = top
	rope.end_position = body.position + Vector2(0, -16)
	rope.end_attachment = body
	rope.end_attachment_offset = Vector2(0, -16)
	rope.long_range_tethers = true
	rope.rope_color = Color(0.85, 0.7, 0.5)
	rope.pixel_size = 3
	rope.enable_collisions = false
	rope.end_anchor_draggable = false
	rope.max_stretch_factor = 10.0
	rope.show_anchor_debug = false
	add_child(rope)
	_ropes.append(rope)

	var occluder := LightOccluder2D.new()
	occluder.occluder = OccluderPolygon2D.new()
	occluder.occluder.closed = false
	occluder.occluder_light_mask = 1 << (index + 1)
	occluder.occluder.polygon = PackedVector2Array([top, body.position])
	add_child(occluder)
	_rope_occluders.append(occluder)


func _lantern_visual(color: Color) -> Node2D:
	var root := Node2D.new()
	var frame := Polygon2D.new()
	frame.polygon = PackedVector2Array([Vector2(-8, -16), Vector2(8, -16), Vector2(12, -10),
			Vector2(12, 12), Vector2(8, 16), Vector2(-8, 16), Vector2(-12, 12), Vector2(-12, -10)])
	frame.color = Color(0.2, 0.18, 0.16)
	root.add_child(frame)
	var glass := Polygon2D.new()
	glass.polygon = PackedVector2Array([Vector2(-8, -9), Vector2(8, -9), Vector2(8, 11), Vector2(-8, 11)])
	glass.color = color.lightened(0.5)
	root.add_child(glass)
	var flame := Polygon2D.new()
	flame.polygon = PackedVector2Array([Vector2(0, -6), Vector2(4, 4), Vector2(0, 8), Vector2(-4, 4)])
	flame.color = Color(1.0, 0.95, 0.8)
	root.add_child(flame)
	var bar := Polygon2D.new()
	bar.polygon = PackedVector2Array([Vector2(-1, -9), Vector2(1, -9), Vector2(1, 11), Vector2(-1, 11)])
	bar.color = Color(0.2, 0.18, 0.16)
	root.add_child(bar)
	return root


## Walls, floor, ceiling beam, pillars and crates. Solid things also get a LightOccluder2D.
func _build_room() -> void:
	var wall := Node2D.new()
	wall.draw.connect(_draw_wall.bind(wall))
	add_child(wall)
	_add_solid(Rect2(0, 0, 1280, CEILING_Y), Color(0.3, 0.28, 0.26), false)
	_add_solid(Rect2(0, FLOOR_Y, 1280, 720 - FLOOR_Y), Color(0.42, 0.36, 0.3), false)
	_add_solid(Rect2(370, 300, 36, FLOOR_Y - 300), Color(0.5, 0.46, 0.42), true)
	_add_solid(Rect2(920, 380, 40, FLOOR_Y - 380), Color(0.5, 0.46, 0.42), true)
	for crate in [Rect2(120, 600, 60, 60), Rect2(170, 560, 44, 44), Rect2(640, 590, 70, 70),
			Rect2(700, 620, 40, 40), Rect2(1130, 580, 80, 80), Rect2(1150, 540, 40, 40)]:
		_add_solid(crate, Color(0.62, 0.42, 0.24), true)
	# A shelf with jars, high on the wall.
	_add_solid(Rect2(600, 200, 150, 10), Color(0.5, 0.36, 0.22), true)
	for jar in [Rect2(612, 172, 18, 28), Rect2(640, 180, 14, 20), Rect2(700, 168, 22, 32)]:
		_add_solid(jar, Color(0.45, 0.55, 0.5), true)


func _draw_wall(wall: Node2D) -> void:
	wall.draw_rect(Rect2(0, CEILING_Y, 1280, FLOOR_Y - CEILING_Y), Color(0.4, 0.37, 0.34))
	for row in range(int((FLOOR_Y - CEILING_Y) / 28.0) + 1):
		var y := CEILING_Y + float(row) * 28.0
		var shift := 0.0 if row % 2 == 0 else 36.0
		for col in 19:
			wall.draw_rect(Rect2(float(col) * 72.0 - shift + 3.0, y + 3.0, 66.0, 22.0), Color(0.47, 0.43, 0.39))


func _add_solid(rect: Rect2, color: Color, occlude: bool) -> void:
	var body := StaticBody2D.new()
	body.position = rect.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	body.add_child(shape)
	var visual := Polygon2D.new()
	var half := rect.size * 0.5
	visual.polygon = PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
	visual.color = color
	body.add_child(visual)
	if occlude:
		var occluder := LightOccluder2D.new()
		occluder.occluder = OccluderPolygon2D.new()
		occluder.occluder.polygon = visual.polygon
		body.add_child(occluder)
	add_child(body)


func _make_light_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.2, Color(1, 1, 1, 0.6))
	gradient.add_point(0.6, Color(1, 1, 1, 0.12))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 256
	texture.height = 256
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	return texture


func _add_label() -> void:
	# On its own canvas layer, so the dark CanvasModulate doesn't dim it.
	var layer := CanvasLayer.new()
	add_child(layer)
	var label := Label.new()
	label.text = "Dynamic lights: lanterns on ropes cast moving shadows.  Drag a lantern or rope to swing it.  R: reset"
	label.position = Vector2(16, 8)
	label.add_theme_color_override("font_color", Color(0.85, 0.87, 0.8))
	layer.add_child(label)
