---
name: lrd-pixel-rope-physics
description: Use when adding, configuring or scripting 2D ropes, chains, grappling hooks, swings, winches or rope bridges in a Godot 4 game that has the LRD Pixel Rope Physics addon (addons/lrd_pixel_rope_physics, the PixelRope and RopeAnchor nodes).
---

# LRD Pixel Rope Physics (PixelRope)

A pure-GDScript 2D rope for Godot 4.4+. `PixelRope` (a `Node2D`) simulates a Verlet rope between
two `RopeAnchor` children, `StartAnchor` and `EndAnchor` (made automatically if missing). It
collides with the world, can be grabbed with the mouse, breaks when overstretched, couples
two-way with `RigidBody2D` / `CharacterBody2D`, sleeps when settled, and draws as pixels, a smooth
or textured line, or one sprite per segment. Global classes: `PixelRope`, `RopeAnchor`,
`LineAlgorithms`.

## Install and enable

1. Copy `addons/lrd_pixel_rope_physics/` into the project.
2. Enable **LRD Pixel Rope Physics** in Project Settings > Plugins. This registers the node types
   and a 2D toolbar button that drags out new ropes (Ctrl+Z undoes).
3. `PixelRope.new()` works from code even without the plugin enabled (it is a `class_name`).

## Common tasks

### 1. Create a rope from code

```gdscript
var rope := PixelRope.new()
rope.segment_count = 30            # default 100
rope.segment_length = 5.0
rope.start_position = Vector2(0, 0)     # local to the rope node
rope.end_position = Vector2(150, 0)
rope.rope_color = Color(0.8, 0.6, 0.2)
rope.pixel_size = 3
add_child(rope)
```

Set properties before `add_child`. By default the start is pinned (`dynamic_start_anchor =
false`) and the end hangs free (`dynamic_end_anchor = true`). Set `dynamic_end_anchor = false` to
pin both ends.

### 2. Tie an end to a body (two-way coupling)

```gdscript
rope.end_attachment = $Crate              # RigidBody2D: hangs, swings, spins
rope.end_attachment_offset = Vector2(0, -16)   # in the body's local space
rope.long_range_tethers = true            # no stretching under load
```

A `CharacterBody2D` attachment is held within `rope_length` of a fixed other end and swings.
`pull_attached_bodies = false` makes the rope only follow. Set `end_attachment = null` to let go.

### 3. Winch, climb or reel a grappling hook

```gdscript
func _physics_process(delta: float) -> void:
    rope.rope_length = clampf(rope.rope_length - 40.0 * delta, 60.0, 400.0)
```

`rope_length` (not exported) is `segment_count * segment_length`; setting it changes
`segment_length`. Changing `segment_count` at runtime resamples the shape without snapping.

### 4. Chains and textured ropes

```gdscript
rope.render_mode = PixelRope.RenderMode.SEGMENT_SPRITES   # or LINE, PIXEL (default)
rope.rope_texture = preload("res://chain_link.png")
rope.line_width = 8.0
rope.line_algorithm = LineAlgorithms.LineAlgorithmType.DDA   # PIXEL mode only
```

### 5. React to breaking, grabbing and tension

```gdscript
rope.max_stretch_factor = 1.5
rope.rope_broken.connect(func(): print("snap"))
rope.rope_grabbed.connect(func(segment_index: int): print("grabbed ", segment_index))
rope.rope_released.connect(func(): print("released"))
rope.state_changed.connect(func(s: PixelRope.RopeState): print(s))   # NORMAL, STRETCHED, BROKEN
var tension := rope.get_stretch_ratio()   # 1.0 at rest
rope.break_rope()
rope.reset_rope()                         # rebuilds straight between the anchors
```

### 6. Read and push points

```gdscript
var tip: Vector2 = rope.get_point(rope.get_point_count() - 1)   # global position
var all: PackedVector2Array = rope.get_points()
var i := rope.get_closest_point_index(get_global_mouse_position())
rope.add_point_velocity(i, Vector2(300, 0))   # pluck, wind, pump a swing; wakes the rope
```

### 7. Many decorative ropes

```gdscript
rope.sleep_velocity = 5.0         # settled ropes stop simulating and drawing
rope.enable_collisions = false    # if they never touch anything
rope.wake_up()                    # after changing gravity etc. on a sleeping rope
```

### 8. Collisions and interaction

```gdscript
rope.collision_mask = 1 | 4
rope.collision_radius = 4.0
rope.interaction_mode = PixelRope.GrabMode.NONE   # ANCHORS_ONLY, ANY_POINT (default)
rope.end_anchor_draggable = false
rope.show_anchor_debug = false
```

## Verify headless

Example scenes in `examples/` (grappling hook, rope swing, bridge, pulley, towing, stress test)
show each feature built in script. In the addon's repo:

```bash
godot --headless --path . --import
godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode -c
godot --headless --path . -s res://tests/perf_bench.gd -- --ropes=100 --segments=50
```

The unit run must end `0 errors | 0 failures`; a "simulation became non-finite" warning in
`test_non_finite_points_reset_the_rope` is expected. Tests drive a rope by hand: build it, call
`set_physics_process(false)`, then call `_physics_process(delta)` in a loop.

## Gotchas

- The rope initializes one frame after `_ready()`. Until then `get_point_count()` is 0 and
  `get_point()` / `add_point_velocity()` will index an empty array (a script error).
  `get_closest_point_index()` is safe and returns -1. Wait a frame first.
- To move a pinned end at runtime, move the `StartAnchor` / `EndAnchor` child
  (`rope.get_node("EndAnchor").position = ...`; set `dynamic_end_anchor = false` first). Pulling
  a pinned end past `max_stretch_factor` x the rope's length breaks the rope (`rope_broken`
  fires once, `state_changed` reports BROKEN) until `reset_rope()`.
- `start_position` / `end_position` are local to the rope; `get_point()` returns global positions.
- Mouse grabbing is on by default (`interaction_mode = ANY_POINT`). Turn it off for ropes the
  player should not drag. Grabbing uses `_unhandled_input`, so UI clicks never grab.
- Prefer raising `physics_substeps` (default 20) over `iterations` for a stiffer rope.
- A body pushing into a sleeping rope does not wake it; call `wake_up()`.
- Frozen `RigidBody2D`s are not pulled.
- The addon must stay Godot 4.4 compatible. Do not rename `PixelRope`, `RopeAnchor` or
  `LineAlgorithms`; scenes depend on them.
