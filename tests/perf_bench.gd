extends SceneTree
## Many-ropes timing bench for PixelRope (GDScript only, no native code).
## Run: godot --headless --path . -s res://tests/perf_bench.gd [-- --ropes=100 --segments=50 --no-collisions]
##
## Builds N ropes of S segments (start pinned, end free, half of them resting on a floor so the
## narrow-phase collision path runs), then reports ms per physics frame for:
## 1. the simulation (_physics_process) with default settings,
## 2. the same after the ropes settle with long_range_tethers and sleep_velocity = 5 (sleeping ropes),
## 3. all ropes awake with physics_substeps = 8 (the stress-test example settings),
## 4. one redraw's rasterization (LineAlgorithms.rasterize_path) for all ropes.
## Not part of the addon.

const DT := 1.0 / 60.0

var _collide := true


func _initialize() -> void:
	var ropes_n := 100
	var segs := 50
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ropes="):
			ropes_n = int(arg.get_slice("=", 1))
		elif arg.begins_with("--segments="):
			segs = int(arg.get_slice("=", 1))
		elif arg == "--no-collisions":
			_collide = false
	_run.call_deferred(ropes_n, segs)


func _run(ropes_n: int, segs: int) -> void:
	var root_node := Node2D.new()
	root.add_child(root_node)

	var floor_body := StaticBody2D.new()
	var floor_shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(100000, 40)
	floor_shape.shape = rect
	floor_body.add_child(floor_shape)
	floor_body.position = Vector2(0, 200)
	root_node.add_child(floor_body)
	await physics_frame
	await physics_frame

	var ropes: Array[PixelRope] = []
	for i in ropes_n:
		var rope := PixelRope.new()
		rope.segment_count = segs
		rope.segment_length = 5.0
		rope.enable_collisions = _collide
		# Even ropes hang over the floor and touch it; odd ropes hang in open air.
		var x := float(i) * 30.0
		rope.position = Vector2(x, 0.0 if i % 2 == 0 else -1000.0)
		rope.start_position = Vector2.ZERO
		rope.end_position = Vector2(segs * 5.0 * 0.7, 0)
		root_node.add_child(rope)
		rope.set_physics_process(false)
		rope._init_rope()
		rope._initialized = true
		rope._init_collisions()
		ropes.append(rope)

	# Warm up, then time.
	_step_all(ropes, 30)
	var frames := 120
	var sim_ms := _time(ropes, frames)
	print("PixelRope perf: %d ropes x %d segments, %d substeps, collisions %s" % [ropes_n, segs, ropes[0].physics_substeps, "on" if _collide else "off"])
	print("  simulation, awake:     %.2f ms/frame (%.1f us/rope)" % [sim_ms, sim_ms * 1000.0 / ropes_n])

	for rope in ropes:
		rope.sleep_velocity = 5.0
		rope.long_range_tethers = true
	_step_all(ropes, 1200)
	var asleep := 0
	for rope in ropes:
		if rope.is_sleeping():
			asleep += 1
	var sleep_ms := _time(ropes, frames)
	print("  simulation, settled, long_range_tethers + sleep_velocity=5: %.2f ms/frame (%d/%d asleep)" % [sleep_ms, asleep, ropes_n])

	# Crowd settings: 8 substeps, sleeping off so every rope stays awake.
	for rope in ropes:
		rope.sleep_velocity = 0.0
		rope.physics_substeps = 8
		rope.wake_up()
	_step_all(ropes, 10)
	var crowd_ms := _time(ropes, frames)
	print("  simulation, awake, physics_substeps=8 + tethers: %.2f ms/frame" % crowd_ms)

	var cells := PackedVector2Array()
	var t0 := Time.get_ticks_usec()
	for _f in 30:
		for rope in ropes:
			LineAlgorithms.rasterize_path(rope._points, 4, LineAlgorithms.LineAlgorithmType.BRESENHAM, true, cells)
	var raster_ms := float(Time.get_ticks_usec() - t0) / 30.0 / 1000.0
	print("  rasterization (pixel mode): %.2f ms/redraw" % raster_ms)
	quit(0)


func _step_all(ropes: Array[PixelRope], frames: int) -> void:
	for _f in frames:
		for rope in ropes:
			rope._physics_process(DT)


func _time(ropes: Array[PixelRope], frames: int) -> float:
	var t0 := Time.get_ticks_usec()
	_step_all(ropes, frames)
	return float(Time.get_ticks_usec() - t0) / float(frames) / 1000.0
