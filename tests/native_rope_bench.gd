extends SceneTree
## PixelRope (GDScript) vs the native LRDRopeSim (Rust prototype): parity, then timing.
## Run: godot --headless --path . -s res://tests/native_rope_bench.gd [-- --quick] [--perturb]
## (--perturb nudges one native rope to prove the parity check fails; exit code 1.)
##
## 1. Parity: seeded ropes (start pinned, a heavy dynamic end swinging, static colliders under
##    them) stepped through PixelRope._physics_process and LRDRopeSim.step side by side; every
##    point and old point must be bit-identical every frame. A third copy keeps the collision
##    queries in GDScript (begin_frame / set_contacts / finish_frame). Rasterization parity
##    compares LineAlgorithms.rasterize_path and the _draw_pixel_path triangle buffer cell for
##    cell, on the live ropes and on random stress paths.
## 2. Timing: ms per physics frame for N ropes, per rope-step, speedup, ropes per 2 ms budget;
##    the same for one redraw's rasterization.
## Not part of the addon. Needs addons/lrd_pixel_rope_physics/native/bin built (native/lrd_rope_sim).

const DT := 1.0 / 60.0
const BUDGET_US := 2000.0
## Properties copied from each PixelRope onto its LRDRopeSim (same names on both).
const SIM_PROPS: PackedStringArray = [
	"segment_count", "segment_length", "gravity", "damping", "iterations", "physics_substeps",
	"max_stretch_factor", "dynamic_start_anchor", "dynamic_end_anchor", "anchor_mass",
	"anchor_jitter", "anchor_gravity", "enable_collisions", "collision_mask",
	"collision_bounce", "collision_friction", "collision_radius",
]

var _fails := 0
var _space: PhysicsDirectSpaceState2D
var _quick := false


## _detect_collisions from pixel_rope.gd, run in GDScript against an LRDRopeSim's arrays.
class ScriptDetect:
	var shape := CircleShape2D.new()
	var q := PhysicsShapeQueryParameters2D.new()
	var broad_shape := RectangleShape2D.new()
	var bq := PhysicsShapeQueryParameters2D.new()
	var cp := PackedVector2Array()
	var cn := PackedVector2Array()
	var has := PackedByteArray()

	func _init() -> void:
		q.shape = shape
		bq.shape = broad_shape

	func detect(sim: Object, space: PhysicsDirectSpaceState2D) -> bool:
		var radius: float = sim.get(&"collision_radius")
		shape.radius = radius
		q.margin = radius
		q.collision_mask = sim.get(&"collision_mask")
		bq.collision_mask = q.collision_mask
		var pts: PackedVector2Array = sim.call(&"get_points")
		var old: PackedVector2Array = sim.call(&"get_old_points")
		var inv: PackedFloat32Array = sim.call(&"get_inv_masses")
		var n := pts.size()
		cp.resize(n)
		cn.resize(n)
		has.resize(n)
		has.fill(0)
		var bounds := Rect2(pts[0], Vector2.ZERO)
		var max_speed := 0.0
		for i in n:
			bounds = bounds.expand(pts[i])
			max_speed = maxf(max_speed, (pts[i] - old[i]).length_squared())
		var pad := radius * 2.0 + sqrt(max_speed) * 2.0
		bounds = bounds.grow(pad)
		broad_shape.size = bounds.size
		bq.transform = Transform2D(0.0, bounds.get_center())
		if space.intersect_shape(bq, 1).is_empty():
			return false
		var found := false
		for i in n:
			if inv[i] == 0.0:
				continue
			q.transform = Transform2D(0.0, pts[i])
			var info := space.get_rest_info(q)
			if info.is_empty():
				continue
			cp[i] = info["point"]
			cn[i] = info["normal"]
			has[i] = 1
			found = true
		sim.call(&"set_contacts", cp, cn, has)
		return found


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not ClassDB.class_exists(&"LRDRopeSim"):
		printerr("LRDRopeSim not registered: build native/lrd_rope_sim and copy the library to addons/lrd_pixel_rope_physics/native/bin")
		quit(2)
		return
	_quick = "--quick" in OS.get_cmdline_user_args()
	_space = root.get_world_2d().direct_space_state

	print("== parity (bit-exact: every point and old point, every frame)")
	await _parity_sim(16, 600 if not _quick else 200)
	_parity_raster_stress(300)

	print("== timing: physics frame (default rope: 100 segments, 20 substeps, 1 iteration)")
	print("   columns: ms per frame for all ropes | us per rope-step | speedup vs GDScript | ropes per %.0f ms" % (BUDGET_US / 1000.0))
	for colliders in [true, false]:
		for n in [1, 10, 50]:
			await _timing(n, true, colliders)
		for n in [200, 1000]:
			await _timing(n, false, colliders)

	print("PARITY_FAILS %d" % _fails)
	quit(1 if _fails > 0 else 0)


# -- scene building -------------------------------------------------------------------------

## One rope's setup. varied=false keeps PixelRope's defaults (timing); varied=true spreads the
## parameters (parity).
func _config(rng: RandomNumberGenerator, i: int, varied: bool) -> Dictionary:
	var origin := Vector2((i % 32) * 1400.0, (i / 32) * 1400.0)
	var c := {
		"start": origin,
		"end": origin + Vector2(rng.randf_range(150.0, 420.0), rng.randf_range(-80.0, 120.0)),
		"segment_count": 100,
		"segment_length": 5.0,
		"gravity": Vector2(0, 980),
		"damping": 0.98,
		"iterations": 1,
		"physics_substeps": 20,
		"max_stretch_factor": 2.0,
		"dynamic_start_anchor": false,
		"dynamic_end_anchor": true,
		"anchor_mass": rng.randf_range(1.0, 6.0),  # the swinging weight
		"anchor_jitter": 0.0,  # global randf(): not reproducible on both sides
		"anchor_gravity": Vector2.ZERO,
		"enable_collisions": true,
		"collision_mask": 1,
		"collision_bounce": 0.3,
		"collision_friction": 0.7,
		"collision_radius": 4.0,
	}
	if varied:
		c["segment_count"] = [100, 40, 150, 7][i % 4]
		c["segment_length"] = rng.randf_range(2.5, 6.0)
		c["iterations"] = rng.randi_range(1, 3)
		c["physics_substeps"] = [20, 10, 7, 32][(i / 4) % 4]
		c["damping"] = rng.randf_range(0.9, 1.0)
		c["collision_bounce"] = rng.randf()
		c["collision_friction"] = rng.randf()
		c["collision_radius"] = rng.randf_range(2.0, 8.0)
		if i % 5 == 2:
			c["anchor_gravity"] = Vector2(rng.randf_range(-200, 200), rng.randf_range(0, 1500))
		if i % 7 == 3:
			c["gravity"] = Vector2(rng.randf_range(-300, 300), rng.randf_range(400, 1500))
		if i % 6 == 1:
			c["dynamic_end_anchor"] = false  # both ends pinned: drapes over the collider
		if i % 8 == 5:
			c["dynamic_start_anchor"] = true  # free rope falling onto the floor
		var length: float = c["segment_count"] * c["segment_length"]
		var start: Vector2 = c["start"]
		if i == 9:
			c["dynamic_end_anchor"] = false
			c["end"] = start + Vector2(length * 1.7, 0)  # held taut past 80 %: STRETCHED
		elif i == 13:
			c["dynamic_end_anchor"] = false
			c["end"] = start + Vector2(length * 2.2, 0)  # BROKEN on frame 1
		else:
			c["end"] = start + (c["end"] - start).limit_length(length * 0.9)
	return c


func _add_colliders(rng: RandomNumberGenerator, c: Dictionary, bodies: Array) -> void:
	var start: Vector2 = c["start"]
	var reach: float = c["segment_count"] * c["segment_length"]
	var ball := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = rng.randf_range(25.0, 70.0)
	cs.shape = circle
	ball.add_child(cs)
	ball.position = start + Vector2(rng.randf_range(40.0, 260.0), rng.randf_range(0.35, 0.6) * reach)
	root.add_child(ball)
	bodies.append(ball)
	var floor_body := StaticBody2D.new()
	var fs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(1300.0, 40.0)
	fs.shape = rect
	floor_body.add_child(fs)
	floor_body.position = start + Vector2(150.0, reach * rng.randf_range(0.7, 0.95))
	floor_body.rotation = rng.randf_range(-0.25, 0.25)
	root.add_child(floor_body)
	bodies.append(floor_body)


func _make_gd(c: Dictionary) -> PixelRope:
	var r := PixelRope.new()
	for p in SIM_PROPS:
		r.set(p, c[p])
	r.start_position = c["start"]
	r.end_position = c["end"]
	r.show_anchor_debug = false
	root.add_child(r)
	r.set_physics_process(false)  # stepped by hand below
	return r


func _make_native(c: Dictionary) -> Object:
	var s: Object = ClassDB.instantiate(&"LRDRopeSim")
	for p in SIM_PROPS:
		s.set(p, c[p])
	s.call(&"init_rope", c["start"], c["end"])
	return s


func _settle_frames() -> void:
	# PixelRope._ready awaits a process frame before _init_rope; the colliders need a physics
	# frame to be in the space.
	for _i in 3:
		await process_frame
	await physics_frame


func _free_all(nodes: Array) -> void:
	for nd in nodes:
		if is_instance_valid(nd):
			nd.free()


# -- parity ---------------------------------------------------------------------------------

func _parity_sim(n: int, frames: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261208
	var nodes: Array = []
	var gd: Array[PixelRope] = []
	var nat: Array = []
	var nat_sq: Array = []
	var det: Array = []
	for i in n:
		var c := _config(rng, i, true)
		_add_colliders(rng, c, nodes)
		var r := _make_gd(c)
		nodes.append(r)
		gd.append(r)
		nat.append(_make_native(c))
		nat_sq.append(_make_native(c))
		det.append(ScriptDetect.new())
	await _settle_frames()
	for r in gd:
		r._init_rope()  # fresh, in case anything ran during the settle frames
	if "--perturb" in OS.get_cmdline_user_args():
		# Self-test of the checker: a 1e-4 px rest-length change on one native rope must FAIL.
		nat[3].set(&"segment_length", nat[3].get(&"segment_length") + 1e-4)

	var first_bad := {}
	var first_bad_sq := {}
	var max_err := 0.0
	var contact_frames := 0
	var raster_checks := 0
	var raster_bad := 0
	var states := {}
	for f in frames:
		# 1/120 s for a stretch, and a substep change on rope 0: exercises the velocity rescale.
		var dt := DT * 0.5 if f >= frames / 2 and f < frames / 2 + 60 else DT
		if f == frames * 3 / 4:
			gd[0].physics_substeps = 12
			nat[0].set(&"physics_substeps", 12)
			nat_sq[0].set(&"physics_substeps", 12)
		for i in n:
			var r := gd[i]
			r._physics_process(dt)
			nat[i].call(&"step", dt, _space)
			var s = nat_sq[i]
			if s.call(&"begin_frame", dt):
				var colliding: bool = s.get(&"enable_collisions") and det[i].detect(s, _space)
				s.call(&"finish_frame", colliding)
			if r._has_contact.has(1):
				contact_frames += 1
			states[r.get_state()] = true
			for pair in [[nat[i], first_bad], [nat_sq[i], first_bad_sq]]:
				var sim: Object = pair[0]
				var pts: PackedVector2Array = sim.call(&"get_points")
				var old: PackedVector2Array = sim.call(&"get_old_points")
				var same: bool = pts == r._points and old == r._old_points and sim.call(&"get_state") == r.get_state()
				if not same:
					max_err = maxf(max_err, _max_abs_diff(pts, r._points))
					if not pair[1].has(i):
						pair[1][i] = f
			if f % 25 == 0:
				var res := _raster_compare(r._points, nat[i])
				raster_checks += res.x
				raster_bad += res.y
	var ok: bool = first_bad.is_empty() and first_bad_sq.is_empty()
	if not ok:
		_fails += 1
	print("PARITY %s sim: %d ropes x %d frames (1/120 s stretch, substep change), %d rope-frames with contacts, states seen %s%s" % [
		"ok  " if ok else "FAIL", n, frames, contact_frames, states.keys(),
		"" if ok else "\n     native-queries first diff (rope: frame) %s, script-queries %s, max abs err %s px" % [first_bad, first_bad_sq, str(max_err)]])
	var rok := raster_bad == 0
	if not rok:
		_fails += 1
	print("PARITY %s raster on live ropes: %d comparisons (2 algorithms x pixel_perfect on/off x pixel_size 1/3/4, cells + triangles), %d differ" % [
		"ok  " if rok else "FAIL", raster_checks, raster_bad])
	_free_all(nodes)


func _max_abs_diff(a: PackedVector2Array, b: PackedVector2Array) -> float:
	if a.size() != b.size():
		return INF
	var m := 0.0
	for i in a.size():
		var d := (a[i] - b[i]).abs()
		m = maxf(m, maxf(d.x, d.y))
	return m


## Returns (comparisons, mismatches).
func _raster_compare(points: PackedVector2Array, sim: Object) -> Vector2i:
	var cells := PackedVector2Array()
	var checks := 0
	var bad := 0
	for algo in [LineAlgorithms.LineAlgorithmType.BRESENHAM, LineAlgorithms.LineAlgorithmType.DDA]:
		for pp in [true, false]:
			for ps in [1, 3, 4]:
				LineAlgorithms.rasterize_path(points, ps, algo, pp, cells)
				var native: PackedVector2Array = sim.call(&"rasterize_path", points, ps, algo, pp)
				checks += 1
				if native != cells:
					bad += 1
				var spacing: int = ps % 3  # 1, 0, 1
				var tris := _gd_triangles(cells, ps, spacing)
				var ntris: PackedVector2Array = sim.call(&"cells_to_triangles", cells, ps, spacing)
				checks += 1
				if ntris != tris:
					bad += 1
	return Vector2i(checks, bad)


func _parity_raster_stress(paths: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var sim: Object = ClassDB.instantiate(&"LRDRopeSim")
	var checks := 0
	var bad := 0
	for k in paths:
		var pts := PackedVector2Array()
		var p := Vector2(rng.randf_range(-5000, 5000), rng.randf_range(-5000, 5000))
		for _j in rng.randi_range(1, 120):
			var r := rng.randf()
			if r < 0.02:
				pts.append(Vector2(INF, rng.randf()))
				continue
			if r < 0.03:
				pts.append(Vector2(NAN, NAN))
				continue
			if r < 0.06:
				p += Vector2(rng.randf_range(-3.0e6, 3.0e6), rng.randf_range(-3.0e6, 3.0e6))  # runaway
			elif r < 0.5:
				p += Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))  # sub-pixel wiggle
			else:
				p += Vector2(rng.randf_range(-60, 60), rng.randf_range(-60, 60))
			pts.append(p)
		var res := _raster_compare(pts, sim)
		checks += res.x
		bad += res.y
	var ok := bad == 0
	if not ok:
		_fails += 1
	print("PARITY %s raster stress: %d random paths (NaN/inf points, runaway jumps, sub-pixel wiggle), %d comparisons, %d differ" % [
		"ok  " if ok else "FAIL", paths, checks, bad])


## The triangle-building half of PixelRope._draw_pixel_path (its draw calls need a _draw()).
func _gd_triangles(cells: PackedVector2Array, pixel_size: int, pixel_spacing: int) -> PackedVector2Array:
	var tri := PackedVector2Array()
	var ps := maxi(pixel_size, 1)
	var step := pixel_spacing + 1
	var count := ceili(float(cells.size()) / float(step))
	tri.resize(count * 6)
	var size := float(ps)
	var right := Vector2(size, 0.0)
	var down := Vector2(0.0, size)
	var k := 0
	var j := 0
	while j < cells.size():
		var a := cells[j] * size
		var b := a + right
		var c := b + down
		var d := a + down
		tri[k] = a
		tri[k + 1] = b
		tri[k + 2] = c
		tri[k + 3] = a
		tri[k + 4] = c
		tri[k + 5] = d
		k += 6
		j += step
	return tri


# -- timing ---------------------------------------------------------------------------------

func _timing(n: int, with_gd: bool, colliders: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000  # rope i is the same rope at every N
	var nodes: Array = []
	var gd: Array[PixelRope] = []
	var nat: Array = []
	var nat_sq: Array = []
	var det: Array = []
	var hosts: Array[Node2D] = []
	var anchors: Array[Node2D] = []
	for i in n:
		var c := _config(rng, i, false)
		c["enable_collisions"] = colliders
		if colliders:
			_add_colliders(rng, c, nodes)
		if with_gd:
			var r := _make_gd(c)
			nodes.append(r)
			gd.append(r)
		nat.append(_make_native(c))
		nat_sq.append(_make_native(c))
		det.append(ScriptDetect.new())
		# What a native-backed PixelRope node would still do per frame: move its dynamic end
		# anchor (a RopeAnchor with an Area2D) and queue a redraw.
		var host := Node2D.new()
		var anchor := RopeAnchor.new()
		anchor.name = "EndAnchor"
		host.add_child(anchor)
		root.add_child(host)
		nodes.append(host)
		hosts.append(host)
		anchors.append(anchor)
	await _settle_frames()
	for r in gd:
		r._init_rope()

	var warm := 20
	var frames: int = {1: 300, 10: 200, 50: 60, 200: 120, 1000: 60}[n]
	if _quick:
		frames = maxi(frames / 4, 10)
	var gd_us := 0
	var nat_us := 0
	var glue_us := 0
	var sq_us := 0
	var detect_us := 0
	var queries := 0
	for f in warm + frames:
		var timed := f >= warm
		var t := Time.get_ticks_usec()
		for r in gd:
			r._physics_process(DT)
		var t1 := Time.get_ticks_usec()
		var d_sum := 0
		var q_sum := 0
		for s in nat:
			s.step(DT, _space)
			d_sum += s.last_detect_usec
			q_sum += s.last_queries
		var t2 := Time.get_ticks_usec()
		for i in n:
			var s = nat[i]
			anchors[i].global_position = s.get_end_position()
			hosts[i].queue_redraw()
		var t3 := Time.get_ticks_usec()
		for i in n:
			var s = nat_sq[i]
			if s.begin_frame(DT):
				s.finish_frame(colliders and det[i].detect(s, _space))
		var t4 := Time.get_ticks_usec()
		if timed:
			gd_us += t1 - t
			nat_us += t2 - t1
			glue_us += t3 - t1
			sq_us += t4 - t3
			detect_us += d_sum
			queries += q_sum

	var label := "%s N=%-4d" % ["colliders   " if colliders else "no-collision", n]
	var nat_rope := float(nat_us) / frames / n
	var line := "TIMING sim %s (%d frames)" % [label, frames]
	if with_gd:
		var gd_rope := float(gd_us) / frames / n
		line += "\n   gdscript      %8.3f ms  %8.1f us/rope              fits %5d" % [
			gd_us / 1000.0 / frames, gd_rope, int(BUDGET_US / gd_rope)]
		line += "\n   native        %8.3f ms  %8.1f us/rope  %6.1fx     fits %5d   (engine queries %.1f us/rope, %.0f queries/rope)" % [
			nat_us / 1000.0 / frames, nat_rope, gd_rope / nat_rope, int(BUDGET_US / nat_rope),
			float(detect_us) / frames / n, float(queries) / frames / n]
		var glue_rope := float(glue_us) / frames / n
		line += "\n   native+glue   %8.3f ms  %8.1f us/rope  %6.1fx     fits %5d" % [
			glue_us / 1000.0 / frames, glue_rope, gd_rope / glue_rope, int(BUDGET_US / glue_rope)]
		var sq_rope := float(sq_us) / frames / n
		line += "\n   native+gdq    %8.3f ms  %8.1f us/rope  %6.1fx     fits %5d   (collision queries in GDScript)" % [
			sq_us / 1000.0 / frames, sq_rope, gd_rope / sq_rope, int(BUDGET_US / sq_rope)]
	else:
		line += "\n   native        %8.3f ms  %8.1f us/rope              fits %5d   (engine queries %.1f us/rope, %.0f queries/rope)" % [
			nat_us / 1000.0 / frames, nat_rope, int(BUDGET_US / nat_rope),
			float(detect_us) / frames / n, float(queries) / frames / n]
		var glue_rope := float(glue_us) / frames / n
		line += "\n   native+glue   %8.3f ms  %8.1f us/rope              fits %5d" % [
			glue_us / 1000.0 / frames, glue_rope, int(BUDGET_US / glue_rope)]
		var sq_rope := float(sq_us) / frames / n
		line += "\n   native+gdq    %8.3f ms  %8.1f us/rope              fits %5d   (collision queries in GDScript)" % [
			sq_us / 1000.0 / frames, sq_rope, int(BUDGET_US / sq_rope)]
	print(line)
	if colliders:
		_timing_raster(n, gd, nat)
	_free_all(nodes)


## One redraw per rope: rasterize_path + the triangle buffer (pixel_size 4, Bresenham,
## pixel_perfect: PixelRope's defaults) on the ropes' current shapes.
func _timing_raster(n: int, gd: Array[PixelRope], nat: Array) -> void:
	var reps := maxi(2000 / n, 5)
	if _quick:
		reps = maxi(reps / 4, 2)
	var cells := PackedVector2Array()
	var gd_us := 0
	var cell_count := 0
	if not gd.is_empty():
		var t := Time.get_ticks_usec()
		for _k in reps:
			for r in gd:
				LineAlgorithms.rasterize_path(r._points, 4, LineAlgorithms.LineAlgorithmType.BRESENHAM, true, cells)
				_gd_triangles(cells, 4, 0)
				cell_count += cells.size()
		gd_us = Time.get_ticks_usec() - t
	var t2 := Time.get_ticks_usec()
	var tri_count := 0
	for _k in reps:
		for s in nat:
			var tris: PackedVector2Array = s.build_triangles(4, 0, 0, true)
			tri_count += tris.size()
	var nat_us := Time.get_ticks_usec() - t2
	var nat_rope := float(nat_us) / reps / n
	var line := "TIMING raster N=%-4d (%d redraws, ~%d cells/rope)" % [n, reps, tri_count / 6 / reps / n]
	if not gd.is_empty():
		var gd_rope := float(gd_us) / reps / n
		line += "\n   gdscript      %8.3f ms  %8.1f us/rope              fits %5d" % [
			gd_us / 1000.0 / reps, gd_rope, int(BUDGET_US / gd_rope)]
		line += "\n   native        %8.3f ms  %8.1f us/rope  %6.1fx     fits %5d" % [
			nat_us / 1000.0 / reps, nat_rope, gd_rope / nat_rope, int(BUDGET_US / nat_rope)]
	else:
		line += "\n   native        %8.3f ms  %8.1f us/rope              fits %5d" % [
			nat_us / 1000.0 / reps, nat_rope, int(BUDGET_US / nat_rope)]
	print(line)
