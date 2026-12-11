# Changelog

All notable changes to LRD Pixel Rope Physics (PixelRope) are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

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

[3.1.1]: https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/commits/main
