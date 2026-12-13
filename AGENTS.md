# AGENTS.md: lrd_pixel_rope_physics (PixelRope)

Guide for coding agents (Claude Code reads it through `CLAUDE.md`). User-facing docs: [`README.md`](README.md) and `docs/`.

## What this repo is

**LRD Pixel Rope Physics**, a free Godot 2D plugin: `PixelRope` (Verlet rope, collisions, grabbing, breaking,
Bresenham/DDA pixel drawing) and `RopeAnchor` nodes, plus a 2D toolbar button that drags out new ropes in the editor.
The repo root is also the demo/test project.

| Path | What it is |
| --- | --- |
| `addons/lrd_pixel_rope_physics/pixel_rope.gd` | `class_name PixelRope`: simulation, collisions, grab/break, drawing |
| `addons/lrd_pixel_rope_physics/rope_anchor.gd` | `class_name RopeAnchor`: anchor node, emits `position_changed` |
| `addons/lrd_pixel_rope_physics/line_algorithms.gd` | `class_name LineAlgorithms`: Bresenham / DDA rasterizing |
| `addons/lrd_pixel_rope_physics/plugin.gd`, `rope_creation_tool.gd` | Editor plugin and the toolbar rope-drawing tool (undoable) |
| `addons/lrd_pixel_rope_physics/plugin.cfg` | Name, `version`, `min_godot_version="4.4"` |
| `addons/lrd_pixel_rope_physics/SKILL.md` | The agent guide that ships with the addon (linked from the README). Keep its examples in step with the API and run them when you change a public property or method |
| `addons/lrd_pixel_rope_physics/examples/` | Example scenes; `demo_menu.gd` is autoloaded as `PauseMenu` by this repo's `project.godot` only. Ships with the addon |
| `tests/unit/` | gdUnit4 suites (`addons/gdUnit4/` is vendored) |
| `native/lrd_rope_sim/` | Unused Rust prototype (`LRDRopeSim`); `native/godot/` holds its `.gdextension` and built binaries |
| `tests/native_rope_bench.gd` | Parity + timing bench of PixelRope vs `LRDRopeSim`; the only user of `native/`. Sim parity fails since 3.2 (damping moved to once per frame); raster parity still holds |
| `tests/perf_bench.gd` | Many-rope timing (100 x 50 by default): awake, sleeping, 8 substeps, rasterization |
| `media/` | Asset Store screenshots and GIF (export-ignored), rendered from the examples with `--write-movie` |
| `addons/lrd_profiler_debugger/` | Vendored dev-only profiler, autoloaded by `project.godot`; never shipped |
| `.gitattributes` | Export rules: the GitHub ZIP holds only `addons/lrd_pixel_rope_physics/` |

## Commands

```bash
GODOT=D:/Godot/GodotSteam47/Godot_v4.7-stable_win64_console.exe   # any Godot 4.7 binary
$GODOT --headless --path . --import                               # once after cloning or moving files
$GODOT --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode -c
$GODOT --headless --path . -s res://tests/native_rope_bench.gd -- --quick   # optional; needs native/godot/bin
$GODOT --headless --path . -s res://tests/perf_bench.gd [-- --ropes=100 --segments=50 --no-collisions]
$GODOT --path . --resolution 1280x720 --fixed-fps 30 --write-movie <abs>/f.png --quit-after N <scene>  # media frames
```

The unit run must end `0 errors | 0 failures`. The "simulation became non-finite" warning in
`test_non_finite_points_reset_the_rope` is expected. CI (`.github/workflows/ci.yml`) is manual-only: test locally.

## Pitfalls

1. **Nothing outside `addons/lrd_pixel_rope_physics/` ships.** Never put a `.gdextension`, binaries or dev tools in the
   addon folder: a `.gdextension` without a library for the user's platform (macOS, web, Android) errors on load.
   When adding root files or folders, add them to `.gitattributes` as `export-ignore`.
2. **Godot 4.4 compatibility for the addon.** No 4.5+ APIs or syntax (`@abstract`, variadic functions, etc.) in
   `addons/lrd_pixel_rope_physics/`. Tests, examples and the demo project are developed on 4.7.
3. **Global class names** `PixelRope`, `RopeAnchor`, `LineAlgorithms` are public API; renaming them breaks user scenes.
   Scenes reference scripts by UID, so keep the `.uid` files next to scripts when moving them (`git mv` both).
4. **No links or promo in runtime nodes.** Cross-promotion belongs in the README only.
5. If `native/godot/` moves, update `lrd_rope_sim.gdextension` paths and re-run `--import`
   (`.godot/extension_list.cfg` is a local cache and errors once on the stale path).

## Releasing

Bump `version` in `plugin.cfg`, the version badge in `docs/documentation.md`, and add a `CHANGELOG.md` entry.

Example scenes for new features build their content in a script (`examples/<name>/<name>_demo.gd`) and are listed in
`demo_menu.gd`. Coupled rigid bodies: `pull_attached_bodies` applies impulses with the body's effective mass at the
attachment point, shared between ropes on the same body (`_pixel_rope_couplings` metadata).
