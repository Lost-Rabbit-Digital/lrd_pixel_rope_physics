## The LRD Profiler Debugger's population report, logged from its debug menu (lines starting
## [code]POP[/code]): what each kind of instanced scene alive in the game costs, so a game that
## wants many more enemies, NPCs or props can see which to slim down first, and
## [method spawn_costs], what building one costs ([code]POP spawn[/code] lines).
##
## Every node whose [member Node.scene_file_path] is set is a copy of that scene. A row counts the
## copies alive, and per copy, the nodes under it (the scenes inside it included, which have rows
## of their own), how many of those are meshes, physics bodies, areas, ray and shape casts,
## navigation agents, animation players, audio players, timers, lights and particles, and how many
## tick: run [code]_process[/code] or [code]_physics_process[/code]. Copies far from the camera
## that still tick are counted apart. Costs per copy multiply: 2,000 copies of a 200-node machine
## is 400,000 nodes, and every one that ticks is a script call each frame.

## Columns of a row's counts, per copy. Index with these.
const NODES := 0
const MESHES := 1
const BODIES := 2
const AREAS := 3
const CASTS := 4
const AGENTS := 5
const ANIMATORS := 6
const SOUNDS := 7
const TIMERS := 8
const LIGHTS := 9
const PARTICLES := 10
const TICKING := 11
const STATS := 12

## Copies of a scene before its cost per copy is worth a hint. Enemies come in the tens long
## before they come in the hundreds, and a heavy one should be flagged then.
const HINT_COPIES := 8
## Nodes per copy that make a scene with many copies heavy.
const HEAVY_NODES := 60
## Nodes ticking per copy that are worth folding into one manager loop.
const TICKING_HINT := 3
## Metres from the camera past which a copy that ticks is counted as far.
const FAR_METRES := 150.0
## What [method spawn_costs] fits copies into: the time a frame can spare for spawning, in ms.
const SPAWN_BUDGET_MS := 2.0
## Rows in the report.
const ROWS := 20


## Every scene with a copy in [param root], as dictionaries: [code]path[/code],
## [code]copies[/code], [code]far[/code] (copies that tick further than [constant FAR_METRES] from
## [param camera], when there is one) and [code]stats[/code] (summed over copies, indexed by the
## constants above), heaviest first by nodes in all.
static func rows(root: Node, camera: Variant = null) -> Array[Dictionary]:
	var found := {}
	_walk(root, found, camera)
	return _sorted(found)


## The population report: totals for the tree under [param root], then a row per scene with at
## least two copies, heaviest first, and a hint where its cost per copy will not scale.
## [param camera] is the camera's position, if any, for counting far copies.
static func population(root: Node, camera: Variant = null) -> PackedStringArray:
	var lines := PackedStringArray()
	var found := {}
	var all := _walk(root, found, camera)
	var list := _sorted(found)
	var copies := 0
	for row: Dictionary in list:
		copies += row.copies
	lines.append("POP tree: %d nodes, %d ticking; %d copies of %d scenes; %d bodies, %d areas, %d casts, %d nav agents, %d animators, %d sounds, %d lights" % [
			all[NODES], all[TICKING], copies, list.size(), all[BODIES], all[AREAS], all[CASTS], all[AGENTS],
			all[ANIMATORS], all[SOUNDS], all[LIGHTS]])
	lines.append("POP Per copy, a scene's nodes include the scenes inside it (rows of their own). Cost per copy multiplies by the copies: fewer nodes, one manager loop instead of a _process each, and far copies asleep or simulated as data are how a population grows.")
	lines.append("POP copies  far   nodes  meshes  bodies  areas  casts  agents  anim  sound  timers  ticking  scene")
	var shown := 0
	for row: Dictionary in list:
		if row.copies < 2:
			continue
		var each := each_copy(row)
		lines.append("POP %6d %4s %7.0f %7.0f %7.1f %6.1f %6.1f %7.1f %5.1f %6.1f %7.1f %8.1f  %s%s" % [row.copies,
				str(row.far) if camera != null else "-", each[NODES], each[MESHES], each[BODIES], each[AREAS], each[CASTS],
				each[AGENTS], each[ANIMATORS], each[SOUNDS], each[TIMERS], each[TICKING], row.path.get_file(), hint(row)])
		shown += 1
		if shown >= ROWS:
			break
	return lines


## [param row]'s counts per copy.
static func each_copy(row: Dictionary) -> PackedFloat32Array:
	var each := PackedFloat32Array()
	each.resize(STATS)
	for i in STATS:
		each[i] = float(row.stats[i]) / maxi(row.copies, 1)
	return each


## What would most help [param row] scale, as [code]"  <- ..."[/code], or [code]""[/code] when it
## has too few copies to matter or nothing stands out.
static func hint(row: Dictionary) -> String:
	if row.copies < HINT_COPIES:
		return ""
	var each := each_copy(row)
	var said := PackedStringArray()
	if row.far * 2 >= row.copies and each[TICKING] > 0:
		said.append("%d far and ticking: sleep them or simulate them as data" % row.far)
	if each[NODES] >= HEAVY_NODES:
		if each[MESHES] * 2 >= each[NODES]:
			said.append("%.0f meshes each: merge them" % each[MESHES])
		else:
			said.append("%.0f nodes each: fewer nodes" % each[NODES])
	if each[TICKING] >= TICKING_HINT:
		said.append("%.0f ticking each: one manager loop" % each[TICKING])
	return "" if said.is_empty() else "  <- " + "; ".join(said)


## Times building each scene at [param paths]: [method PackedScene.instantiate] alone, the
## fastest of [param repeats] tries, freed straight away. The copies never enter the tree, so
## their [code]_ready[/code] and [code]add_child[/code] (often as dear again) aren't in it. Says
## how many fit in [constant SPAWN_BUDGET_MS] a frame.
static func spawn_costs(paths: PackedStringArray, repeats := 3) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("POP spawn: instantiate() alone, fastest of %d, not counting add_child and _ready; spawning more than fit in %.0f ms a frame hitches unless queued over frames or pooled" % [repeats, SPAWN_BUDGET_MS])
	for path in paths:
		var scene := ResourceLoader.load(path) as PackedScene
		if scene == null:
			continue
		var best := INF
		var nodes := 0
		for i in maxi(repeats, 1):
			var started := Time.get_ticks_usec()
			var copy := scene.instantiate()
			var took := (Time.get_ticks_usec() - started) / 1000.0
			if copy == null:
				break
			nodes = _count(copy)
			copy.free()
			best = minf(best, took)
		if best == INF:
			continue
		lines.append("POP spawn %7.2f ms  %5d nodes  %4d a frame in %.0f ms  %s" % [best, nodes,
				floori(SPAWN_BUDGET_MS / maxf(best, 0.001)), SPAWN_BUDGET_MS, path.get_file()])
	return lines


## Adds the copies under [param node] to [param found] and gives [param node]'s counts, its own
## and everything under it.
static func _walk(node: Node, found: Dictionary, camera: Variant) -> PackedInt32Array:
	var stats := _own(node)
	for child in node.get_children(true):
		var under := _walk(child, found, camera)
		for i in STATS:
			stats[i] += under[i]
	var path := node.get_scene_file_path()  # Not the property: that asks the script's _get().
	if path != "":
		if not found.has(path):
			var zero := PackedInt32Array()
			zero.resize(STATS)
			found[path] = {path = path, copies = 0, far = 0, stats = zero}
		var row: Dictionary = found[path]
		row.copies += 1
		for i in STATS:
			row.stats[i] += stats[i]
		if camera is Vector3 and stats[TICKING] > 0 and node is Node3D and (node as Node3D).is_inside_tree() \
				and (node as Node3D).global_position.distance_to(camera) > FAR_METRES:
			row.far += 1
	return stats


## [param found]'s rows, heaviest first by nodes in all.
static func _sorted(found: Dictionary) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for path: String in found:
		list.append(found[path])
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.stats[NODES] > b.stats[NODES] if a.stats[NODES] != b.stats[NODES] else a.path < b.path)
	return list


## [param node]'s own counts.
static func _own(node: Node) -> PackedInt32Array:
	var stats := PackedInt32Array()
	stats.resize(STATS)
	stats[NODES] = 1
	if node is MeshInstance3D or node is MeshInstance2D:
		stats[MESHES] = 1
	elif node is Area3D or node is Area2D:
		stats[AREAS] = 1
	elif node is CollisionObject3D or node is CollisionObject2D:
		stats[BODIES] = 1
	elif node is RayCast3D or node is ShapeCast3D or node is RayCast2D or node is ShapeCast2D:
		stats[CASTS] = 1
	elif node is NavigationAgent3D or node is NavigationAgent2D:
		stats[AGENTS] = 1
	elif node is AnimationMixer or node is AnimatedSprite2D or node is AnimatedSprite3D:
		stats[ANIMATORS] = 1
	elif node is AudioStreamPlayer3D or node is AudioStreamPlayer2D or node is AudioStreamPlayer:
		stats[SOUNDS] = 1
	elif node is Timer:
		stats[TIMERS] = 1
	elif node is Light3D or node is Light2D:
		stats[LIGHTS] = 1
	elif node is GPUParticles3D or node is CPUParticles3D or node is GPUParticles2D or node is CPUParticles2D:
		stats[PARTICLES] = 1
	if node.is_processing() or node.is_physics_processing():
		stats[TICKING] = 1
	return stats


## Nodes in the tree under [param node], itself included.
static func _count(node: Node) -> int:
	var nodes := 1
	for child in node.get_children(true):
		nodes += _count(child)
	return nodes
