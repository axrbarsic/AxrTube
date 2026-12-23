import { spring } from './spring.js';
// Живое существо из нескольких синусов и косинусов. По мотивам скетчей yuruyurau; семейство формул и числа свои. Двойник для процессора — js/kinds/creature.js.
export const creature = { count: 220_000, light: 1, runs: [['fly', 860]], grids: [], code: spring + /* wgsl */`
fn aim(old: bool, u: vec4f, v: vec4f, t: f32) -> vec3f {
    let a = n(old, 0); let b = n(old, 1); let c = n(old, 2); let d = n(old, 3); let e = n(old, 4); let f = n(old, 5);
    // Точек на теле конечное число: из их ряби и складываются рёбра, усики и жабры.
    let i = floor(u.x * a.x); let y = i / a.x * a.y;
    let k = (a.z + a.w * sin(y * b.x - t * b.y)) * cos(i * b.z);
    let far = y / 8.0 - b.w; let r = length(vec2f(k, far)) + c.x * sin(y * c.y + t * c.z);
    let q = c.w * sin(k * 2.0) + sin(y * d.x) * k * (d.y + d.z * sin(far * d.w - r * e.x + t * e.y));
    let turn = r * e.z + r * r * e.w - t * f.x;
    let side = select(-1.0, 1.0, v.y < 0.5);
    return vec3f(q * sin(turn) + r * 39.0, (q + f.y * cos(turn)) * select(1.0, side, f.z > 0.5), q * cos(turn) * 0.6 + f.w * k * sin(far + t)) + (v.xyz - 0.5) * 0.35;
}
` };
