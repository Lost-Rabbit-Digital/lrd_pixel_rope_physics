# Changelog

All notable changes to LRD Pixel Rope Physics (PixelRope) are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed
- `SKILL.md` (the agent guide) now says how to move a pinned end at runtime (the `StartAnchor` /
  `EndAnchor` children), what pulling it past `max_stretch_factor` does, and that
  `get_closest_point_index()` is safe before the rope initializes while `get_point()` and
  `add_point_velocity()` are not. The addon's scripts are unchanged.

## [3.2.1] - 2026-12-11

Examples only; the addon's scripts are unchanged.

### Changed
- Six example scenes listed in the demo menu were placeholder copies of one scene (two ropes and some boxes). They are now real, scripted examples, each with a help line, R to reset, mouse interaction and an autopilot when idle:
  - **Dynamic Bridge**: rigid-body planks joined by ropes coupled at both ends, sagging and bouncing under a walker and falling crates; ropes are tinted by tension and snap under an iron weight, then the bridge is rebuilt. The scene runs physics at 120 Hz (restored on exit) to stiffen the chain.
  - **Dynamic Lights**: lanterns (RigidBody2D + PointLight2D with shadows) swinging on ropes in a dark room; the room and the ropes themselves cast shadows (each rope's LightOccluder2D is rebuilt from `get_points()`). Works with the Compatibility renderer.
  - **Grappling Hook**: a CharacterBody2D fires a hook at the ceiling with the mouse (ray cast in flight), swings on the rope, reels in/out with `rope_length`, lets go and fires again.
  - **Pulley System**: a counterweight lifting a crate over a wheel and a 2:1 block and tackle worked by a winch. Each straight run of rope is its own PixelRope; the example script couples the runs so their lengths add up to the rope (PixelRope doesn't wrap around wheels).
  - **Towing & Winching**: a truck tows a car (chassis on pinned wheels) over a hill, and a crane trolley's winch lifts a crate with `rope_length`; both ropes are tinted by an estimate of their tension.
  - **Technical Playground**: a panel and hotkeys for render mode, line algorithm, pixel size, segments, substeps, iterations, gravity, damping, tethers, sleeping, break threshold and collisions, applied live to three ropes, with a debug view of the points.
- **Basic Ropes**, the first example, was three ropes placed in the editor with no help or reset. It is now scripted like the others: taut and slack ropes pinned at both ends, a free end, a rope carrying a crate, one draped over a box, an 8 px rope and a smooth `LINE` rope, each captioned with the setting that makes it different; drag any rope, R resets, and an autopilot plucks them when idle.
- The pulley scene is renamed from `puley_demo.tscn` to `pulley_demo.tscn` (demo menu updated).
- `docs/examples.md` now describes the ten shipped example scenes (and a few short recipes) instead of code samples that used internal fields; the README's example table matches.

### Removed
- The unused 24 KB `dynamic_lights/lightmap.png`; the lantern light texture is a procedural gradient.

## [3.2.0] - 2026-12-11

### Added
- **Attachments with two-way coupling**: `start_attachment` / `end_attachment` (any `Node2D`, plus a local offset). A `RigidBody2D` end is pulled by the rope with impulses at the attachment point, using the body's effective mass there, so it hangs, swings and spins; several ropes on one body share the correction. A `CharacterBody2D` end is kept within the rope's length and loses its outward velocity, so it swings like a pendulum. `pull_attached_bodies`, `segment_mass` and `attachment_stiffness` tune it; attached bodies are excluded from the rope's own collision queries.
- **Long-range tethers** (`long_range_tethers`): keeps every point within its along-the-rope distance of each pinned end, so long or loaded ropes stop stretching and settle instead of jittering. Tether clamps are inelastic (they never add velocity).
- **Sleeping** (`sleep_velocity`, `is_sleeping()`, `wake_up()`, `sleeping_changed`): settled ropes stop simulating and redrawing until a pinned end or attachment moves, the rope is grabbed, or a setting changes.
- **Render modes** (`render_mode`): `PIXEL` (default, unchanged), `LINE` (smooth strip `line_width` wide, `rope_texture` tiled along it) and `SEGMENT_SPRITES` (`rope_texture` once per segment, for chains and beads); `texture_modulate` tints textures.
- **Live editor preview** (`editor_preview`, on by default): the rope sags and hangs in the 2D viewport as it will at runtime, then sleeps.
- **Point API**: `rope_length` (settable at runtime for winches and climbing), `get_point()`, `get_points()`, `get_point_count()`, `get_point_velocity()`, `add_point_velocity()`, `get_closest_point_index()`, `get_stretch_ratio()`, `get_current_length()`, plus the `state_changed(new_state)` signal.
- Examples: **Rigid Bodies** (wrecking ball on a chain, crates on pixel and textured ropes, a sign on two ropes), **Rope Swing** (a CharacterBody2D swinging from rope to rope, climbing with W/S, with an autopilot) and **Stress Test** (100 ropes x 50 segments with a mouse brush, render-mode keys and a sleep toggle).
- `tests/perf_bench.gd` (many-rope timing) and 14 new unit tests (`tests/unit/test_pixel_rope_features.gd`).

### Changed
- Damping is applied once per frame instead of per substep (same total amount). Per substep, the velocity cut fell below float precision about 1500 px from the world origin, and ropes there never stopped swinging. Trajectories differ slightly from 3.1.1, so the optional `tests/native_rope_bench.gd` sim parity check against the unused Rust prototype now reports a mismatch (rasterization parity still passes).

## [3.1.1] - 2026-12-11

### Fixed
- The addon folder now carries its MPL-2.0 `LICENSE.md`, so ZIP downloads include the license.
- The unused native Rust prototype (`LRDRopeSim` GDExtension, about 6 MB of Windows/Linux binaries) no longer ships inside `addons/lrd_pixel_rope_physics/`. Projects on macOS, web and Android no longer get GDExtension load errors. It moved to `native/godot/`, outside the addon, and is only used by `tests/native_rope_bench.gd`.
- README hero image `docs/preview.gif` was missing; it is now a short capture of the Basic Ropes example.
- The README upgrade note now names the real 2.x folder (`addons/pixel_rope/`).
- Contributing and install links point to `Lost-Rabbit-Digital/lrd_pixel_rope_physics` instead of the old repo name.
- The minimum Godot version is 4.4 everywhere (plugin.cfg, README, docs). The addon uses no 4.5+ APIs; it is developed and tested on 4.7.

### Changed
- `git archive` / GitHub ZIP downloads now also leave out `native/`, the dev-only `addons/lrd_profiler_debugger/`, and the repo's agent and changelog files.
- README: added a "More from Lost Rabbit Digital" section.

### Added
- `CHANGELOG.md`, `AGENTS.md` and `CLAUDE.md`.

## Earlier versions

See the [git history](https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/commits/main).

[3.2.1]: https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/commits/main
[3.2.0]: https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/commits/main
[3.1.1]: https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/commits/main
