import { spring } from './spring.js';
// Живое существо из нескольких синусов и косинусов. По мотивам скетчей yuruyurau; семейство формул и числа свои. Двойник для процессора — js/kinds/creature.js.
export const creature = { count: 220_000, light: 1, runs: [['fly', 860]], grids: [], code: spring + /* wgsl */`
fn aim(u: vec4f, v: vec4f) -> vec3f {
    let a = n(0); let b = n(1); let c = n(2); let d = n(3); let e = n(4); let f = n(5);
    // Точек на теле конечное число: из их ряби и складываются рёбра, усики и жабры.
    let old = was(0).x; let new_ = will(0).x; let i = floor(u.x * old); let j = floor(u.x * new_); let edge = front(u.x);
    let y = mix(i / old, j / new_, edge) * a.y;
    let k = (a.z + a.w * sin(y * b.x - b.y)) * mix(cos(i * was(1).z), cos(j * will(1).z), edge);
    let far = y / 8.0 - b.w; let r = length(vec2f(k, far)) + c.x * sin(y * c.y + c.z);
    let q = c.w * sin(k * 2.0) + sin(y * d.x) * k * (d.y + d.z * sin(far * d.w - r * e.x + e.y));
    let turn = r * e.z + r * r * e.w - f.x;
    let side = select(-1.0, 1.0, v.y < 0.5);
    return vec3f(q * sin(turn) + r * 39.0, (q + f.y * cos(turn)) * mix(1.0, side, f.z), q * cos(turn) * 0.6 + f.w * k * sin(far + b.y)) + (v.xyz - 0.5) * 0.35;
}
` };
