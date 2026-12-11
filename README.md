# PixelRope

A high-performance, pixel-perfect rope simulation plugin for Godot 4.4+, featuring realistic physics, customizable rendering, and interactive anchors.

**Requires Godot 4.4+** (developed and tested on 4.7; the example scenes are saved with 4.7)

[![Discord](https://img.shields.io/badge/Discord-Join%20Server-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/Y7caBf7gBj)

<p align="center">
  <img src="docs/preview.gif" alt="PixelRope Demo" width="600"/>
</p>

---

## Features

- **Pixel-perfect rendering** with multiple line algorithms (Bresenham and DDA)
- **Realistic physics** with verlet integration
- **ECS-friendly** design for optimal performance
- **Interactive ropes** with grabbing, breaking, and dynamic anchors
- **Visual customization** with adjustable pixel size, spacing, and colors
- **Collision detection** with environment objects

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

---

## Example Scenes

The examples live in `addons/lrd_pixel_rope_physics/examples/`. Open the repo root in Godot to run them; Escape or P opens a menu to switch between them.

| Scene | Description |
|---|---|
| Basic rope | Simple rope configuration |
| Dynamic bridges | Bridge construction with rope physics |
| Grappling hooks | Hook and swing mechanics |
| Pulley systems | Rope-based pulley setups |
| Towing mechanics | Attach and tow objects |
| Dynamic lighting | Ropes with lighting effects |

---

## Documentation

Comprehensive documentation is available:

- [Getting Started](docs/getting_started.md) - Installation and basic setup
- [API Reference](docs/api_reference.md) - Complete reference for all classes, methods, and properties
- [Configuration Guide](docs/configuration.md) - Detailed configuration options
- [Advanced Usage](docs/advanced_usage.md) - In-depth technical details
- [Example Implementations](docs/examples.md) - Common use case implementations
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

- [LRD NPC Bundle](https://lost-rabbit-digital.itch.io/lrd-npc-bundle): 3D NPCs that climb, vault, queue and do jobs (Godot 4.7+, paid)
- [LRD Living World Bundle](https://lost-rabbit-digital.itch.io/lrd-living-world-bundle): 64 km open-world terrain with wildlife (Godot 4.7+, paid)
- [All our Godot tools on itch.io](https://lost-rabbit-digital.itch.io)
- [Spud Customs on Steam](https://store.steampowered.com/app/3291880/): our game, made with Godot
