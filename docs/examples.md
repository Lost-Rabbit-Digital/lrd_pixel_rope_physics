# PixelRope Examples

The addon ships ten example scenes in `addons/lrd_pixel_rope_physics/examples/`. Open the repo root
in Godot and run any of them; Escape or P opens a menu to switch between them, resume or restart.
Every example builds its content in a script next to the scene (`<name>_demo.gd`), so the code is the best reference for how each effect is made.

All examples share a layout: a one-line help text at the top left, **R** resets the scene, and most
run an autopilot after a few seconds without input, so they keep moving when left alone.

## Table of Contents

- [Basic Ropes](#basic-ropes)
- [Dynamic Bridge](#dynamic-bridge)
- [Dynamic Lights](#dynamic-lights)
- [Grappling Hook](#grappling-hook)
- [Rigid Bodies](#rigid-bodies)
- [Rope Swing](#rope-swing)
- [Stress Test](#stress-test)
- [Pulley System](#pulley-system)
- [Technical Playground](#technical-playground)
- [Towing and Winching](#towing-and-winching)
- [Recipes](#recipes)

## Basic Ropes

`basic_ropes/basic_rope_demo.tscn`. The basics side by side, each rope captioned with the setting that
makes it different: pinned at both ends and taut, pinned at both ends and slack (DDA line algorithm),
one end free (`dynamic_end_anchor`), carrying a crate (`end_attachment` to a `RigidBody2D`), draped
over a box (collisions), drawn with 8 px pixels (`pixel_size`) and drawn as a smooth line
(`render_mode` `LINE`).

- Drag any rope with the mouse; the ringed end of a pinned rope moves its pin.
- The autopilot plucks the ropes in turn (`add_point_velocity()`), swings the taut rope's pin and
  keeps the crate swinging.

## Dynamic Bridge

`dynamic_bridge/dynamic_bridge_demo.tscn`. A rope bridge over a gap: eight `RigidBody2D` planks joined
end to end by short ropes, each tied to a plank at both ends (`start_attachment` and
`end_attachment`), with the outer ropes pinned at posts on the cliffs. The bridge sags under its own
weight and bounces as a walker (a `CharacterBody2D`) and falling crates cross it.

- Left click drops a crate, right click an iron weight; drag the handrail rope.
- Each rope is tinted from its rest colour to red by its tension, measured as how far the planks are
  pulled apart past the rope's length. Held past 1.45x for 0.15 s, the rope snaps (`break_rope()`) and
  the bridge is rebuilt three seconds later. The autopilot drops a weight every fifth drop.
- A `CharacterBody2D` doesn't push rigid bodies, so the walker applies its weight to the plank under it
  as an impulse.
- A coupled rope corrects its bodies once per physics tick, so a chain of bodies gives under load. The
  scene raises `Engine.physics_ticks_per_second` to 120 while it runs (and restores it on exit), which
  makes the bridge about four times stiffer.

```gdscript
var rope := PixelRope.new()
rope.segment_count = 4
rope.segment_length = 3.5
rope.start_attachment = plank_a
rope.start_attachment_offset = Vector2(32, 0)   # right edge of plank_a
rope.end_attachment = plank_b
rope.end_attachment_offset = Vector2(-32, 0)    # left edge of plank_b
rope.long_range_tethers = true
rope.attachment_stiffness = 1.0
add_child(rope)
```

## Dynamic Lights

`dynamic_lights/dynamic_lights_demo.tscn`. Four lanterns hang on ropes in a dark room
(`CanvasModulate`). Each lantern is a `RigidBody2D` on a coupled rope and carries a `PointLight2D` with
shadows; pillars, crates and a shelf cast shadows through `LightOccluder2D` nodes, and so do the ropes:
each rope has an open `OccluderPolygon2D` rebuilt from `get_points()` every physics frame.

- Drag a lantern (or any rope) with the mouse and let go to swing it. The autopilot sends draughts.
- A lantern ignores its own rope's shadow: every rope occluder is on its own `occluder_light_mask` bit
  and each light leaves its rope's bit out of `shadow_item_cull_mask`.
- Works with the Compatibility renderer (the project's renderer). The light texture is a procedural
  radial `GradientTexture2D`.

```gdscript
func _physics_process(_delta: float) -> void:
	if rope.get_point_count() > 1:
		occluder.occluder.polygon = rope.get_points()   # rope node at the origin: global == local
```

## Grappling Hook

`grappling_hook/grappling_hook_demo.tscn`. A player (`CharacterBody2D`) fires a hook at the cave
ceiling. The hook flies out (a ray cast each physics frame over the distance it covered) trailing the
rope; where it hits, the rope's start is pinned and its end is tied to the player with
`end_attachment`, so the rope keeps the player within `rope_length` and they swing.

- Left click fires toward the mouse, right click or Space lets go, A/D pump the swing, W/S or the
  mouse wheel reel in and out (`rope_length`).
- Letting go unties the rope (`end_attachment = null`); it stays hooked in the ceiling and its free end
  falls away with some of the player's velocity (`add_point_velocity()`).
- Before firing, the rope's anchors are both moved to the player's hand and `reset_rope()` rebuilds it
  there, so it isn't stretched across the screen from its previous position.
- The autopilot aims at the undersides of the ceiling ahead (rays fanned up and to the right), swings,
  lets go on the upswing and fires again.

```gdscript
func _attach(point: Vector2) -> void:
	rope.start_position = point          # pinned start (rope node at the origin)
	rope.end_attachment = player
	rope.rope_length = point.distance_to(player.global_position)
```

## Rigid Bodies

`rigid_bodies/rigid_bodies_demo.tscn`. Two-way coupling with `RigidBody2D`: a wrecking ball on a chain
(`SEGMENT_SPRITES`), crates on a pixel rope and a textured cable (`LINE`), and a sign hung from two
ropes that tilts and spins. Drag any rope with the mouse.

## Rope Swing

`rope_swing/rope_swing_demo.tscn`. A `CharacterBody2D` swinging from rope to rope. A/D pump the swing,
W/S climb (`rope_length` at runtime), Space lets go or grabs the nearest rope. The autopilot swings
along the ropes.

## Stress Test

`stress_test/stress_test_demo.tscn`. 100 ropes x 50 segments with sleeping (`sleep_velocity`). Move the
mouse through the curtain to stir it; 1/2/3 switch render modes, T toggles sleeping.

## Pulley System

`pulley_interaction/pulley_demo.tscn`. A counterweight lifting a crate over one wheel (an Atwood
machine) and a 2:1 block and tackle worked by a winch.

PixelRope doesn't route a rope around a wheel, so the pulleys are built in the example: every straight
run of rope (wheel to body) is its own `PixelRope`, pinned at the wheel and tied to the body with
`end_attachment` and `pull_attached_bodies = false` (it follows the body but doesn't pull it). A small
solver in the script couples the runs: their lengths must add up to the whole rope, so when they're
too long (or moving apart while taut) one impulse along each run, shared by inverse mass, pulls the
bodies back. Each run's `rope_length` is set to its current length plus a share of any slack, so a
slack rope sags. The wheels, the rope over them and the winch drum are drawn by the script.

- Drag the counterweight, the crates or the pulley block with the mouse; W/S run the winch.
- In the block and tackle both runs hold the moving pulley, so the winch lifts the load half as far
  with half the force.
- The autopilot hauls the counterweight up and lets it drop (lifting the crate) and runs the winch.

## Technical Playground

`technical_playground/playground_demo.tscn`. A sandbox for the rope's settings. Three ropes (one
hanging free, one pinned at both ends whose end you can drag until it snaps, one draped over pegs)
share the settings in a panel on the right, applied live:

| Setting | Key | Values |
|---|---|---|
| Render mode | 1 | `PIXEL`, `LINE`, `LINE` + texture, `SEGMENT_SPRITES` (chain links) |
| Line algorithm | A | Bresenham, DDA |
| Pixel size | P | 3, 4, 6, 2 |
| Segments | N | 30, 60, 12, 6 (total length kept) |
| Substeps | U | 20, 40, 8, 2 |
| Iterations | I | 1, 4, 10 |
| Gravity | G | 980 down, 300 down, zero, wind |
| Damping | D | 0.98, 0.995, 0.9, 1.0 |
| Long-range tethers | T | off, on |
| Sleeping | S | off, 5 px/s |
| Break at stretch | B | 2.0x, 1.5x, 1.2x, never |
| Collisions | C | on, off |
| Debug view | V | points, off, collision |

Shift + key steps backwards; the panel's arrows do the same. The debug view draws every simulated point
(green awake, blue asleep, red broken), every tenth index and the stretch ratio; "collision" turns on
`show_collision_debug`. The status line shows the pinned rope's `get_stretch_ratio()` and state. The
autopilot drags the pinned rope's end (sometimes far enough to snap it) and tours the settings.

## Towing and Winching

`towing_and_winching/towing_and_winching_demo.tscn`. A truck (`CharacterBody2D`) tows a car (a
`RigidBody2D` chassis on two wheels held by `PinJoint2D`) over a hill on a rope tied to both; the car
end is coupled, so the rope pulls the car. Above, a crane trolley runs along a beam and its winch reels
a crate up and down by changing `rope_length`.

- A/D drive, Q/E pay out or take in the tow rope, W/S winch, arrow keys move the trolley, drag either
  rope with the mouse.
- Both ropes are tinted by tension, estimated from the pulled body's motion: along the rope,
  `T = m (a - g) . u` plus the car's rolling resistance; a slack rope reads zero. The status line shows
  both as meters.
- When the car leaves the screen, truck and car come back on the left; the rope is rebuilt between its
  moved ends with `reset_rope()`.

## Recipes

Short patterns that aren't a scene of their own.

### Cutting a rope

```gdscript
func _on_cut(rope: PixelRope) -> void:
	rope.break_rope()          # stops simulating, draws as a red line, emits rope_broken
	await get_tree().create_timer(2.0).timeout
	rope.reset_rope()          # rebuilt straight between its anchors
```

### Reacting when a rope snaps

```gdscript
rope.max_stretch_factor = 1.5
rope.rope_broken.connect(func() -> void: print("snap"))
rope.state_changed.connect(func(state: PixelRope.RopeState) -> void:
	if state == PixelRope.RopeState.STRETCHED:
		print("about to snap"))
```

### A hazard along a rope (e.g. a live wire)

```gdscript
func _physics_process(_delta: float) -> void:
	var i := wire.get_closest_point_index(player.global_position)
	if i >= 0 and wire.get_point(i).distance_to(player.global_position) < 12.0:
		player.hurt()
```

### Wind or a pluck

```gdscript
for i in range(1, rope.get_point_count()):
	rope.add_point_velocity(i, Vector2(120, 0))   # px/s; wakes a sleeping rope
```
