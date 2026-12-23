import { spring } from './spring.js';
// Шёлк: облако несколько раз сминается одним и тем же преобразованием, как в аттракторах Клиффорда и де Йонга, только в объёме. Двойник — js/kinds/silk.js.
export const silk = { count: 260_000, light: 0.85, runs: [['fly', 1016]], grids: [], code: spring + /* wgsl */`
fn aim(old: bool, u: vec4f, v: vec4f, t: f32) -> vec3f {
    let drift = n(old, 5).xyz * sin(t * n(old, 6).xyz + n(old, 7).xyz);
    let a = n(old, 0).xyz + drift; let b = n(old, 1).xyz - drift.zxy; let c = n(old, 2).xyz; let f = n(old, 3).xyz; let g = n(old, 4);
    // Нити вместо сплошного облака: одна из координат зерна идёт ступенями.
    var p = u.xyz * 2.0 - 1.0;
    if (g.y > 0.5) { p.y = floor(u.y * g.y) / g.y * 2.0 - 1.0; }
    if (g.z > 0.5) { p.z = floor(u.z * g.z) / g.z * 2.0 - 1.0; }
    p *= g.w;
    for (var k = 0; k < i32(g.x); k++) { p = sin(a * p.yzx + f + t * n(old, 8).xyz) + c * cos(b * p); }
    return p;
}
` };
