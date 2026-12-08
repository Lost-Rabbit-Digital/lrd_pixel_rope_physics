//! LRDRopeSim: PixelRope's Verlet simulation and pixel-path rasterizer as a GDExtension class
//! (measurement prototype). The math lives in `sim.rs` with no engine types, so `cargo test`
//! covers it; this file is the Godot surface and the collision queries.

pub mod sim;

use godot::classes::{CircleShape2D, PhysicsDirectSpaceState2D, PhysicsShapeQueryParameters2D, RectangleShape2D};
use godot::prelude::*;
use sim::{Params, Rope, RopeState, V2};
use std::time::Instant;

struct RopeSimExtension;

#[gdextension]
unsafe impl ExtensionLibrary for RopeSimExtension {}

#[inline]
fn v2(v: Vector2) -> V2 {
    V2::new(v.x, v.y)
}

#[inline]
fn gv(v: V2) -> Vector2 {
    Vector2::new(v.x, v.y)
}

fn packed(src: &[V2]) -> PackedVector2Array {
    let mut a = PackedVector2Array::new();
    a.resize(src.len());
    for (d, s) in a.as_mut_slice().iter_mut().zip(src) {
        *d = gv(*s);
    }
    a
}

/// One PixelRope's simulation. Set the exported-property mirrors, call `init_rope(start, end)`,
/// then `step(delta, space)` once per physics frame. Pinned anchors follow
/// `set_anchor_targets`; dynamic anchors can be read back with `get_start_position` /
/// `get_end_position`.
///
/// Collisions: `step` runs PixelRope's broad + narrow queries itself on `space` with reused
/// query objects. To keep the queries in GDScript instead, call `begin_frame`, query using
/// `get_points` / `get_old_points` / `get_inv_masses`, pass contacts to `set_contacts`, then
/// `finish_frame(colliding)`.
#[derive(GodotClass)]
#[class(base = RefCounted, init)]
pub struct LRDRopeSim {
    #[var]
    #[init(val = 100)]
    segment_count: i32,
    #[var]
    #[init(val = 5.0)]
    segment_length: f64,
    #[var]
    #[init(val = Vector2::new(0.0, 980.0))]
    gravity: Vector2,
    #[var]
    #[init(val = 0.98)]
    damping: f64,
    #[var]
    #[init(val = 1)]
    iterations: i32,
    #[var]
    #[init(val = 20)]
    physics_substeps: i32,
    #[var]
    #[init(val = 2.0)]
    max_stretch_factor: f64,
    #[var]
    dynamic_start_anchor: bool,
    #[var]
    #[init(val = true)]
    dynamic_end_anchor: bool,
    #[var]
    #[init(val = 1.0)]
    anchor_mass: f64,
    #[var]
    anchor_jitter: f64,
    #[var]
    anchor_gravity: Vector2,
    #[var]
    #[init(val = true)]
    enable_collisions: bool,
    #[var]
    #[init(val = 1)]
    collision_mask: i64,
    #[var]
    #[init(val = 0.3)]
    collision_bounce: f64,
    #[var]
    #[init(val = 0.7)]
    collision_friction: f64,
    #[var]
    #[init(val = 4.0)]
    collision_radius: f64,
    /// Microseconds the last `step` took, and the collision-query part of it.
    #[var]
    last_step_usec: i64,
    #[var]
    last_detect_usec: i64,
    /// Engine queries issued by the last `step` (broad + narrow).
    #[var]
    last_queries: i32,

    rope: Rope,
    frame: Option<sim::Frame>,
    circle: Option<Gd<CircleShape2D>>,
    circle_query: Option<Gd<PhysicsShapeQueryParameters2D>>,
    broad: Option<Gd<RectangleShape2D>>,
    broad_query: Option<Gd<PhysicsShapeQueryParameters2D>>,
    applied_radius: f32,
    /// get_rest_info keys, built once (a `&str` key would allocate a String per lookup).
    key_point: Variant,
    key_normal: Variant,
    cells: Vec<V2>,
    tris: Vec<V2>,
}

impl LRDRopeSim {
    fn params(&self) -> Params {
        Params {
            segment_length: self.segment_length,
            gravity: v2(self.gravity),
            damping: self.damping,
            iterations: self.iterations,
            physics_substeps: self.physics_substeps,
            max_stretch_factor: self.max_stretch_factor,
            dynamic_start_anchor: self.dynamic_start_anchor,
            dynamic_end_anchor: self.dynamic_end_anchor,
            anchor_mass: self.anchor_mass,
            anchor_jitter: self.anchor_jitter,
            anchor_gravity: v2(self.anchor_gravity),
            enable_collisions: self.enable_collisions,
            collision_bounce: self.collision_bounce,
            collision_friction: self.collision_friction,
            collision_radius: self.collision_radius,
        }
    }

    fn ensure_queries(&mut self) {
        if self.circle_query.is_some() {
            return;
        }
        let circle = CircleShape2D::new_gd();
        let mut q = PhysicsShapeQueryParameters2D::new_gd();
        q.set_shape(&circle);
        let broad = RectangleShape2D::new_gd();
        let mut bq = PhysicsShapeQueryParameters2D::new_gd();
        bq.set_shape(&broad);
        self.circle = Some(circle);
        self.circle_query = Some(q);
        self.broad = Some(broad);
        self.broad_query = Some(bq);
        self.applied_radius = f32::NAN;
        self.key_point = GString::from("point").to_variant();
        self.key_normal = GString::from("normal").to_variant();
    }

    /// `_detect_collisions`, with one reused circle query and one reused box query.
    fn detect(&mut self, space: &mut Gd<PhysicsDirectSpaceState2D>) -> bool {
        self.ensure_queries();
        let radius = self.collision_radius as f32;
        let mask = self.collision_mask as u32;
        let (Some(circle), Some(q), Some(broad), Some(bq)) =
            (&mut self.circle, &mut self.circle_query, &mut self.broad, &mut self.broad_query)
        else {
            return false;
        };
        // Only touch the shape when the radius changes: each set is a physics-server update.
        if radius != self.applied_radius {
            circle.set_radius(radius);
            q.set_margin(radius);
            self.applied_radius = radius;
        }
        q.set_collision_mask(mask);
        bq.set_collision_mask(mask);

        let (center, size) = self.rope.broad_box(self.collision_radius);
        broad.set_size(gv(size));
        bq.set_transform(Transform2D::from_cols(Vector2::new(1.0, 0.0), Vector2::new(-0.0, 1.0), gv(center)));
        self.last_queries = 1;
        if space.intersect_shape_ex(&*bq).max_results(1).done().is_empty() {
            return false;
        }

        let mut found = false;
        let r = &mut self.rope;
        for i in 0..r.points.len() {
            if r.inv_masses[i] == 0.0 {
                continue;
            }
            q.set_transform(Transform2D::from_cols(Vector2::new(1.0, 0.0), Vector2::new(-0.0, 1.0), gv(r.points[i])));
            self.last_queries += 1;
            let info = space.get_rest_info(&*q);
            if info.is_empty() {
                continue;
            }
            let (Ok(pt), Ok(n)) = (
                info.get_or_nil(&self.key_point).try_to::<Vector2>(),
                info.get_or_nil(&self.key_normal).try_to::<Vector2>(),
            ) else {
                continue;
            };
            r.contact_points[i] = v2(pt);
            r.contact_normals[i] = v2(n);
            r.has_contact[i] = 1;
            found = true;
        }
        found
    }
}

#[godot_api]
impl LRDRopeSim {
    /// `_init_rope`: a straight rope of `segment_count` segments between the anchors.
    #[func]
    fn init_rope(&mut self, start: Vector2, end: Vector2) {
        let p = self.params();
        self.rope.segments = self.segment_count.max(1) as usize;
        self.rope.start_anchor = v2(start);
        self.rope.end_anchor = v2(end);
        self.rope.init(&p);
    }

    /// `reset_rope`: straight again between the current anchor positions.
    #[func]
    fn reset_rope(&mut self) {
        let p = self.params();
        self.rope.init(&p);
    }

    #[func]
    fn break_rope(&mut self) {
        self.rope.state = RopeState::Broken;
    }

    /// Where pinned (non-dynamic) anchors are held; mirrors the anchor nodes' global_position.
    #[func]
    fn set_anchor_targets(&mut self, start: Vector2, end: Vector2) {
        self.rope.start_anchor = v2(start);
        self.rope.end_anchor = v2(end);
    }

    #[func]
    fn seed(&mut self, seed: i64) {
        self.rope.seed(seed as u64);
    }

    #[func]
    fn set_grabbed_index(&mut self, index: i32) {
        self.rope.grabbed_index = index as i64;
    }

    /// One physics frame (PixelRope._physics_process minus input and node sync).
    /// Collision queries run on `space` when collisions are on and it is non-null.
    /// Returns the rope state (0 normal, 1 stretched, 2 broken).
    #[func]
    fn step(&mut self, delta: f64, mut space: Option<Gd<PhysicsDirectSpaceState2D>>) -> i32 {
        let t0 = Instant::now();
        let p = self.params();
        self.last_queries = 0;
        self.last_detect_usec = 0;
        let Some(f) = self.rope.begin_frame(&p, delta) else {
            self.last_step_usec = t0.elapsed().as_micros() as i64;
            return self.rope.state as i32;
        };
        let colliding = match (space.as_mut(), p.enable_collisions) {
            (Some(s), true) => {
                let td = Instant::now();
                let c = self.detect(s);
                self.last_detect_usec = td.elapsed().as_micros() as i64;
                c
            }
            _ => false,
        };
        let st = self.rope.finish_frame(&p, &f, colliding);
        self.last_step_usec = t0.elapsed().as_micros() as i64;
        st as i32
    }

    /// Steps `frames` times (benchmarks; no per-frame call overhead).
    #[func]
    fn step_many(&mut self, frames: i32, delta: f64, space: Option<Gd<PhysicsDirectSpaceState2D>>) -> i32 {
        let mut st = self.rope.state as i32;
        for _ in 0..frames {
            st = self.step(delta, space.clone());
        }
        st
    }

    /// First half of a frame when collision queries stay in GDScript. Returns false if the
    /// frame stops here (broken, or delta <= 0). Clears the previous contacts.
    #[func]
    fn begin_frame(&mut self, delta: f64) -> bool {
        let p = self.params();
        self.frame = self.rope.begin_frame(&p, delta);
        self.frame.is_some()
    }

    /// Contacts for this frame, parallel to the points (has_contact: 1 = use this contact).
    #[func]
    fn set_contacts(&mut self, points: PackedVector2Array, normals: PackedVector2Array, has_contact: PackedByteArray) {
        let n = self.rope.points.len();
        let (a, b, c) = (points.as_slice(), normals.as_slice(), has_contact.as_slice());
        if a.len() < n || b.len() < n || c.len() < n {
            godot_error!("LRDRopeSim.set_contacts: arrays shorter than the point count");
            return;
        }
        for i in 0..n {
            self.rope.contact_points[i] = v2(a[i]);
            self.rope.contact_normals[i] = v2(b[i]);
            self.rope.has_contact[i] = c[i];
        }
    }

    /// Second half of a frame (substeps, NaN reset, anchor sync, stretch state).
    #[func]
    fn finish_frame(&mut self, colliding: bool) -> i32 {
        let p = self.params();
        if let Some(f) = self.frame.take() {
            self.rope.finish_frame(&p, &f, colliding);
        }
        self.rope.state as i32
    }

    #[func]
    fn get_state(&self) -> i32 {
        self.rope.state as i32
    }

    /// True if the last frame went non-finite and the rope was re-initialized.
    #[func]
    fn was_reset(&self) -> bool {
        self.rope.was_reset
    }

    #[func]
    fn get_points(&self) -> PackedVector2Array {
        packed(&self.rope.points)
    }

    #[func]
    fn get_old_points(&self) -> PackedVector2Array {
        packed(&self.rope.old)
    }

    #[func]
    fn get_inv_masses(&self) -> PackedFloat32Array {
        PackedFloat32Array::from(self.rope.inv_masses.as_slice())
    }

    #[func]
    fn get_point_count(&self) -> i32 {
        self.rope.points.len() as i32
    }

    #[func]
    fn get_start_position(&self) -> Vector2 {
        gv(self.rope.start_anchor)
    }

    #[func]
    fn get_end_position(&self) -> Vector2 {
        gv(self.rope.end_anchor)
    }

    /// `LineAlgorithms.rasterize_path` on any points: cell coordinates.
    /// `algorithm` is LineAlgorithms.LineAlgorithmType (0 Bresenham, 1 DDA).
    #[func]
    fn rasterize_path(&mut self, points: PackedVector2Array, pixel_size: i32, algorithm: i32, pixel_perfect: bool) -> PackedVector2Array {
        let src: Vec<V2> = points.as_slice().iter().map(|v| v2(*v)).collect();
        sim::rasterize_path(&src, pixel_size, algorithm == 1, pixel_perfect, &mut self.cells);
        packed(&self.cells)
    }

    /// The rope's own path as cell coordinates.
    #[func]
    fn rasterize(&mut self, pixel_size: i32, algorithm: i32, pixel_perfect: bool) -> PackedVector2Array {
        sim::rasterize_path(&self.rope.points, pixel_size, algorithm == 1, pixel_perfect, &mut self.cells);
        packed(&self.cells)
    }

    /// `_draw_pixel_path`'s triangle array for the rope's own points (global space), ready for
    /// RenderingServer.canvas_item_add_triangle_array.
    #[func]
    fn build_triangles(&mut self, pixel_size: i32, pixel_spacing: i32, algorithm: i32, pixel_perfect: bool) -> PackedVector2Array {
        sim::rasterize_path(&self.rope.points, pixel_size, algorithm == 1, pixel_perfect, &mut self.cells);
        sim::cells_to_triangles(&self.cells, pixel_size, pixel_spacing, &mut self.tris);
        packed(&self.tris)
    }

    /// Triangles for arbitrary cells (parity checks of the triangle step alone).
    #[func]
    fn cells_to_triangles(&mut self, cells: PackedVector2Array, pixel_size: i32, pixel_spacing: i32) -> PackedVector2Array {
        let src: Vec<V2> = cells.as_slice().iter().map(|v| v2(*v)).collect();
        sim::cells_to_triangles(&src, pixel_size, pixel_spacing, &mut self.tris);
        packed(&self.tris)
    }
}
