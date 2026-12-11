@tool
@icon("res://addons/lrd_pixel_rope_physics/icons/Curve2D.svg")
class_name PixelRope
extends Node2D
## A pixel-perfect rope between two [code]RopeAnchor[/code] children, [code]StartAnchor[/code]
## and [code]EndAnchor[/code], which it makes if they're missing.
##
## The rope is simulated with Verlet integration and position-based length constraints.
## Each physics frame it finds collision contacts once (a single broad query skips the rest
## while the rope is in open air), then runs [member physics_substeps] small substeps:
## [br]1. Moves each point by its implicit velocity ([code]position - old_position[/code]),
## damped, plus gravity.
## [br]2. Pulls neighbouring points back to [member segment_length] apart,
## [member iterations] times, alternating sweep direction.
## [br]3. Pushes points out of the contacts found on [member collision_mask].
## [br]Many substeps with one pass each is stiffer than a few substeps with many passes, at the
## same cost (Macklin et al. 2019, "Small Steps in Physics Simulation").
## [br]It's drawn as one continuous pixel path on a world-aligned grid, in a single draw call,
## or as a smooth (optionally textured) line or one sprite per segment, see [member render_mode].
## [br]Either end can be attached to any [Node2D] ([member start_attachment],
## [member end_attachment]). A [RigidBody2D] is pulled by the rope (two-way coupling) and a
## [CharacterBody2D] is held within the rope's length, so it can swing on it.

## Emitted when the rope stretches past [member max_stretch_factor] or [method break_rope] is
## called.
signal rope_broken
## Emitted when the player grabs the rope at point [param segment_index].
signal rope_grabbed(segment_index: int)
## Emitted when the player lets go of a grabbed point.
signal rope_released
## Emitted when [method get_state] changes, e.g. from [code]NORMAL[/code] to
## [code]STRETCHED[/code] once the rope passes 80% of [member max_stretch_factor].
signal state_changed(new_state: RopeState)
## Emitted when the rope falls asleep or wakes up (see [member sleep_velocity]).
signal sleeping_changed(sleeping: bool)

enum RopeState { NORMAL, STRETCHED, BROKEN }

const MIN_SEGMENT_LENGTH := 0.01
enum GrabMode { NONE, ANCHORS_ONLY, ANY_POINT }
## How the rope is drawn.
enum RenderMode {
	PIXEL, ## Pixel-perfect path on a world-aligned grid (Bresenham or DDA).
	LINE, ## Smooth strip [member line_width] wide; tiles [member rope_texture] along its length if set.
	SEGMENT_SPRITES, ## [member rope_texture] once per segment, rotated to it (chains, beads, links).
}

## Frames a rope must stay below [member sleep_velocity] before it falls asleep.
const SLEEP_FRAMES := 30
## Metadata key on coupled rigid bodies: [frame, ropes this frame, ropes last frame].
const COUPLING_META := &"_pixel_rope_couplings"

# --- Rope Properties ---
@export_group("Rope Properties")
## Number of segments. Changing it at runtime resamples the current rope shape, so it can be
## animated (e.g. a winch) without the rope snapping straight.
@export var segment_count: int = 100:
	set(v):
		v = maxi(v, 1)
		if v == segment_count:
			return
		segment_count = v
		if _initialized: _resample_rope(v)
		wake_up()
		if Engine.is_editor_hint(): queue_redraw()

## Rest length of one segment in pixels. Can be animated at runtime to reel the rope in or out
## (see also [member rope_length]).
@export var segment_length: float = 5.0:
	set(v):
		segment_length = maxf(v, MIN_SEGMENT_LENGTH)
		wake_up()
		if Engine.is_editor_hint(): queue_redraw()

## Total rest length in pixels ([code]segment_count * segment_length[/code]). Setting it changes
## [member segment_length], so a winch can reel the rope in or out smoothly at runtime.
var rope_length: float:
	get:
		return segment_length * float(segment_count)
	set(v):
		segment_length = v / float(segment_count)

@export var rope_color: Color = Color(0.8, 0.6, 0.2):
	set(v):
		rope_color = v
		if Engine.is_editor_hint(): queue_redraw()

# --- Pixelation ---
@export_group("Pixelation Properties")
@export var pixel_size: int = 4:
	set(v):
		pixel_size = v
		if Engine.is_editor_hint(): queue_redraw()

@export var pixel_spacing: int = 0:
	set(v):
		pixel_spacing = v
		if Engine.is_editor_hint(): queue_redraw()

@export var line_algorithm: LineAlgorithms.LineAlgorithmType = LineAlgorithms.LineAlgorithmType.BRESENHAM:
	set(v):
		line_algorithm = v
		if Engine.is_editor_hint(): queue_redraw()

## Remove L-shaped corner pixels for a clean 1-pixel stroke.
@export var pixel_perfect: bool = true:
	set(v):
		pixel_perfect = v
		if Engine.is_editor_hint(): queue_redraw()

# --- Rendering ---
@export_group("Rendering")
## [code]PIXEL[/code] (default) draws the pixel path configured above. [code]LINE[/code] draws a
## smooth strip, textured if [member rope_texture] is set. [code]SEGMENT_SPRITES[/code] draws
## [member rope_texture] once per segment (falls back to [code]LINE[/code] without a texture).
@export var render_mode: RenderMode = RenderMode.PIXEL:
	set(v):
		render_mode = v
		_update_texture_repeat()
		queue_redraw()

## Thickness in pixels of the [code]LINE[/code] strip and of each segment sprite.
@export_range(0.5, 64.0, 0.5, "or_greater") var line_width: float = 4.0:
	set(v):
		line_width = maxf(v, 0.1)
		queue_redraw()

## Texture for [code]LINE[/code] (repeated along the rope, keeping its aspect ratio at
## [member line_width]) and [code]SEGMENT_SPRITES[/code] (stretched over each segment, x along
## the rope). In [code]LINE[/code] mode the rope turns on [member CanvasItem.texture_repeat] if
## it was left at "Parent Node".
@export var rope_texture: Texture2D:
	set(v):
		rope_texture = v
		_update_texture_repeat()
		queue_redraw()

## Tint for [member rope_texture]. Untextured lines use [member rope_color].
@export var texture_modulate: Color = Color.WHITE:
	set(v):
		texture_modulate = v
		queue_redraw()

# --- Physics ---
@export_group("Physics Properties")
@export var gravity: Vector2 = Vector2(0, 980):
	set(v):
		gravity = v
		wake_up()
## Fraction of velocity kept every 1/60 s. Independent of frame rate and substeps.
@export_range(0.0, 1.0) var damping: float = 0.98
## Constraint passes per substep. Prefer raising physics_substeps instead.
@export_range(1, 50) var iterations: int = 1
## Substeps per physics frame. More substeps = stiffer, more stable rope.
@export_range(1, 64) var physics_substeps: int = 20:
	set(v):
		physics_substeps = maxi(v, 1)
@export var max_stretch_factor: float = 2.0
## Long-range tethers: every substep, each point is kept within its along-the-rope distance of
## each pinned end. Long or heavily loaded ropes then stop stretching, without raising
## [member physics_substeps]. Costs about one extra constraint pass. Ropes pinned at both ends
## can still be stretched (and broken) by moving the ends apart.
@export var long_range_tethers: bool = false:
	set(v):
		long_range_tethers = v
		wake_up()
## Ropes whose points all move slower than this (pixels per second, averaged over
## [constant SLEEP_FRAMES] frames) fall asleep: they stop simulating and redrawing until a pinned end or attachment
## moves, the rope is grabbed, or [method wake_up] is called. 0 disables sleeping. A body
## pushing into a sleeping rope does not wake it. Use it for scenes with many resting ropes.
@export_range(0.0, 100.0, 0.1, "or_greater") var sleep_velocity: float = 0.0:
	set(v):
		sleep_velocity = maxf(v, 0.0)
		wake_up()

# --- Attachments ---
@export_group("Attachments")
## Node the start of the rope is tied to (overrides [member dynamic_start_anchor]). The rope end
## follows [member start_attachment_offset] in the node's local space. See
## [member pull_attached_bodies] for how the rope acts back on bodies.
@export var start_attachment: Node2D:
	set(v):
		start_attachment = v
		wake_up()
## Attachment point in [member start_attachment]'s local space.
@export var start_attachment_offset: Vector2 = Vector2.ZERO
## Node the end of the rope is tied to (overrides [member dynamic_end_anchor]).
@export var end_attachment: Node2D:
	set(v):
		end_attachment = v
		wake_up()
## Attachment point in [member end_attachment]'s local space.
@export var end_attachment_offset: Vector2 = Vector2.ZERO
## Two-way coupling. A [RigidBody2D] attachment (not frozen) gets impulses at the attachment
## point, so it hangs, swings and spins on the rope and the rope can't stretch past its length.
## A [CharacterBody2D] attachment is kept within [member rope_length] of the other end while
## that end is fixed, and loses its outward velocity, so it swings like a pendulum. Off: the
## rope just follows attached nodes.
@export var pull_attached_bodies: bool = true
## Mass of one rope point in the same units as [member RigidBody2D.mass]. Lighter ropes disturb
## attached rigid bodies less.
@export_range(0.001, 10.0, 0.001, "or_greater") var segment_mass: float = 0.05
## Fraction of a rigid body's position error past the rope's length that is corrected per frame
## (Baumgarte factor). Higher holds the body tighter, too high makes it jitter.
@export_range(0.0, 1.0) var attachment_stiffness: float = 0.2

# --- Anchors ---
@export_group("Anchor Properties")
@export var start_position: Vector2 = Vector2(-100, 0):
	set(v):
		start_position = v
		if _start_anchor: _start_anchor.position = v
		if Engine.is_editor_hint(): queue_redraw()

@export var end_position: Vector2 = Vector2(100, 0):
	set(v):
		end_position = v
		if _end_anchor: _end_anchor.position = v
		if Engine.is_editor_hint(): queue_redraw()

@export var anchor_radius: float = 8.0:
	set(v):
		anchor_radius = v
		_sync_anchor_properties()

@export var anchor_debug_color: Color = Color(0.0, 0.698, 0.885, 0.5):
	set(v):
		anchor_debug_color = v
		_sync_anchor_properties()

@export var show_anchor_debug: bool = true:
	set(v):
		show_anchor_debug = v
		_sync_anchor_properties()

# --- Dynamic Anchors ---
@export_group("Dynamic Anchors")
@export var dynamic_start_anchor: bool = false:
	set(v):
		dynamic_start_anchor = v
		if _locked.size() > 0: _locked[0] = 0 if v else 1

@export var dynamic_end_anchor: bool = true:
	set(v):
		dynamic_end_anchor = v
		if _locked.size() > segment_count: _locked[segment_count] = 0 if v else 1

@export_range(0.1, 10.0) var anchor_mass: float = 1.0
@export var anchor_jitter: float = 0.0
@export var anchor_gravity: Vector2 = Vector2.ZERO

# --- Collision ---
@export_group("Collision Properties")
@export var enable_collisions: bool = true
@export_flags_2d_physics var collision_mask: int = 1
@export_range(0.0, 1.0) var collision_bounce: float = 0.3
@export_range(0.0, 1.0) var collision_friction: float = 0.7
@export_range(1.0, 20.0) var collision_radius: float = 4.0
@export var show_collision_debug: bool = false:
	set(v):
		show_collision_debug = v
		queue_redraw()

# --- Interaction ---
@export_group("Interaction Properties")
@export var interaction_mode: GrabMode = GrabMode.ANY_POINT
@export_range(5.0, 50.0) var interaction_width: float = 20.0
@export_range(0.1, 1.0) var grab_strength: float = 0.8
@export var end_anchor_draggable: bool = true

# --- Editor ---
@export_group("Editor")
## Simulates the rope in the 2D editor viewport so you see how it sags and hangs while placing
## it (no collisions, attachments stay put). Off: a straight line between the anchors.
@export var editor_preview: bool = true:
	set(v):
		editor_preview = v
		if Engine.is_editor_hint():
			_points.clear()
			queue_redraw()

# --- Internal State ---
# Struct-of-Arrays for better cache performance and simpler code.
# Instead of Array[Dictionary], we use parallel arrays.
var _points: PackedVector2Array = PackedVector2Array()
var _old_points: PackedVector2Array = PackedVector2Array()
var _locked: PackedByteArray = PackedByteArray()
var _masses: PackedFloat32Array = PackedFloat32Array()
## 1/mass, or 0 for points that must not move (locked or grabbed).
var _inv_masses: PackedFloat32Array = PackedFloat32Array()
var _sweep_forward: bool = true
## Substep length used last frame; velocities are rescaled when it changes.
var _prev_sub_delta: float = 0.0

var _start_anchor: Node2D
var _end_anchor: Node2D
var _state: RopeState = RopeState.NORMAL
var _initialized: bool = false

# Collision
var _space_state: PhysicsDirectSpaceState2D
var _collision_shape: CircleShape2D
var _collision_query: PhysicsShapeQueryParameters2D
var _broad_shape: RectangleShape2D
var _broad_query: PhysicsShapeQueryParameters2D
# Contact planes found once per frame and reused by every substep.
var _contact_points: PackedVector2Array = PackedVector2Array()
var _contact_normals: PackedVector2Array = PackedVector2Array()
var _has_contact: PackedByteArray = PackedByteArray()

# Rendering buffers, reused every frame to avoid allocations
var _cells: PackedVector2Array = PackedVector2Array()
var _tri_points: PackedVector2Array = PackedVector2Array()
var _line_buffer: PackedVector2Array = PackedVector2Array()

# Interaction
var _is_dragging: bool = false
var _grabbed_index: int = -1
var _grab_offset: Vector2 = Vector2.ZERO

# Editor
var _editor_mode: bool = false

# Sleeping
var _sleeping: bool = false
var _still_frames: int = 0
## Point positions at the start of the current sleep-test window.
var _sleep_ref: PackedVector2Array = PackedVector2Array()

# Attachments, per end (0 = start, 1 = end): node this frame, world attachment point, and
# for coupled rigid bodies the body's velocity at that point.
var _att_nodes: Array[Node2D] = [null, null]
var _att_points: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
var _att_velocities: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
var _att_errors: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
var _att_coupled: PackedByteArray = PackedByteArray([0, 0])
var _any_coupled: bool = false


func _ready() -> void:
	_editor_mode = Engine.is_editor_hint()
	_ensure_anchors()
	_update_texture_repeat()

	if _editor_mode:
		set_notify_transform(true)
		queue_redraw()
		return

	await get_tree().process_frame
	_init_rope()
	_initialized = true

	if enable_collisions:
		_init_collisions.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE and _start_anchor and _end_anchor:
		start_position = _start_anchor.position
		end_position = _end_anchor.position
	elif what == NOTIFICATION_TRANSFORM_CHANGED and _editor_mode:
		queue_redraw()


# ==========================================================================
# Rope Initialization
# ==========================================================================

func _init_rope() -> void:
	var count := segment_count + 1
	_points.resize(count)
	_old_points.resize(count)
	_locked.resize(count)
	_masses.resize(count)
	_inv_masses.resize(count)
	_contact_points.resize(count)
	_contact_normals.resize(count)
	_has_contact.resize(count)
	_has_contact.fill(0)

	var start_pos := _start_anchor.global_position
	var end_pos := _end_anchor.global_position
	var step := (end_pos - start_pos) / float(segment_count)

	for i in count:
		var pos := start_pos + step * float(i)
		_points[i] = pos
		_old_points[i] = pos
		_masses[i] = anchor_mass if (i == 0 or i == segment_count) else 1.0

		if i == 0:
			_locked[i] = 0 if dynamic_start_anchor else 1
		elif i == segment_count:
			_locked[i] = 0 if dynamic_end_anchor else 1
		else:
			_locked[i] = 0

	_state = RopeState.NORMAL
	_prev_sub_delta = 0.0
	_still_frames = 0
	_set_sleeping(false)


## Rebuilds the point arrays for [param new_segments] segments by resampling the current
## shape (positions and velocities), so changing [member segment_count] mid-simulation keeps
## the rope where it is instead of indexing past the end of the old arrays.
func _resample_rope(new_segments: int) -> void:
	var old_count := _points.size()
	if old_count < 2:
		_init_rope()
		return

	var src := _points.duplicate()
	var src_old := _old_points.duplicate()
	var count := new_segments + 1
	_points.resize(count)
	_old_points.resize(count)
	_locked.resize(count)
	_masses.resize(count)
	_inv_masses.resize(count)
	_contact_points.resize(count)
	_contact_normals.resize(count)
	_has_contact.resize(count)
	_has_contact.fill(0)

	var ratio := float(old_count - 1) / float(new_segments)
	for i in count:
		var t := float(i) * ratio
		var a := mini(int(t), old_count - 2)
		var f := t - float(a)
		_points[i] = src[a].lerp(src[a + 1], f)
		_old_points[i] = src_old[a].lerp(src_old[a + 1], f)
		_masses[i] = anchor_mass if (i == 0 or i == new_segments) else 1.0
		if i == 0:
			_locked[i] = 0 if dynamic_start_anchor else 1
		elif i == new_segments:
			_locked[i] = 0 if dynamic_end_anchor else 1
		else:
			_locked[i] = 0
	if _grabbed_index >= count:
		_release_grab()


func _init_collisions() -> void:
	if _editor_mode or not enable_collisions:
		return

	_collision_shape = CircleShape2D.new()
	_collision_shape.radius = collision_radius

	_collision_query = PhysicsShapeQueryParameters2D.new()
	_collision_query.collision_mask = collision_mask
	# Wide margin so contacts the point reaches later this frame are found too.
	_collision_query.margin = collision_radius
	_collision_query.shape = _collision_shape

	_broad_shape = RectangleShape2D.new()
	_broad_query = PhysicsShapeQueryParameters2D.new()
	_broad_query.collision_mask = collision_mask
	_broad_query.shape = _broad_shape

	var world := get_world_2d()
	if world:
		_space_state = world.direct_space_state


# ==========================================================================
# Anchor Management
# ==========================================================================

func _ensure_anchors() -> void:
	_start_anchor = _get_or_create_anchor("StartAnchor", start_position)
	_end_anchor = _get_or_create_anchor("EndAnchor", end_position)


func _get_or_create_anchor(anchor_name: String, pos: Vector2) -> Node2D:
	var node := get_node_or_null(anchor_name)
	if node:
		node.position = pos
		if node is RopeAnchor and not node.position_changed.is_connected(_on_anchor_moved):
			node.position_changed.connect(_on_anchor_moved.bind(node))
		return node

	var anchor := RopeAnchor.new()
	anchor.name = anchor_name
	anchor.position = pos
	anchor.radius = anchor_radius
	anchor.debug_color = anchor_debug_color
	anchor.show_debug_shape = show_anchor_debug
	anchor.position_changed.connect(_on_anchor_moved.bind(anchor))
	add_child(anchor)

	if _editor_mode and get_tree().edited_scene_root:
		anchor.owner = get_tree().edited_scene_root

	return anchor


## Recreates an anchor node that was freed at runtime (e.g. queue_free() on
## StartAnchor/EndAnchor) at the rope's current end point, instead of crashing
## on a freed-instance access in the simulation or draw code.
func _restore_missing_anchors() -> void:
	if not is_instance_valid(_start_anchor):
		_start_anchor = _get_or_create_anchor("StartAnchor", to_local(_points[0]))
	if not is_instance_valid(_end_anchor):
		_end_anchor = _get_or_create_anchor("EndAnchor", to_local(_points[segment_count]))


func _sync_anchor_properties() -> void:
	for anchor in [_start_anchor, _end_anchor]:
		if anchor and anchor is RopeAnchor:
			anchor.radius = anchor_radius
			anchor.debug_color = anchor_debug_color
			anchor.show_debug_shape = show_anchor_debug


func _on_anchor_moved(anchor: RopeAnchor) -> void:
	if anchor.name == "StartAnchor":
		start_position = anchor.position
	elif anchor.name == "EndAnchor":
		end_position = anchor.position
	queue_redraw()


# ==========================================================================
# Physics - Verlet Integration
# ==========================================================================

func _physics_process(delta: float) -> void:
	if _editor_mode:
		_editor_check_anchors()
		_editor_preview_step(delta)
		return

	if not _initialized or _points.is_empty():
		return

	_restore_missing_anchors()
	_handle_dragging()

	if _state == RopeState.BROKEN:
		queue_redraw()
		return

	# Engine.time_scale = 0 gives delta 0. Verlet keeps velocity as a per-step displacement,
	# so integrating anyway would keep the rope moving while time is frozen.
	if delta <= 0.0:
		queue_redraw()
		return

	_gather_attachments()
	if _sleeping:
		if not _should_wake():
			return
		_set_sleeping(false)

	_simulate(delta, enable_collisions)

	# One NaN or inf (e.g. from extreme settings) would otherwise poison the rope for good.
	# Checked before the anchor sync so dynamic anchors keep their last good position.
	if not _all_points_finite():
		push_warning("PixelRope '%s': simulation became non-finite; resetting the rope." % name)
		_init_rope()
		queue_redraw()
		return

	if pull_attached_bodies:
		_apply_attachment_forces(delta)

	# Sync dynamic anchor nodes to simulation
	if dynamic_start_anchor and not _att_nodes[0]:
		_start_anchor.global_position = _points[0]
	if dynamic_end_anchor and not _att_nodes[1]:
		_end_anchor.global_position = _points[segment_count]

	_check_rope_state()
	_update_sleep(sleep_velocity, delta)
	queue_redraw()


## One physics frame of the rope: substepped Verlet, distance constraints, tethers, collisions.
## Shared by the game and the editor preview.
func _simulate(delta: float, collide: bool) -> void:
	var sub_delta := delta / float(physics_substeps)
	# Verlet stores velocity as displacement per substep. When the substep length changes
	# (physics tick rate, Engine.time_scale, physics_substeps), rescale that displacement so
	# the rope keeps its real velocity instead of suddenly speeding up or slowing down.
	if _prev_sub_delta > 0.0 and not is_equal_approx(sub_delta, _prev_sub_delta):
		_rescale_velocities(sub_delta / _prev_sub_delta)
	_prev_sub_delta = sub_delta

	# Per-substep factors derived from per-1/60s settings, so tuning doesn't
	# change when the substep count or frame rate changes.
	# Damping is applied once per frame, in the first substep. Spread over the substeps, each
	# step's velocity cut can be smaller than float precision far from the world origin (Verlet
	# keeps velocity as a position difference), and ropes there would never stop swinging.
	var frame_keep := pow(damping, delta * 60.0)
	var friction_keep := pow(1.0 - collision_friction, sub_delta * 60.0)

	_update_inv_masses()

	# Pin non-dynamic anchors to their node positions
	if not dynamic_start_anchor:
		_points[0] = _start_anchor.global_position
	if not dynamic_end_anchor:
		_points[segment_count] = _end_anchor.global_position
	_place_attached_ends(sub_delta)

	var colliding := collide and _detect_collisions()
	var tethers := long_range_tethers or _any_coupled

	for substep in physics_substeps:
		_verlet_integrate(sub_delta, frame_keep if substep == 0 else 1.0, substep == 0)
		_solve_constraints()
		if tethers:
			_solve_tethers()

		if colliding:
			_resolve_collisions(friction_keep)


func _all_points_finite() -> bool:
	for p in _points:
		if not p.is_finite():
			return false
	return true


func _rescale_velocities(ratio: float) -> void:
	for i in _points.size():
		_old_points[i] = _points[i] - (_points[i] - _old_points[i]) * ratio


## Locked and grabbed points get inverse mass 0, so the solver never moves them. Ends tied to a
## node follow it (inverse mass 0), or for a coupled rigid body weigh as much as the body.
func _update_inv_masses() -> void:
	for i in _points.size():
		if _locked[i] or _grabbed_index == i:
			_inv_masses[i] = 0.0
		else:
			_inv_masses[i] = 1.0 / _masses[i]
	for side in 2:
		var node := _att_nodes[side]
		if not node:
			continue
		var e := 0 if side == 0 else segment_count
		if _att_coupled[side]:
			_inv_masses[e] = segment_mass / maxf((node as RigidBody2D).mass, 0.0001)
		else:
			_inv_masses[e] = 0.0


## Verlet integration step: position += velocity * keep + gravity * dt^2
## Velocity is implicitly stored as (position - old_position).
## Gravity is an acceleration, so it does not depend on mass. Ends coupled to a rigid body move
## with the body's own velocity only: the physics engine adds its gravity and damping.
func _verlet_integrate(delta: float, velocity_keep: float, apply_jitter: bool) -> void:
	var dt2 := delta * delta
	var g_step := gravity * dt2
	var anchor_g_step := (anchor_gravity if anchor_gravity != Vector2.ZERO else gravity) * dt2
	var last := segment_count

	for i in _points.size():
		if _inv_masses[i] == 0.0:
			continue

		var pos := _points[i]
		var velocity := pos - _old_points[i]
		var is_end := i == 0 or i == last

		if is_end and _any_coupled and _att_coupled[0 if i == 0 else 1]:
			_old_points[i] = pos
			_points[i] = pos + velocity
			continue

		# Jitter once per frame (not per substep) so its strength
		# doesn't depend on the substep count.
		if apply_jitter and is_end and anchor_jitter > 0.0:
			velocity += Vector2(
				randf_range(-anchor_jitter, anchor_jitter),
				randf_range(-anchor_jitter, anchor_jitter)
			)

		_old_points[i] = pos
		_points[i] = pos + velocity * velocity_keep + (anchor_g_step if is_end else g_step)


## One or more passes over the distance constraints between adjacent points.
## Sweep direction alternates every pass so the rope isn't biased toward
## one end. Corrections are split by inverse mass, so a point next to a fixed
## anchor takes the whole correction and converges in one pass.
func _solve_constraints() -> void:
	var rest := segment_length
	# A rope can pull a coupled rigid body but must not push it: a bilateral constraint on the
	# last segment would shove the body along whenever the rope bunches up behind it.
	var pull_only_first := _any_coupled and _att_coupled[0] == 1
	var pull_only_last := _any_coupled and _att_coupled[1] == 1
	var last_seg := segment_count - 1
	for _iter in iterations:
		var i := 0 if _sweep_forward else segment_count - 1
		var step := 1 if _sweep_forward else -1
		_sweep_forward = not _sweep_forward

		for _k in segment_count:
			var w1 := _inv_masses[i]
			var w2 := _inv_masses[i + 1]
			var w := w1 + w2
			if w > 0.0:
				var p1 := _points[i]
				var p2 := _points[i + 1]
				var diff := p2 - p1
				var dist := diff.length()
				if dist > 0.0001 and (dist > rest or not (
						(pull_only_first and i == 0) or (pull_only_last and i == last_seg))):
					var corr := diff * ((dist - rest) / (dist * w))
					_points[i] = p1 + corr * w1
					_points[i + 1] = p2 - corr * w2
			i += step


## Long-range tethers (Kim et al. 2012, "Long Range Attachments"): no point may be farther from
## a pinned end than its distance along the rope. Plus an end-to-end tether split by inverse
## mass, which is what holds a rigid body (or two) on the rope.
## A tether is inelastic: the clamp removes the point's outward velocity but, unlike a plain
## Verlet projection, doesn't turn the clamp distance into inward velocity, so an overstretched
## rope doesn't whip back.
func _solve_tethers() -> void:
	var n := segment_count
	var rest := segment_length
	var w0 := _inv_masses[0]
	var wn := _inv_masses[n]

	if long_range_tethers:
		if w0 == 0.0:
			var a := _points[0]
			for i in range(1, n + 1):
				if _inv_masses[i] == 0.0:
					continue
				var d := _points[i] - a
				var max_d := rest * float(i)
				var len_sq := d.length_squared()
				if len_sq > max_d * max_d:
					var dist := sqrt(len_sq)
					_clamp_tether(i, d / dist, dist - max_d)
		if wn == 0.0:
			var b := _points[n]
			for i in range(n - 1, -1, -1):
				if _inv_masses[i] == 0.0:
					continue
				var d := _points[i] - b
				var max_d := rest * float(n - i)
				var len_sq := d.length_squared()
				if len_sq > max_d * max_d:
					var dist := sqrt(len_sq)
					_clamp_tether(i, d / dist, dist - max_d)

	var w := w0 + wn
	if w > 0.0:
		var diff := _points[n] - _points[0]
		var dist := diff.length()
		var total := rest * float(n)
		if dist > total:
			var dir := diff / dist
			var excess := dist - total
			if w0 > 0.0:
				_clamp_tether(0, -dir, excess * w0 / w)
			if wn > 0.0:
				_clamp_tether(n, dir, excess * wn / w)


## Moves point [param i] [param amount] back along [param out_dir] (unit, pointing away from
## the tether's anchor) and drops its outward velocity, keeping the tangential part.
func _clamp_tether(i: int, out_dir: Vector2, amount: float) -> void:
	var p := _points[i]
	var vel := p - _old_points[i]
	var vr := vel.dot(out_dir)
	if vr > 0.0:
		vel -= out_dir * vr
	p -= out_dir * amount
	_points[i] = p
	_old_points[i] = p - vel


# ==========================================================================
# Attachments
# ==========================================================================

## Reads the attachment nodes for this frame. Freed nodes count as no attachment.
func _gather_attachments() -> void:
	_any_coupled = false
	for side in 2:
		var node: Node2D = start_attachment if side == 0 else end_attachment
		if not is_instance_valid(node) or not node.is_inside_tree():
			node = null
		_att_nodes[side] = node
		var coupled := (not _editor_mode and pull_attached_bodies and node is RigidBody2D
				and not (node as RigidBody2D).freeze)
		_att_coupled[side] = 1 if coupled else 0
		_any_coupled = _any_coupled or coupled
		if coupled:
			_count_coupling(node)
		if node:
			var offset := start_attachment_offset if side == 0 else end_attachment_offset
			_att_points[side] = node.global_transform * offset


## Counts rope ends coupled to [param body] this physics frame (in the body's metadata), so
## several ropes holding one body share the correction instead of each applying all of it.
func _count_coupling(body: Node) -> void:
	var frame := Engine.get_physics_frames()
	var c: PackedInt64Array = body.get_meta(COUPLING_META, PackedInt64Array([-1, 0, 0]))
	if c[0] != frame:
		c = PackedInt64Array([frame, 0, c[1] if c[0] == frame - 1 else 0])
	c[1] += 1
	body.set_meta(COUPLING_META, c)


## Rope ends coupled to [param body]: the larger of this frame's count so far and last frame's.
func _coupling_count(body: Node) -> int:
	var c: PackedInt64Array = body.get_meta(COUPLING_META, PackedInt64Array([-1, 1, 1]))
	return maxi(1, maxi(int(c[1]), int(c[2])))


## Puts attached ends on their attachment points. A coupled rigid body's end starts the frame
## with the body's velocity at that point, so only the rope's pull changes it. If the body has
## drifted past the rope's length, the end is placed back on the rope and the gap is remembered
## so [method _apply_attachment_forces] can close part of it.
func _place_attached_ends(sub_delta: float) -> void:
	for side in 2:
		var node := _att_nodes[side]
		_att_errors[side] = Vector2.ZERO
		if not node:
			continue
		var e := 0 if side == 0 else segment_count
		var p := _att_points[side]
		if not _editor_mode:
			var anchor := _start_anchor if side == 0 else _end_anchor
			anchor.global_position = p
		if not _att_coupled[side]:
			_points[e] = p
			_old_points[e] = p
			continue

		var body := node as RigidBody2D
		var r := p - body.global_position
		var v := body.linear_velocity + Vector2(-r.y, r.x) * body.angular_velocity
		_att_velocities[side] = v
		var other := segment_count if side == 0 else 0
		if _inv_masses[other] == 0.0:
			var total := rope_length
			var d := p - _points[other]
			var dist := d.length()
			if dist > total:
				var on_rope := _points[other] + d * (total / dist)
				_att_errors[side] = on_rope - p
				p = on_rope
		_points[e] = p
		_old_points[e] = p - v * sub_delta


## Two-way coupling: rigid bodies get the impulse that changes their velocity at the attachment
## point to the rope end's velocity; character bodies are kept within the rope's length.
func _apply_attachment_forces(delta: float) -> void:
	for side in 2:
		var node := _att_nodes[side]
		if not node:
			continue
		var e := 0 if side == 0 else segment_count
		if _att_coupled[side]:
			var body := node as RigidBody2D
			var v_new := (_points[e] - _old_points[e]) / _prev_sub_delta
			var dv := v_new - _att_velocities[side] + _att_errors[side] * (attachment_stiffness / delta)
			var dv_len := dv.length()
			if dv_len < 1e-4:
				continue
			# Effective mass at the attachment point, so an off-centre attachment (which also
			# spins the body) gets exactly the velocity change asked for, not more.
			var r := _att_points[side] - body.global_position
			var n := dv / dv_len
			var inv_mass := 1.0 / maxf(body.mass, 0.0001)
			var inv_inertia := 0.0
			var state := PhysicsServer2D.body_get_direct_state(body.get_rid())
			if state:
				inv_mass = state.inverse_mass
				inv_inertia = state.inverse_inertia
			var rn := r.cross(n)
			var k := (inv_mass + rn * rn * inv_inertia) * float(_coupling_count(body))
			if k > 0.0:
				body.apply_impulse(n * (dv_len / k), r)
		elif node is CharacterBody2D:
			_constrain_character(node as CharacterBody2D, side)


## Keeps a character within the rope's length of the other end (if that end is fixed) and
## removes its velocity away from it, so it swings instead of stretching the rope.
func _constrain_character(body: CharacterBody2D, side: int) -> void:
	var other := segment_count if side == 0 else 0
	if _inv_masses[other] != 0.0:
		return
	var center := _points[other]
	var p := _att_points[side]
	var d := p - center
	var dist := d.length()
	var total := rope_length
	if dist <= total or dist < 0.0001:
		return
	var dir := d / dist
	body.global_position -= dir * (dist - total)
	var outward := body.velocity.dot(dir)
	if outward > 0.0:
		body.velocity -= dir * outward
	var e := 0 if side == 0 else segment_count
	_att_points[side] = p - dir * (dist - total)
	_points[e] = _att_points[side]
	_old_points[e] = _points[e]


# ==========================================================================
# Sleeping
# ==========================================================================

func _set_sleeping(value: bool) -> void:
	if value == _sleeping:
		return
	_sleeping = value
	if not value:
		_still_frames = 0
	sleeping_changed.emit(value)


## Sleep test over a window of [constant SLEEP_FRAMES] frames: if no point drifts further from
## where it was at the start of the window than [param threshold] px/s allows over the whole
## window, the rope stops and its velocity is zeroed. Testing drift (not per-frame Verlet
## velocity) ignores the tiny back-and-forth jitter a hanging rope keeps in its constraints.
func _update_sleep(threshold: float, delta: float) -> void:
	var n := _points.size()
	if threshold <= 0.0 or _is_dragging or _state == RopeState.BROKEN:
		_still_frames = 0
		_sleep_ref.clear()
		return
	var limit := threshold * delta * float(SLEEP_FRAMES)
	var limit_sq := limit * limit
	var still := _sleep_ref.size() == n
	if still:
		for i in n:
			if (_points[i] - _sleep_ref[i]).length_squared() > limit_sq:
				still = false
				break
	if not still:
		_still_frames = 0
		_sleep_ref.resize(n)
		for i in n:
			_sleep_ref[i] = _points[i]
		return
	_still_frames += 1
	if _still_frames >= SLEEP_FRAMES:
		for i in n:
			_old_points[i] = _points[i]
		_set_sleeping(true)


## A sleeping rope wakes when a pinned end or an attachment moves, or it's being dragged.
func _should_wake() -> bool:
	if _is_dragging:
		return true
	for side in 2:
		var e := 0 if side == 0 else segment_count
		var target: Vector2
		if _att_nodes[side]:
			if _att_coupled[side] and (_att_nodes[side] as RigidBody2D).linear_velocity.length_squared() > 1.0:
				return true
			target = _att_points[side]
		elif (dynamic_start_anchor if side == 0 else dynamic_end_anchor):
			continue
		else:
			var anchor := _start_anchor if side == 0 else _end_anchor
			if not is_instance_valid(anchor):
				return true
			target = anchor.global_position
		if target.distance_squared_to(_points[e]) > 0.0001:
			return true
	return false


# ==========================================================================
# Collision Detection
# ==========================================================================

## Finds contact planes once per frame. A single broad query over the rope's
## bounding box skips all per-point queries while the rope is in open air.
## Returns true if any point has a contact to resolve this frame.
func _detect_collisions() -> bool:
	if not _space_state:
		var world := get_world_2d()
		if not world:
			return false
		_space_state = world.direct_space_state

	# Built lazily so enabling collisions at runtime works even if they were off at _ready().
	if not _collision_query or not _broad_query:
		_init_collisions()
		if not _collision_query or not _broad_query:
			return false

	# Apply runtime edits to collision_mask / collision_radius; the queries copy them.
	_collision_shape.radius = collision_radius
	_collision_query.margin = collision_radius
	_collision_query.collision_mask = collision_mask
	_broad_query.collision_mask = collision_mask
	# Bodies the rope is tied to don't push their own rope ends away.
	var exclude: Array[RID] = []
	for node in _att_nodes:
		if node is CollisionObject2D:
			exclude.append((node as CollisionObject2D).get_rid())
	_collision_query.exclude = exclude
	_broad_query.exclude = exclude

	_has_contact.fill(0)

	# Broad phase: one box covering the whole rope plus how far it can move.
	var bounds := Rect2(_points[0], Vector2.ZERO)
	var max_speed := 0.0
	for i in _points.size():
		bounds = bounds.expand(_points[i])
		max_speed = maxf(max_speed, (_points[i] - _old_points[i]).length_squared())
	var pad := collision_radius * 2.0 + sqrt(max_speed) * 2.0
	bounds = bounds.grow(pad)
	_broad_shape.size = bounds.size
	_broad_query.transform = Transform2D(0.0, bounds.get_center())
	if _space_state.intersect_shape(_broad_query, 1).is_empty():
		return false

	# Narrow phase: one rest-info query per movable point.
	var found := false
	var last := segment_count
	for i in _points.size():
		if _inv_masses[i] == 0.0 or (i == 0 and _att_nodes[0]) or (i == last and _att_nodes[1]):
			continue
		_collision_query.transform = Transform2D(0.0, _points[i])
		var info := _space_state.get_rest_info(_collision_query)
		if info.is_empty():
			continue
		_contact_points[i] = info["point"]
		_contact_normals[i] = info["normal"]
		_has_contact[i] = 1
		found = true
	return found


## Pushes points out of their cached contact planes. Runs every substep.
func _resolve_collisions(friction_keep: float) -> void:
	for i in _points.size():
		if not _has_contact[i] or _inv_masses[i] == 0.0:
			continue

		var n := _contact_normals[i]
		var p := _points[i]
		var depth := collision_radius - (p - _contact_points[i]).dot(n)
		if depth <= 0.0:
			continue

		# Split velocity into normal and tangent parts before the push-out,
		# so the correction itself doesn't turn into extra bounce.
		var vel := p - _old_points[i]
		var vn := vel.dot(n)
		var vt := vel - n * vn
		if vn < 0.0:
			vn = -vn * collision_bounce

		p += n * depth
		_points[i] = p
		_old_points[i] = p - (vt * friction_keep + n * vn)


# ==========================================================================
# Interaction - Simple distance-based (no per-segment Area2D)
# ==========================================================================

func _handle_dragging() -> void:
	if not _is_dragging:
		return

	var mouse_pos := get_global_mouse_position()

	if _grabbed_index >= 0 and _grabbed_index < _points.size():
		var target := mouse_pos + _grab_offset
		_points[_grabbed_index] = _points[_grabbed_index].lerp(target, grab_strength)
		_old_points[_grabbed_index] = _points[_grabbed_index]
	elif end_anchor_draggable and not dynamic_end_anchor and not is_instance_valid(end_attachment):
		_end_anchor.global_position = mouse_pos
		_points[segment_count] = mouse_pos


## Unhandled input, so clicks on UI don't grab the rope underneath. A successful grab marks the
## click handled, so overlapping ropes don't all grab on the same click.
func _unhandled_input(event: InputEvent) -> void:
	if _editor_mode or not _initialized:
		return

	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return

	if event.pressed:
		if _try_grab(get_global_mouse_position()):
			get_viewport().set_input_as_handled()
	elif _is_dragging:
		_release_grab()


## Returns true if the rope (or its end anchor) was grabbed.
func _try_grab(mouse_pos: Vector2) -> bool:
	if interaction_mode == GrabMode.NONE:
		return false

	var best_index := -1
	var best_dist := interaction_width

	var start_tied := is_instance_valid(start_attachment)
	var end_tied := is_instance_valid(end_attachment)

	# Check end anchor first
	if end_anchor_draggable and not dynamic_end_anchor and not end_tied:
		var d := mouse_pos.distance_to(_points[segment_count])
		if d < best_dist:
			best_dist = d
			best_index = -2  # sentinel for end anchor drag

	# Check all segments if allowed
	if interaction_mode == GrabMode.ANY_POINT:
		for i in _points.size():
			if _locked[i] or (i == 0 and start_tied) or (i == segment_count and end_tied):
				continue
			var d := mouse_pos.distance_to(_points[i])
			if d < best_dist:
				best_dist = d
				best_index = i

	if best_index == -2:
		_is_dragging = true
		_grabbed_index = -1
	elif best_index >= 0:
		_is_dragging = true
		_grabbed_index = best_index
		_grab_offset = _points[best_index] - mouse_pos
		rope_grabbed.emit(best_index)
	return _is_dragging


func _release_grab() -> void:
	if _grabbed_index >= 0:
		rope_released.emit()
	_is_dragging = false
	_grabbed_index = -1

	if _state == RopeState.BROKEN:
		reset_rope()


# ==========================================================================
# Rope State
# ==========================================================================

func _check_rope_state() -> void:
	var stretch := get_stretch_ratio()
	var new_state := RopeState.NORMAL
	if stretch >= max_stretch_factor:
		new_state = RopeState.BROKEN
	elif stretch >= max_stretch_factor * 0.8:
		new_state = RopeState.STRETCHED
	var changed := new_state != _state
	_state = new_state
	if new_state == RopeState.BROKEN:
		rope_broken.emit()
	if changed:
		state_changed.emit(new_state)


## Snaps the rope: it stops simulating and draws as a red line until [method reset_rope].
func break_rope() -> void:
	var changed := _state != RopeState.BROKEN
	_state = RopeState.BROKEN
	rope_broken.emit()
	if changed:
		state_changed.emit(_state)


## Rebuilds the rope straight between its anchors.
func reset_rope() -> void:
	var changed := _state != RopeState.NORMAL
	_state = RopeState.NORMAL
	_init_rope()
	if changed:
		state_changed.emit(_state)


func get_state() -> RopeState:
	return _state


# ==========================================================================
# Public Point API
# ==========================================================================

## Current path length divided by [member rope_length]: 1.0 at rest, above 1.0 when stretched.
## The rope breaks at [member max_stretch_factor].
func get_stretch_ratio() -> float:
	return get_current_length() / maxf(rope_length, MIN_SEGMENT_LENGTH)


## Current length of the rope's path in pixels.
func get_current_length() -> float:
	var total := 0.0
	for i in _points.size() - 1:
		total += _points[i].distance_to(_points[i + 1])
	return total


## Number of simulated points ([code]segment_count + 1[/code] once the rope is running).
func get_point_count() -> int:
	return _points.size()


## Global position of point [param index] (0 is the start, [code]segment_count[/code] the end).
func get_point(index: int) -> Vector2:
	return _points[index]


## A copy of all point positions, in global coordinates.
func get_points() -> PackedVector2Array:
	return _points.duplicate()


## Velocity of point [param index] in pixels per second.
func get_point_velocity(index: int) -> Vector2:
	if _prev_sub_delta <= 0.0:
		return Vector2.ZERO
	return (_points[index] - _old_points[index]) / _prev_sub_delta


## Adds [param velocity] (pixels per second) to point [param index], e.g. to pluck the rope,
## blow it with wind or let a player pump a swing. Wakes a sleeping rope.
func add_point_velocity(index: int, velocity: Vector2) -> void:
	var sub := _prev_sub_delta
	if sub <= 0.0:
		sub = 1.0 / float(Engine.physics_ticks_per_second) / float(physics_substeps)
	_old_points[index] -= velocity * sub
	wake_up()


## Index of the point closest to [param global_pos], or -1 if the rope has no points yet.
func get_closest_point_index(global_pos: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in _points.size():
		var d := global_pos.distance_squared_to(_points[i])
		if d < best_d:
			best_d = d
			best = i
	return best


## Wakes a sleeping rope (see [member sleep_velocity]); call it after changing settings such as
## [member gravity] on a sleeping rope or when something should knock it.
func wake_up() -> void:
	_still_frames = 0
	if _sleeping:
		_set_sleeping(false)
		queue_redraw()


## True while the rope is asleep (see [member sleep_velocity]).
func is_sleeping() -> bool:
	return _sleeping


# ==========================================================================
# Rendering - Pixelated Line Drawing
# ==========================================================================

func _draw() -> void:
	if _editor_mode:
		_draw_editor_preview()
		return

	if _points.is_empty():
		return

	if _state == RopeState.BROKEN and is_instance_valid(_start_anchor) and is_instance_valid(_end_anchor):
		_draw_straight(_start_anchor.global_position, _end_anchor.global_position, Color.RED)
	elif _state != RopeState.BROKEN:
		var color := Color.DARK_ORANGE if _state == RopeState.STRETCHED else rope_color
		_draw_rope(_points, color)

	if enable_collisions and show_collision_debug:
		_draw_collision_debug()


func _draw_editor_preview() -> void:
	if editor_preview and _points.size() == segment_count + 1:
		_draw_rope(_points, rope_color)
	elif _start_anchor and _end_anchor:
		_draw_straight(_start_anchor.global_position, _end_anchor.global_position, rope_color)
	else:
		_draw_straight(to_global(start_position), to_global(end_position), rope_color)


## Draws a straight rope, split into segment_count segments so sprite mode still shows links.
func _draw_straight(from_global: Vector2, to_global_pos: Vector2, color: Color) -> void:
	var n := segment_count if render_mode == RenderMode.SEGMENT_SPRITES else 1
	_line_buffer.resize(n + 1)
	for i in n + 1:
		_line_buffer[i] = from_global.lerp(to_global_pos, float(i) / float(n))
	_draw_rope(_line_buffer, color)


func _draw_rope(global_points: PackedVector2Array, color: Color) -> void:
	match render_mode:
		RenderMode.LINE:
			_draw_line_strip(global_points, color)
		RenderMode.SEGMENT_SPRITES:
			if rope_texture:
				_draw_segment_sprites(global_points)
			else:
				_draw_line_strip(global_points, color)
		_:
			_draw_pixel_path(global_points, color)


func _update_texture_repeat() -> void:
	if render_mode == RenderMode.LINE and rope_texture \
			and texture_repeat == CanvasItem.TEXTURE_REPEAT_PARENT_NODE:
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


## Smooth strip line_width wide, as one triangle array. With rope_texture, u runs along the rope
## (one texture repeat per texture-width-at-line_width) and v across it.
func _draw_line_strip(global_points: PackedVector2Array, color: Color) -> void:
	var n := global_points.size()
	if n < 2:
		return
	var half := line_width * 0.5
	var tex := rope_texture
	var repeat_len := 1.0
	if tex and tex.get_height() > 0:
		repeat_len = float(tex.get_width()) * line_width / float(tex.get_height())

	# Per-point offsets along the averaged normal of the neighbouring segments.
	_cells.resize(n)
	for i in n:
		var a := global_points[maxi(i - 1, 0)]
		var b := global_points[mini(i + 1, n - 1)]
		var dir := (b - a).normalized()
		_cells[i] = Vector2(-dir.y, dir.x) * half

	_tri_points.resize((n - 1) * 6)
	var uvs := PackedVector2Array()
	if tex:
		uvs.resize((n - 1) * 6)
	var u := 0.0
	var k := 0
	for i in n - 1:
		var p1 := global_points[i]
		var p2 := global_points[i + 1]
		var l1 := p1 + _cells[i]
		var r1 := p1 - _cells[i]
		var l2 := p2 + _cells[i + 1]
		var r2 := p2 - _cells[i + 1]
		_tri_points[k] = l1
		_tri_points[k + 1] = l2
		_tri_points[k + 2] = r2
		_tri_points[k + 3] = l1
		_tri_points[k + 4] = r2
		_tri_points[k + 5] = r1
		if tex:
			var u2 := u + p1.distance_to(p2) / repeat_len
			uvs[k] = Vector2(u, 0.0)
			uvs[k + 1] = Vector2(u2, 0.0)
			uvs[k + 2] = Vector2(u2, 1.0)
			uvs[k + 3] = Vector2(u, 0.0)
			uvs[k + 4] = Vector2(u2, 1.0)
			uvs[k + 5] = Vector2(u, 1.0)
			u = u2
		k += 6

	draw_set_transform_matrix(get_global_transform().affine_inverse())
	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), PackedInt32Array(), _tri_points,
		PackedColorArray([texture_modulate if tex else color]), uvs,
		PackedInt32Array(), PackedFloat32Array(), tex.get_rid() if tex else RID())
	draw_set_transform_matrix(Transform2D.IDENTITY)


## rope_texture once per segment: x along the segment (stretched to its current length), y
## across it at line_width.
func _draw_segment_sprites(global_points: PackedVector2Array) -> void:
	var inv := get_global_transform().affine_inverse()
	var tex := rope_texture
	for i in global_points.size() - 1:
		var a := global_points[i]
		var b := global_points[i + 1]
		var d := b - a
		var length := d.length()
		if length < 0.001:
			continue
		draw_set_transform_matrix(inv * Transform2D(d.angle(), (a + b) * 0.5))
		draw_texture_rect(tex, Rect2(-length * 0.5, -line_width * 0.5, length, line_width),
				false, texture_modulate)
	draw_set_transform_matrix(Transform2D.IDENTITY)


## Rasterizes the whole rope as one pixel path on a world-aligned grid
## (so pixels don't shimmer when the node moves) and submits every pixel
## in a single draw call.
func _draw_pixel_path(global_points: PackedVector2Array, color: Color) -> void:
	var ps := maxi(pixel_size, 1)
	LineAlgorithms.rasterize_path(global_points, ps, line_algorithm, pixel_perfect, _cells)
	if _cells.is_empty():
		return

	var step := pixel_spacing + 1
	var count := ceili(float(_cells.size()) / float(step))
	_tri_points.resize(count * 6)

	var size := float(ps)
	var right := Vector2(size, 0.0)
	var down := Vector2(0.0, size)
	var k := 0
	var j := 0
	while j < _cells.size():
		var a := _cells[j] * size
		var b := a + right
		var c := b + down
		var d := a + down
		_tri_points[k] = a
		_tri_points[k + 1] = b
		_tri_points[k + 2] = c
		_tri_points[k + 3] = a
		_tri_points[k + 4] = c
		_tri_points[k + 5] = d
		k += 6
		j += step

	# Cells are in global space; undo this node's transform while drawing them.
	draw_set_transform_matrix(get_global_transform().affine_inverse())
	RenderingServer.canvas_item_add_triangle_array(
		get_canvas_item(), PackedInt32Array(), _tri_points, PackedColorArray([color]))
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_collision_debug() -> void:
	var debug_color := Color(1.0, 0.3, 0.3, 0.4)
	for i in _points.size():
		var pos := to_local(_points[i])
		draw_circle(pos, collision_radius, debug_color)

		if _has_contact.size() > i and _has_contact[i]:
			var contact := to_local(_contact_points[i])
			draw_circle(contact, 2.0, Color.RED)
			draw_line(contact, contact + _contact_normals[i] * 10.0, Color.GREEN, 1.0)


# ==========================================================================
# Editor Helpers
# ==========================================================================

## Editor preview: runs the rope without collisions or attachments, and lets it sleep once it
## has settled so idle scenes don't keep the editor busy.
func _editor_preview_step(delta: float) -> void:
	if not editor_preview or not _start_anchor or not _end_anchor or delta <= 0.0:
		return
	if _points.size() != segment_count + 1 or _locked.size() != _points.size():
		_init_rope()
	_att_nodes[0] = null
	_att_nodes[1] = null
	_any_coupled = false
	if _sleeping:
		if not _should_wake():
			return
		_set_sleeping(false)
	_simulate(delta, false)
	if not _all_points_finite():
		_init_rope()
	_update_sleep(2.0, delta)
	queue_redraw()


func _editor_check_anchors() -> void:
	if _start_anchor and _end_anchor:
		var sp := _start_anchor.position
		var ep := _end_anchor.position
		if sp != start_position or ep != end_position:
			start_position = sp
			end_position = ep
			queue_redraw()
