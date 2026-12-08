//! PixelRope's Verlet simulation and pixel-path rasterizer on flat arrays, with no engine types.
//!
//! Precision mirrors the GDScript version so results match bit for bit: `Vector2` math is f32,
//! GDScript `float` is f64, and `Vector2 * float` rounds the float to f32 first. Operation
//! order follows `pixel_rope.gd` / `line_algorithms.gd` line for line; do not "simplify" an
//! expression here without checking the GDScript it mirrors.

/// Godot's `Vector2` (32-bit components).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(C)]
pub struct V2 {
    pub x: f32,
    pub y: f32,
}

impl V2 {
    pub const ZERO: V2 = V2 { x: 0.0, y: 0.0 };

    #[inline]
    pub const fn new(x: f32, y: f32) -> V2 {
        V2 { x, y }
    }
    #[inline]
    pub fn add(self, o: V2) -> V2 {
        V2::new(self.x + o.x, self.y + o.y)
    }
    #[inline]
    pub fn sub(self, o: V2) -> V2 {
        V2::new(self.x - o.x, self.y - o.y)
    }
    /// `Vector2 * float` in GDScript: the f64 is rounded to f32, then multiplied.
    #[inline]
    pub fn scale(self, s: f64) -> V2 {
        self.mul(s as f32)
    }
    #[inline]
    pub fn mul(self, s: f32) -> V2 {
        V2::new(self.x * s, self.y * s)
    }
    #[inline]
    pub fn dot(self, o: V2) -> f32 {
        self.x * o.x + self.y * o.y
    }
    #[inline]
    pub fn length_squared(self) -> f32 {
        self.x * self.x + self.y * self.y
    }
    #[inline]
    pub fn length(self) -> f32 {
        (self.x * self.x + self.y * self.y).sqrt()
    }
    /// `Vector2.distance_to`: sqrt((x - o.x)^2 + (y - o.y)^2).
    #[inline]
    pub fn distance_to(self, o: V2) -> f32 {
        let dx = self.x - o.x;
        let dy = self.y - o.y;
        (dx * dx + dy * dy).sqrt()
    }
    #[inline]
    pub fn is_finite(self) -> bool {
        self.x.is_finite() && self.y.is_finite()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RopeState {
    Normal = 0,
    Stretched = 1,
    Broken = 2,
}

/// PixelRope's physics exports. Defaults are the GDScript export defaults.
#[derive(Clone, Copy, Debug)]
pub struct Params {
    pub segment_length: f64,
    pub gravity: V2,
    pub damping: f64,
    pub iterations: i32,
    pub physics_substeps: i32,
    pub max_stretch_factor: f64,
    pub dynamic_start_anchor: bool,
    pub dynamic_end_anchor: bool,
    pub anchor_mass: f64,
    pub anchor_jitter: f64,
    pub anchor_gravity: V2,
    pub enable_collisions: bool,
    pub collision_bounce: f64,
    pub collision_friction: f64,
    pub collision_radius: f64,
}

impl Default for Params {
    fn default() -> Self {
        Params {
            segment_length: 5.0,
            gravity: V2::new(0.0, 980.0),
            damping: 0.98,
            iterations: 1,
            physics_substeps: 20,
            max_stretch_factor: 2.0,
            dynamic_start_anchor: false,
            dynamic_end_anchor: true,
            anchor_mass: 1.0,
            anchor_jitter: 0.0,
            anchor_gravity: V2::ZERO,
            enable_collisions: true,
            collision_bounce: 0.3,
            collision_friction: 0.7,
            collision_radius: 4.0,
        }
    }
}

pub const MIN_SEGMENT_LENGTH: f64 = 0.01;

/// Per-frame factors computed by `begin_frame` and used by `finish_frame`.
#[derive(Clone, Copy, Debug)]
pub struct Frame {
    pub sub_delta: f64,
    pub velocity_keep: f64,
    pub friction_keep: f64,
}

/// One rope's state (PixelRope's internal arrays).
#[derive(Clone, Debug)]
pub struct Rope {
    pub segments: usize,
    pub points: Vec<V2>,
    pub old: Vec<V2>,
    pub masses: Vec<f32>,
    pub inv_masses: Vec<f32>,
    pub contact_points: Vec<V2>,
    pub contact_normals: Vec<V2>,
    pub has_contact: Vec<u8>,
    pub sweep_forward: bool,
    pub prev_sub_delta: f64,
    pub state: RopeState,
    /// Global positions of the StartAnchor / EndAnchor nodes. Pinned anchors are read from
    /// here each frame; dynamic anchors are written here after each frame.
    pub start_anchor: V2,
    pub end_anchor: V2,
    /// Grabbed point (inverse mass 0), or -1.
    pub grabbed_index: i64,
    /// Set when the last frame went non-finite and the rope was re-initialized.
    pub was_reset: bool,
    rng: u64,
}

impl Default for Rope {
    fn default() -> Self {
        Rope {
            segments: 0,
            points: Vec::new(),
            old: Vec::new(),
            masses: Vec::new(),
            inv_masses: Vec::new(),
            contact_points: Vec::new(),
            contact_normals: Vec::new(),
            has_contact: Vec::new(),
            sweep_forward: true,
            prev_sub_delta: 0.0,
            state: RopeState::Normal,
            start_anchor: V2::ZERO,
            end_anchor: V2::ZERO,
            grabbed_index: -1,
            was_reset: false,
            rng: 0x9E37_79B9_7F4A_7C15,
        }
    }
}

/// `Math::is_equal_approx(double, double)`.
fn is_equal_approx(a: f64, b: f64) -> bool {
    if a == b {
        return true;
    }
    let mut tolerance = 0.00001 * a.abs();
    if tolerance < 0.00001 {
        tolerance = 0.00001;
    }
    (a - b).abs() < tolerance
}

impl Rope {
    pub fn new(segments: usize, start: V2, end: V2, p: &Params) -> Rope {
        let mut r = Rope { segments: segments.max(1), ..Rope::default() };
        r.start_anchor = start;
        r.end_anchor = end;
        r.init(p);
        r
    }

    pub fn seed(&mut self, seed: u64) {
        self.rng = seed ^ 0x9E37_79B9_7F4A_7C15;
        if self.rng == 0 {
            self.rng = 1;
        }
    }

    /// `_init_rope`: a straight rope between the two anchors. Does not reset the sweep
    /// direction (the GDScript doesn't either).
    pub fn init(&mut self, p: &Params) {
        let n = self.segments;
        let count = n + 1;
        self.points.resize(count, V2::ZERO);
        self.old.resize(count, V2::ZERO);
        self.masses.resize(count, 0.0);
        self.inv_masses.resize(count, 0.0);
        self.contact_points.resize(count, V2::ZERO);
        self.contact_normals.resize(count, V2::ZERO);
        self.has_contact.clear();
        self.has_contact.resize(count, 0);

        let start = self.start_anchor;
        let end = self.end_anchor;
        // (end - start) / float(n): Vector2 / float divides by the f32-rounded scalar.
        let nf = n as f64 as f32;
        let d = end.sub(start);
        let step = V2::new(d.x / nf, d.y / nf);
        for i in 0..count {
            let pos = start.add(step.scale(i as f64));
            self.points[i] = pos;
            self.old[i] = pos;
            self.masses[i] = if i == 0 || i == n { p.anchor_mass as f32 } else { 1.0 };
        }
        self.state = RopeState::Normal;
        self.prev_sub_delta = 0.0;
    }

    #[inline]
    fn locked(&self, i: usize, p: &Params) -> bool {
        if i == 0 {
            !p.dynamic_start_anchor
        } else if i == self.segments {
            !p.dynamic_end_anchor
        } else {
            false
        }
    }

    /// Everything `_physics_process` does before collision detection. Returns `None` when the
    /// frame stops there (broken rope or a zero/negative delta).
    pub fn begin_frame(&mut self, p: &Params, delta: f64) -> Option<Frame> {
        self.was_reset = false;
        if self.points.is_empty() || self.state == RopeState::Broken || delta <= 0.0 {
            return None;
        }
        let substeps = p.physics_substeps.max(1);
        let sub_delta = delta / substeps as f64;
        if self.prev_sub_delta > 0.0 && !is_equal_approx(sub_delta, self.prev_sub_delta) {
            self.rescale_velocities(sub_delta / self.prev_sub_delta);
        }
        self.prev_sub_delta = sub_delta;

        let velocity_keep = p.damping.powf(sub_delta * 60.0);
        let friction_keep = (1.0 - p.collision_friction).powf(sub_delta * 60.0);

        self.update_inv_masses(p);
        let n = self.segments;
        if !p.dynamic_start_anchor {
            self.points[0] = self.start_anchor;
        }
        if !p.dynamic_end_anchor {
            self.points[n] = self.end_anchor;
        }
        Some(Frame { sub_delta, velocity_keep, friction_keep })
    }

    /// The substep loop and everything after it in `_physics_process`.
    pub fn finish_frame(&mut self, p: &Params, f: &Frame, colliding: bool) -> RopeState {
        let substeps = p.physics_substeps.max(1);
        for s in 0..substeps {
            self.integrate(p, f.sub_delta, f.velocity_keep, s == 0);
            self.solve_constraints(p);
            if colliding {
                self.resolve_collisions(p, f.friction_keep);
            }
        }
        if !self.points.iter().all(|v| v.is_finite()) {
            self.init(p);
            self.was_reset = true;
            return self.state;
        }
        let n = self.segments;
        if p.dynamic_start_anchor {
            self.start_anchor = self.points[0];
        }
        if p.dynamic_end_anchor {
            self.end_anchor = self.points[n];
        }
        self.check_state(p);
        self.state
    }

    /// A whole frame with contacts already in `contact_*` (or none when `colliding` is false).
    pub fn step(&mut self, p: &Params, delta: f64, colliding: bool) -> RopeState {
        match self.begin_frame(p, delta) {
            Some(f) => self.finish_frame(p, &f, colliding),
            None => self.state,
        }
    }

    fn rescale_velocities(&mut self, ratio: f64) {
        let r = ratio as f32;
        for i in 0..self.points.len() {
            let pt = self.points[i];
            self.old[i] = pt.sub(pt.sub(self.old[i]).mul(r));
        }
    }

    fn update_inv_masses(&mut self, p: &Params) {
        for i in 0..self.points.len() {
            self.inv_masses[i] = if self.locked(i, p) || self.grabbed_index == i as i64 {
                0.0
            } else {
                // 1.0 / _masses[i] in f64, stored back into a PackedFloat32Array.
                (1.0 / self.masses[i] as f64) as f32
            };
        }
    }

    fn rand_range(&mut self, lo: f64, hi: f64) -> f64 {
        // xorshift64*; the GDScript uses the global RNG, so jitter is not bit-comparable.
        let mut x = self.rng;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.rng = x;
        let u = (x.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 11) as f64 / (1u64 << 53) as f64;
        lo + (hi - lo) * u
    }

    fn integrate(&mut self, p: &Params, delta: f64, velocity_keep: f64, apply_jitter: bool) {
        let dt2 = delta * delta;
        let g_step = p.gravity.scale(dt2);
        let ag = if p.anchor_gravity != V2::ZERO { p.anchor_gravity } else { p.gravity };
        let anchor_g_step = ag.scale(dt2);
        let vk = velocity_keep as f32;
        let n = self.segments;
        let jitter = apply_jitter && p.anchor_jitter > 0.0;

        if !jitter {
            // Hot path: no RNG, interior points straight through.
            for i in 0..self.points.len() {
                if self.inv_masses[i] == 0.0 {
                    continue;
                }
                let pos = self.points[i];
                let vel = pos.sub(self.old[i]);
                let g = if i == 0 || i == n { anchor_g_step } else { g_step };
                self.old[i] = pos;
                self.points[i] = pos.add(vel.mul(vk)).add(g);
            }
            return;
        }
        for i in 0..self.points.len() {
            if self.inv_masses[i] == 0.0 {
                continue;
            }
            let pos = self.points[i];
            let mut vel = pos.sub(self.old[i]);
            let is_end = i == 0 || i == n;
            if is_end {
                let j = p.anchor_jitter;
                let jx = self.rand_range(-j, j) as f32;
                let jy = self.rand_range(-j, j) as f32;
                vel = vel.add(V2::new(jx, jy));
            }
            self.old[i] = pos;
            self.points[i] = pos.add(vel.mul(vk)).add(if is_end { anchor_g_step } else { g_step });
        }
    }

    fn solve_constraints(&mut self, p: &Params) {
        let rest = p.segment_length.max(MIN_SEGMENT_LENGTH);
        let n = self.segments;
        let pts = &mut self.points[..];
        let inv = &self.inv_masses[..];
        for _ in 0..p.iterations.max(0) {
            let forward = self.sweep_forward;
            self.sweep_forward = !self.sweep_forward;
            let mut i: isize = if forward { 0 } else { n as isize - 1 };
            let step: isize = if forward { 1 } else { -1 };
            for _ in 0..n {
                let k = i as usize;
                let w1 = inv[k] as f64;
                let w2 = inv[k + 1] as f64;
                let w = w1 + w2;
                if w > 0.0 {
                    let p1 = pts[k];
                    let p2 = pts[k + 1];
                    let diff = p2.sub(p1);
                    let dist = diff.length() as f64;
                    if dist > 0.0001 {
                        let corr = diff.scale((dist - rest) / (dist * w));
                        pts[k] = p1.add(corr.scale(w1));
                        pts[k + 1] = p2.sub(corr.scale(w2));
                    }
                }
                i += step;
            }
        }
    }

    fn resolve_collisions(&mut self, p: &Params, friction_keep: f64) {
        let radius = p.collision_radius;
        for i in 0..self.points.len() {
            if self.has_contact[i] == 0 || self.inv_masses[i] == 0.0 {
                continue;
            }
            let n = self.contact_normals[i];
            let mut pt = self.points[i];
            let depth = radius - pt.sub(self.contact_points[i]).dot(n) as f64;
            if depth <= 0.0 {
                continue;
            }
            let vel = pt.sub(self.old[i]);
            let mut vn = vel.dot(n) as f64;
            let vt = vel.sub(n.scale(vn));
            if vn < 0.0 {
                vn = -vn * p.collision_bounce;
            }
            pt = pt.add(n.scale(depth));
            self.points[i] = pt;
            self.old[i] = pt.sub(vt.scale(friction_keep).add(n.scale(vn)));
        }
    }

    fn check_state(&mut self, p: &Params) {
        let n = self.segments;
        let mut total = 0.0f64;
        for i in 0..n {
            total += self.points[i].distance_to(self.points[i + 1]) as f64;
        }
        let ideal = p.segment_length.max(MIN_SEGMENT_LENGTH) * n as f64;
        let stretch = total / ideal;
        self.state = if stretch >= p.max_stretch_factor {
            RopeState::Broken
        } else if stretch >= p.max_stretch_factor * 0.8 {
            RopeState::Stretched
        } else {
            RopeState::Normal
        };
    }

    /// The broad-phase box `_detect_collisions` queries: (center, size). Clears `has_contact`
    /// first, as the GDScript does.
    pub fn broad_box(&mut self, collision_radius: f64) -> (V2, V2) {
        self.has_contact.iter_mut().for_each(|c| *c = 0);
        let mut pos = self.points[0];
        let mut size = V2::ZERO;
        let mut max_speed = 0.0f64;
        for i in 0..self.points.len() {
            let v = self.points[i];
            // Rect2::expand_to, including its position + size round trip.
            let mut begin = pos;
            let mut end = pos.add(size);
            if v.x < begin.x {
                begin.x = v.x;
            }
            if v.y < begin.y {
                begin.y = v.y;
            }
            if v.x > end.x {
                end.x = v.x;
            }
            if v.y > end.y {
                end.y = v.y;
            }
            pos = begin;
            size = end.sub(begin);
            let s = v.sub(self.old[i]).length_squared() as f64;
            max_speed = if max_speed > s { max_speed } else { s };
        }
        let pad = (collision_radius * 2.0 + max_speed.sqrt() * 2.0) as f32;
        // Rect2::grow
        pos.x -= pad;
        pos.y -= pad;
        size.x += pad * 2.0;
        size.y += pad * 2.0;
        let center = pos.add(size.mul(0.5));
        (center, size)
    }
}

// ---------------------------------------------------------------------------------------------
// Rasterization (line_algorithms.gd rasterize_path + pixel_rope.gd _draw_pixel_path)
// ---------------------------------------------------------------------------------------------

pub const MAX_SEGMENT_CELLS: f32 = 4096.0;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
struct Cell {
    x: i32,
    y: i32,
}

/// `Vector2i(Vector2)`: truncation toward zero.
#[inline]
fn to_cell(v: V2) -> Cell {
    Cell { x: v.x as i32, y: v.y as i32 }
}

#[inline]
fn floor_div(v: V2, ps: f32) -> V2 {
    V2::new((v.x / ps).floor(), (v.y / ps).floor())
}

#[inline]
fn push_cell(out: &mut Vec<V2>, cell: Cell, pixel_perfect: bool) {
    let c = V2::new(cell.x as f32, cell.y as f32);
    let n = out.len();
    if n > 0 && out[n - 1] == c {
        return;
    }
    if pixel_perfect && n >= 2 {
        let a = out[n - 2];
        if (a.x - c.x).abs() == 1.0 && (a.y - c.y).abs() == 1.0 {
            out[n - 1] = c;
            return;
        }
        if a == c {
            out.truncate(n - 1);
            return;
        }
    }
    out.push(c);
}

fn walk_bresenham(from: Cell, to: Cell, out: &mut Vec<V2>, pixel_perfect: bool) {
    let mut x0 = from.x;
    let mut y0 = from.y;
    let dx = (to.x - x0).abs();
    let dy = -(to.y - y0).abs();
    let sx = if x0 < to.x { 1 } else { -1 };
    let sy = if y0 < to.y { 1 } else { -1 };
    let mut err = dx + dy;
    while x0 != to.x || y0 != to.y {
        let e2 = 2 * err;
        if e2 >= dy {
            err += dy;
            x0 += sx;
        }
        if e2 <= dx {
            err += dx;
            y0 += sy;
        }
        push_cell(out, Cell { x: x0, y: y0 }, pixel_perfect);
    }
}

fn walk_dda(from: Cell, to: Cell, out: &mut Vec<V2>, pixel_perfect: bool) {
    let d = V2::new((to.x - from.x) as f32, (to.y - from.y) as f32);
    let steps = (d.x.abs() as f64).max(d.y.abs() as f64) as i64;
    let sf = steps as f64 as f32;
    let inc = V2::new(d.x / sf, d.y / sf);
    let mut p = V2::new(from.x as f32, from.y as f32);
    for _ in 0..steps {
        p = p.add(inc);
        push_cell(out, to_cell(V2::new(p.x.round(), p.y.round())), pixel_perfect);
    }
}

/// `LineAlgorithms.rasterize_path`: one continuous, de-duplicated cell path (cell coordinates,
/// not pixels). `dda` selects LineAlgorithmType.DDA, otherwise Bresenham.
pub fn rasterize_path(points: &[V2], pixel_size: i32, dda: bool, pixel_perfect: bool, out: &mut Vec<V2>) {
    out.clear();
    if points.is_empty() {
        return;
    }
    let ps = pixel_size.max(1) as f64 as f32;
    let mut start = 0;
    while start < points.len() && !points[start].is_finite() {
        start += 1;
    }
    if start == points.len() {
        return;
    }
    let mut prev = to_cell(floor_div(points[start], ps));
    push_cell(out, prev, pixel_perfect);
    for &pt in &points[start + 1..] {
        if !pt.is_finite() {
            continue;
        }
        let fcell = floor_div(pt, ps);
        let cell = to_cell(fcell);
        if cell == prev {
            continue;
        }
        let span = V2::new((fcell.x - prev.x as f32).abs(), (fcell.y - prev.y as f32).abs());
        if (span.x as f64).max(span.y as f64) > MAX_SEGMENT_CELLS as f64 {
            push_cell(out, cell, pixel_perfect);
            prev = cell;
            continue;
        }
        if dda {
            walk_dda(prev, cell, out, pixel_perfect);
        } else {
            walk_bresenham(prev, cell, out, pixel_perfect);
        }
        prev = cell;
    }
}

/// `_draw_pixel_path`'s triangle buffer: two triangles per drawn cell, every
/// `pixel_spacing + 1`th cell, in the same space as the input points.
pub fn cells_to_triangles(cells: &[V2], pixel_size: i32, pixel_spacing: i32, out: &mut Vec<V2>) {
    out.clear();
    let ps = pixel_size.max(1);
    let step = (pixel_spacing + 1).max(1) as usize;
    let size = ps as f64 as f32;
    let right = V2::new(size, 0.0);
    let down = V2::new(0.0, size);
    out.reserve(cells.len().div_ceil(step) * 6);
    let mut j = 0;
    while j < cells.len() {
        let a = cells[j].mul(size);
        let b = a.add(right);
        let c = b.add(down);
        let d = a.add(down);
        out.extend_from_slice(&[a, b, c, a, c, d]);
        j += step;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn params() -> Params {
        Params { enable_collisions: false, ..Params::default() }
    }

    #[test]
    fn hanging_rope_settles_near_rest_length() {
        let p = params();
        let mut r = Rope::new(20, V2::new(0.0, 0.0), V2::new(50.0, 0.0), &p);
        for _ in 0..600 {
            r.step(&p, 1.0 / 60.0, false);
        }
        assert!(r.points.iter().all(|v| v.is_finite()));
        // Start anchor pinned, end hangs below it.
        assert_eq!(r.points[0], V2::ZERO);
        let end = r.points[20];
        assert!(end.y > 80.0, "end should hang down, got {:?}", end);
        let total: f64 = (0..20).map(|i| r.points[i].distance_to(r.points[i + 1]) as f64).sum();
        assert!((total - 100.0).abs() < 5.0, "length {}", total);
        assert_eq!(r.state, RopeState::Normal);
        assert_eq!(r.end_anchor, end);
    }

    #[test]
    fn free_fall_matches_analytic() {
        // Mirrors tests/unit/test_pixel_rope.gd: both ends free, no damping.
        let p = Params {
            damping: 1.0,
            dynamic_start_anchor: true,
            dynamic_end_anchor: true,
            ..params()
        };
        let mut r = Rope::new(4, V2::new(0.0, 0.0), V2::new(40.0, 0.0), &p);
        for _ in 0..30 {
            r.step(&p, 1.0 / 60.0, false);
        }
        for _ in 0..60 {
            r.step(&p, 1.0 / 120.0, false);
        }
        assert!((r.points[2].y - 490.0).abs() < 10.0, "y = {}", r.points[2].y);
    }

    #[test]
    fn overstretched_fixed_rope_breaks_and_stops() {
        let p = Params { dynamic_end_anchor: false, ..params() };
        let mut r = Rope::new(10, V2::new(0.0, 0.0), V2::new(120.0, 0.0), &p);
        assert_eq!(r.step(&p, 1.0 / 60.0, false), RopeState::Broken);
        let before = r.points.clone();
        r.step(&p, 1.0 / 60.0, false);
        assert_eq!(r.points, before);
    }

    #[test]
    fn contact_pushes_point_out() {
        let p = Params { dynamic_end_anchor: false, ..Params::default() };
        let mut r = Rope::new(2, V2::new(0.0, 0.0), V2::new(10.0, 0.0), &p);
        let f = r.begin_frame(&p, 1.0 / 60.0).unwrap();
        // Floor plane at y = 1 under the middle point (normal pointing up).
        r.contact_points[1] = V2::new(5.0, 1.0);
        r.contact_normals[1] = V2::new(0.0, -1.0);
        r.has_contact[1] = 1;
        r.finish_frame(&p, &f, true);
        assert!(r.points[1].y <= 1.0 - 4.0 + 0.5, "y = {}", r.points[1].y);
    }

    #[test]
    fn nan_resets_rope() {
        let p = params();
        let mut r = Rope::new(4, V2::new(0.0, 0.0), V2::new(20.0, 0.0), &p);
        r.points[2] = V2::new(f32::NAN, 0.0);
        r.step(&p, 1.0 / 60.0, false);
        assert!(r.was_reset);
        assert!(r.points.iter().all(|v| v.is_finite()));
    }

    #[test]
    fn bresenham_path_is_connected_and_deduplicated() {
        let pts = [V2::new(0.0, 0.0), V2::new(40.0, 12.0), V2::new(41.0, 13.0), V2::new(0.0, 30.0)];
        let mut out = Vec::new();
        rasterize_path(&pts, 4, false, true, &mut out);
        assert_eq!(out[0], V2::new(0.0, 0.0));
        for w in out.windows(2) {
            assert_ne!(w[0], w[1]);
            assert!((w[0].x - w[1].x).abs() <= 1.0 && (w[0].y - w[1].y).abs() <= 1.0);
        }
        assert_eq!(*out.last().unwrap(), V2::new(0.0, 7.0));
    }

    #[test]
    fn pixel_perfect_removes_l_corners() {
        // (0,0) -> (1,0) -> (1,1): the middle cell is dropped.
        let pts = [V2::new(0.0, 0.0), V2::new(1.0, 0.0), V2::new(1.0, 1.0)];
        let mut out = Vec::new();
        rasterize_path(&pts, 1, false, true, &mut out);
        assert_eq!(out, vec![V2::new(0.0, 0.0), V2::new(1.0, 1.0)]);
        rasterize_path(&pts, 1, false, false, &mut out);
        assert_eq!(out.len(), 3);
    }

    #[test]
    fn dda_matches_bresenham_on_axis_lines() {
        let pts = [V2::new(0.0, 0.0), V2::new(30.0, 0.0), V2::new(30.0, 30.0)];
        let (mut a, mut b) = (Vec::new(), Vec::new());
        rasterize_path(&pts, 3, false, false, &mut a);
        rasterize_path(&pts, 3, true, false, &mut b);
        assert_eq!(a, b);
    }

    #[test]
    fn runaway_segment_is_one_cell_and_nonfinite_skipped() {
        let pts = [V2::new(0.0, 0.0), V2::new(f32::INFINITY, 0.0), V2::new(1.0e7, 0.0)];
        let mut out = Vec::new();
        rasterize_path(&pts, 1, false, true, &mut out);
        assert_eq!(out, vec![V2::new(0.0, 0.0), V2::new(1.0e7, 0.0)]);
    }

    #[test]
    fn triangles_respect_spacing() {
        let cells = [V2::new(0.0, 0.0), V2::new(1.0, 0.0), V2::new(2.0, 0.0)];
        let mut out = Vec::new();
        cells_to_triangles(&cells, 4, 1, &mut out);
        assert_eq!(out.len(), 12);
        assert_eq!(out[6], V2::new(8.0, 0.0));
        assert_eq!(out[8], V2::new(12.0, 4.0));
    }
}
