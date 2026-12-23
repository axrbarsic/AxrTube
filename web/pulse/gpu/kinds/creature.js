import { spring } from './spring.js';
import { bodies } from './bodies.js';
// Существа: тело, его строение (одно, звезда, стая) и всплеск, из которого рождается следующее.
export const herd = bodies + /* wgsl */`
fn spin(p: vec2f, t: f32) -> vec2f { let c = cos(t); let s = sin(t); return vec2f(p.x * c - p.y * s, p.x * s + p.y * c); }
fn herd(scene: i32, u: vec4f, v: vec4f) -> vec3f {
    let o = scene * 16; let plan = w.s[o + 6]; let one = floor(u.z * plan.y);
    let luck_ = fract(sin(vec3f(one + 1.0, one + 7.0, one + 13.0) * (12.9898 + 50.0 * plan.w)) * 43758.5453);
    var p = (body(o, u, v, w.time + one * luck_.x * 1.7) - w.s[o + 15].xyz) * w.s[o + 14].xyz;
    // Скрутка, изгиб и рябь поверх любого тела.
    p = vec3f(p.x, spin(p.yz, p.x * g(o, 29) + 0.3 * sin(w.time * 0.6)));
    p = vec3f(spin(p.xy, p.x * g(o, 30)), p.z) + g(o, 31) * sin(p.yzx * 7.0 + w.time * 1.5) + (v.xyz - 0.5) * 0.008;
    if (plan.x == 1.0) { p = vec3f(spin(vec2f(p.x + 1.15, p.y) * 0.6, one / plan.y * 6.2832 + w.time * 0.15), p.z * 0.6); }
    if (plan.x == 2.0) {
        let sway = 0.12 * sin(w.time * (0.4 + luck_) + luck_.zxy * 6.0);
        p = vec3f(spin(p.xy, (luck_.y - 0.5) * 2.4), p.z) * mix(0.32, 0.62, luck_.z) + (vec3f((one + 0.5) / plan.y, luck_.x, luck_.y) - 0.5) * vec3f(2.3, 1.1, 0.8) + sway;
    }
    return vec3f(spin(p.xy, plan.z), p.z);
}
fn place(u: vec4f, v: vec4f) -> vec3f {
    if (w.phase <= 0.0) { return herd(1, u, v); }
    let t = clamp(w.phase * 1.4 - 0.4 * v.x, 0.0, 1.0);
    return mix(herd(1, u, v), herd(2, u, v), t * t * t * (t * (t * 6.0 - 15.0) + 10.0));
}
`;

export const creature = { count: 220_000, light: 1, runs: [['fly', 860]], grids: [], code: spring + herd };
