## Unit tests for the 3.2 features: tethers, sleeping, attachments (two-way coupling), the
## public point API, state signals, render modes and the editor preview.
extends GdUnitTestSuite

const DT := 1.0 / 60.0


func _make_rope(segments: int = 10, seg_len: float = 10.0) -> PixelRope:
	var rope := PixelRope.new()
	rope.segment_count = segments
	rope.segment_length = seg_len
	rope.enable_collisions = false
	rope.start_position = Vector2(0, 0)
	rope.end_position = Vector2(segments * seg_len, 0)
	add_child(auto_free(rope))
	rope.set_physics_process(false)
	rope._init_rope()
	rope._initialized = true
	return rope


func _step(rope: PixelRope, frames: int, delta: float = DT) -> void:
	for _i in frames:
		rope._physics_process(delta)


func test_rope_length_sets_segment_length() -> void:
	var rope := _make_rope(10, 10.0)
	assert_float(rope.rope_length).is_equal_approx(100.0, 0.001)
	rope.rope_length = 250.0
	assert_float(rope.segment_length).is_equal_approx(25.0, 0.001)


func test_long_range_tethers_stop_a_loaded_rope_stretching() -> void:
	# A heavy free end on a soft rope (few substeps) sags well past its length without tethers.
	var soft := _make_rope(40, 5.0)
	soft.physics_substeps = 2
	soft.anchor_mass = 10.0
	_step(soft, 180)
	var tethered := _make_rope(40, 5.0)
	tethered.physics_substeps = 2
	tethered.anchor_mass = 10.0
	tethered.long_range_tethers = true
	_step(tethered, 180)
	assert_float(soft.get_stretch_ratio()).is_greater(1.05)
	assert_float(tethered.get_point(40).distance_to(tethered.get_point(0))).is_less_equal(200.01)


func test_rope_sleeps_when_settled_and_wakes_when_anchor_moves() -> void:
	var rope := _make_rope(10, 10.0)
	rope.long_range_tethers = true
	rope.sleep_velocity = 5.0
	var events: Array[bool] = []
	rope.sleeping_changed.connect(func(sleeping: bool) -> void: events.append(sleeping))
	_step(rope, 900)
	assert_bool(rope.is_sleeping()).is_true()
	assert_array(events).is_equal([true])
	var frozen := rope.get_points()
	_step(rope, 10)
	assert_bool(rope.is_sleeping()).is_true()
	assert_vector(rope.get_point(10)).is_equal(frozen[10])

	rope._start_anchor.global_position += Vector2(40, 0)
	_step(rope, 1)
	assert_bool(rope.is_sleeping()).is_false()
	assert_array(events).is_equal([true, false])
	assert_vector(rope.get_point(0)).is_equal_approx(rope._start_anchor.global_position, Vector2(0.01, 0.01))


func test_sleeping_is_off_by_default() -> void:
	var rope := _make_rope(10, 10.0)
	rope.long_range_tethers = true
	_step(rope, 900)
	assert_bool(rope.is_sleeping()).is_false()


func test_add_point_velocity_wakes_and_moves_the_point() -> void:
	var rope := _make_rope(10, 10.0)
	rope.long_range_tethers = true
	rope.sleep_velocity = 5.0
	_step(rope, 900)
	assert_bool(rope.is_sleeping()).is_true()
	var before := rope.get_point(10)
	rope.add_point_velocity(10, Vector2(600, 0))
	assert_bool(rope.is_sleeping()).is_false()
	_step(rope, 2)
	assert_float(rope.get_point(10).x - before.x).is_greater(5.0)


func test_point_api() -> void:
	var rope := _make_rope(10, 10.0)
	assert_int(rope.get_point_count()).is_equal(11)
	assert_int(rope.get_closest_point_index(Vector2(52, 3))).is_equal(5)
	var copy := rope.get_points()
	copy[3] = Vector2(999, 999)
	assert_vector(rope.get_point(3)).is_not_equal(Vector2(999, 999))
	assert_float(rope.get_stretch_ratio()).is_equal_approx(1.0, 0.001)


func test_state_changed_is_emitted() -> void:
	var rope := _make_rope(10, 10.0)
	var states: Array[int] = []
	rope.state_changed.connect(func(s: PixelRope.RopeState) -> void: states.append(s))
	rope.break_rope()
	rope.break_rope()
	rope.reset_rope()
	# Only changes are reported: one BROKEN for two break_rope() calls, then NORMAL.
	assert_array(states).is_equal([PixelRope.RopeState.BROKEN, PixelRope.RopeState.NORMAL])


func test_end_follows_a_plain_node_attachment() -> void:
	var rope := _make_rope(10, 10.0)
	var target := Node2D.new()
	add_child(auto_free(target))
	target.global_position = Vector2(60, 40)
	rope.end_attachment = target
	rope.end_attachment_offset = Vector2(5, 0)
	_step(rope, 3)
	assert_vector(rope.get_point(10)).is_equal_approx(Vector2(65, 40), Vector2(0.01, 0.01))
	assert_vector(rope._end_anchor.global_position).is_equal_approx(Vector2(65, 40), Vector2(0.01, 0.01))
	# Attached ends can't be grabbed away from their node.
	rope._try_grab(Vector2(65, 40))
	assert_int(rope._grabbed_index).is_not_equal(10)


func test_character_body_is_held_within_rope_length() -> void:
	var rope := _make_rope(10, 10.0)
	var character := CharacterBody2D.new()
	add_child(auto_free(character))
	character.global_position = Vector2(0, 300)
	character.velocity = Vector2(0, 500)
	rope.end_attachment = character
	_step(rope, 1)
	assert_float(character.global_position.distance_to(rope.get_point(0))).is_less_equal(100.01)
	# Outward (downward) velocity is removed, so it swings instead of pulling away.
	assert_float(character.velocity.y).is_less_equal(0.001)


func test_rigid_body_hangs_on_the_rope() -> void:
	# Real physics: the rope runs on its own physics tick, the body falls under gravity and must
	# be caught at the rope's length (100 px) below the pinned start instead of free-falling.
	var body := RigidBody2D.new()
	body.mass = 2.0
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(16, 16)
	shape.shape = rect
	body.add_child(shape)
	add_child(auto_free(body))
	body.global_position = Vector2(60, 0)

	var rope := PixelRope.new()
	rope.segment_count = 20
	rope.segment_length = 5.0
	rope.enable_collisions = false
	rope.start_position = Vector2.ZERO
	rope.end_position = Vector2(60, 0)
	rope.end_attachment = body
	add_child(auto_free(rope))

	for _i in 150:
		await get_tree().physics_frame
	var dist := body.global_position.distance_to(rope.get_point(0))
	assert_float(dist).is_less(110.0)
	assert_float(dist).is_greater(80.0)
	# It has swung down under the anchor rather than staying out to the side.
	assert_float(body.global_position.y).is_greater(60.0)


func test_rigid_body_is_not_pulled_when_coupling_is_off() -> void:
	var body := RigidBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = CircleShape2D.new()
	body.add_child(shape)
	add_child(auto_free(body))
	body.global_position = Vector2(60, 0)

	var rope := PixelRope.new()
	rope.segment_count = 20
	rope.segment_length = 5.0
	rope.enable_collisions = false
	rope.end_position = Vector2(60, 0)
	rope.end_attachment = body
	rope.pull_attached_bodies = false
	rope.max_stretch_factor = 100.0
	add_child(auto_free(rope))

	for _i in 60:
		await get_tree().physics_frame
	# Free fall for about a second: far below the rope's 100 px reach.
	assert_float(body.global_position.y).is_greater(300.0)
	# The rope end still follows the body (one physics step behind it at most).
	assert_float(rope.get_point(20).distance_to(body.global_position)).is_less(25.0)


func test_render_modes_draw_without_errors() -> void:
	var rope := _make_rope(10, 10.0)
	var image := Image.create(8, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	rope.rope_texture = ImageTexture.create_from_image(image)
	for mode in [PixelRope.RenderMode.LINE, PixelRope.RenderMode.SEGMENT_SPRITES, PixelRope.RenderMode.PIXEL]:
		rope.render_mode = mode
		_step(rope, 2)
		await get_tree().process_frame
	assert_int(rope.texture_repeat).is_equal(CanvasItem.TEXTURE_REPEAT_ENABLED)


func test_editor_preview_sags_without_moving_anchors() -> void:
	var rope := PixelRope.new()
	rope.segment_count = 20
	rope.segment_length = 10.0
	rope.dynamic_end_anchor = false
	rope.start_position = Vector2(0, 0)
	rope.end_position = Vector2(100, 0)
	add_child(auto_free(rope))
	rope.set_physics_process(false)
	rope._editor_mode = true
	for _i in 120:
		rope._editor_preview_step(DT)
	assert_int(rope.get_point_count()).is_equal(21)
	# 200 px of rope between anchors 100 px apart hangs well below them.
	assert_float(rope.get_point(10).y).is_greater(40.0)
	assert_vector(rope._end_anchor.position).is_equal(Vector2(100, 0))
	assert_vector(rope.get_point(20)).is_equal_approx(rope._end_anchor.global_position, Vector2(0.01, 0.01))


func test_rope_far_from_origin_still_comes_to_rest() -> void:
	# Damping used to be applied per substep, where 1500+ px from the origin the cut was below
	# float precision and ropes kept swinging (about 30 px) forever. It is now applied once per
	# frame, which is 20x more robust.
	var rope := PixelRope.new()
	rope.segment_count = 50
	rope.segment_length = 5.0
	rope.enable_collisions = false
	rope.position = Vector2(2000, 0)
	rope.start_position = Vector2.ZERO
	rope.end_position = Vector2(175, 0)
	rope.long_range_tethers = true
	rope.sleep_velocity = 5.0
	add_child(auto_free(rope))
	rope.set_physics_process(false)
	rope._init_rope()
	rope._initialized = true
	_step(rope, 1500)
	assert_bool(rope.is_sleeping()).is_true()
	# Hanging straight down from the pinned start.
	assert_float(absf(rope.get_point(50).x - rope.get_point(0).x)).is_less(10.0)
