# PixelRope

A high-performance, pixel-perfect rope simulation plugin for Godot 4.4+, featuring realistic physics, customizable rendering, and interactive anchors.

**Requires Godot 4.4+** (developed and tested on 4.7; the example scenes are saved with 4.7)

[![Discord](https://img.shields.io/badge/Discord-Join%20Server-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/Y7caBf7gBj)

<p align="center">
  <img src="docs/preview.gif" alt="PixelRope Demo" width="600"/>
</p>
<p align="center">
  <img src="media/screenshot_rigid_bodies.png" alt="Ropes and a chain pulling rigid bodies" width="400"/>
  <img src="media/screenshot_stress_test.png" alt="100 ropes x 50 segments" width="400"/>
</p>

---

## Features

- **Pixel-perfect rendering** with multiple line algorithms (Bresenham and DDA), or smooth / textured lines and per-segment sprites (chains, beads)
- **Stable Verlet physics** with substeps and optional long-range tethers, so long or loaded ropes don't stretch or jitter
- **Two-way coupling with bodies**: tie an end to a `RigidBody2D` and the rope pulls it (it hangs, swings and spins); tie it to a `CharacterBody2D` and the player swings on it
- **Winches and climbing**: change `rope_length` or `segment_count` at runtime without the rope snapping
- **Interactive ropes** with grabbing, breaking, dynamic anchors, and signals (`rope_broken`, `rope_grabbed`, `rope_released`, `state_changed`, `sleeping_changed`)
- **Collision detection** with the environment on any `collision_mask`
- **Crowds of ropes**: settled ropes sleep and cost nothing until touched (100 ropes x 50 segments included as an example)
- **Live editor preview**: ropes sag and hang in the 2D viewport while you place them
- **Pure GDScript**: works on every platform Godot exports to, including web and mobile

---

## Install

1. Copy `addons/lrd_pixel_rope_physics/` into your project:
   ```
   your_project/
   └── addons/
       └── lrd_pixel_rope_physics/
           ├── plugin.cfg
           ├── plugin.gd
           ├── pixel_rope.gd
           ├── rope_anchor.gd
           ├── line_algorithms.gd
           ├── rope_creation_tool.gd
           ├── icons/
           └── examples/
   ```
2. **Project → Project Settings → Plugins** → enable **LRD Pixel Rope Physics**

Using a coding agent? [`addons/lrd_pixel_rope_physics/SKILL.md`](addons/lrd_pixel_rope_physics/SKILL.md) teaches it this addon's API.

> Upgrading from 2.x: the folder moved from `addons/pixel_rope/` to `addons/lrd_pixel_rope_physics/` and the scripts now sit at its root (`scripts/components/rope_node.gd` is now `pixel_rope.gd`). Delete the old folder, copy in the new one, and re-enable the plugin. Scenes find the scripts again by UID.

---

## Usage

Add a **PixelRope** node from the Add Node dialog, or turn on the rope button in the 2D editor toolbar and click and drag in the 2D view to draw one (Ctrl+Z undoes it). Move the `StartAnchor` and `EndAnchor` children to place the ends.

```gdscript
# Create a rope
var rope = PixelRope.new()

# Configure basic properties
rope.segment_count = 50
rope.segment_length = 5.0
rope.pixel_size = 4
rope.rope_color = Color(0.8, 0.6, 0.2)

# Add to scene
add_child(rope)

# Position the anchors
rope.start_position = Vector2(100, 100)
rope.end_position = Vector2(300, 300)
```

Tie an end to a body, and reel the rope in at runtime:

```gdscript
rope.end_attachment = $Crate            # a RigidBody2D: the rope pulls it, it swings
rope.end_attachment_offset = Vector2(0, -16)
rope.long_range_tethers = true          # no stretching under load
rope.render_mode = PixelRope.RenderMode.SEGMENT_SPRITES
rope.rope_texture = preload("res://chain_link.png")

func _physics_process(delta):
    rope.rope_length -= 40.0 * delta    # winch
```

For many decorative ropes, set `sleep_velocity` (e.g. 5) so settled ropes stop simulating.

---

## Example Scenes

The examples live in `addons/lrd_pixel_rope_physics/examples/`. Open the repo root in Godot to run them; Escape or P opens a menu to switch between them.

| Scene | Description |
|---|---|
| Basic ropes | The basics side by side: taut and slack ropes, a free end, a weight, a rope draped over a box, big pixels and a smooth line; drag any of them |
| Dynamic bridge | Rigid-body planks joined by coupled ropes; sags and bounces under a walker and falling crates, tinted by tension, snaps under an iron weight |
| Dynamic lights | Lanterns swinging on ropes in a dark room; PointLight2D shadows from the room and from the ropes themselves |
| Grappling hook | Fire a hook at the ceiling with the mouse, swing, reel in/out with `rope_length`, let go and fire again |
| Pulley system | A counterweight lifting a crate over a wheel and a 2:1 block and tackle with a winch (pulley runs coupled in the example script) |
| Rigid bodies | Wrecking ball on a chain, crates and a sign hanging from ropes (two-way coupling) |
| Rope swing | A CharacterBody2D swinging from rope to rope and climbing (W/S) |
| Stress test | 100 ropes x 50 segments with sleeping; stir them with the mouse |
| Technical playground | Every rope setting live from a panel or hotkeys (render mode, algorithm, segments, substeps, gravity, tethers, sleeping, break point), with a debug view of the points |
| Towing & winching | A truck towing a car over a hill and a crane winch lifting a crate, ropes tinted by tension |

---

## Documentation

Comprehensive documentation is available:

- [Getting Started](docs/getting_started.md) - Installation and basic setup
- [API Reference](docs/api_reference.md) - Complete reference for all classes, methods, and properties
- [Configuration Guide](docs/configuration.md) - Detailed configuration options
- [Advanced Usage](docs/advanced_usage.md) - In-depth technical details
- [Example Scenes](docs/examples.md) - What each example scene shows and how it is built
- [Performance Optimization](docs/performance.md) - Tips for maximum performance
- [Troubleshooting Guide](docs/troubleshooting.md) - Solutions for common issues

---

## Contributing

Contributions are welcome! Check the [GitHub issues](https://github.com/Lost-Rabbit-Digital/lrd_pixel_rope_physics/issues) or submit pull requests.

---

## Credits

Made by [Lost Rabbit Digital](https://github.com/Lost-Rabbit-Digital) · [Discord](https://discord.gg/Y7caBf7gBj)

- [Boden McHale](https://www.bodenmchale.com/) - Programming and Design

### Feature Requests

- **Tangle System** - [@smitner.studio](https://bsky.app/profile/smitner.studio/post/3ljiul5ioqc2o)
- **Collision System** - [@atropos148.bsky.social](https://bsky.app/profile/atropos148.bsky.social/post/3ljhccxiiyc2g)
- **Elastic System** - [@brinegame.bsky.social](https://bsky.app/profile/brinegame.bsky.social/post/3ljgyh6d5lc2x)

MPL-2.0 — see [LICENSE](LICENSE.md)

---

## AI Disclosure

Parts of this project, including code and documentation, were written with the help of AI tools (such as Claude). All AI-assisted work has been reviewed and tested by a human before release.

---

## More from Lost Rabbit Digital

- [PixelRope on itch.io](https://lost-rabbit-digital.itch.io/pixelrope): this addon as a ready-to-open demo project; buying it supports development (the code here stays free)
- [LRD NPC Bundle](https://lost-rabbit-digital.itch.io/lrd-npc-bundle): 3D NPCs that climb, vault, queue and do jobs (Godot 4.7+, paid)
- [LRD Living World Bundle](https://lost-rabbit-digital.itch.io/lrd-living-world-bundle): 64 km open-world terrain with wildlife (Godot 4.7+, paid)
- [All our Godot tools on itch.io](https://lost-rabbit-digital.itch.io)
- [Spud Customs on Steam](https://store.steampowered.com/app/3291880/): our game, made with Godot
