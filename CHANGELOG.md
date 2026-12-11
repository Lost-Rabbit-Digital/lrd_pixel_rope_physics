# Changelog

All notable changes to LRD Pixel Rope Physics (PixelRope) are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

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

[3.2.0]: https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/commits/main
[3.1.1]: https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/commits/main
