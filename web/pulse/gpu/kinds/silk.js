import { spring } from './spring.js';
// Шёлк: облако несколько раз сминается одним и тем же преобразованием, как в аттракторах Клиффорда и де Йонга, только в объёме. Двойник — js/kinds/silk.js.
export const silk = { count: 260_000, light: 0.85, runs: [['fly', 1016]], grids: [], code: spring + /* wgsl */`
fn threads(u: vec4f, g: vec4f) -> vec3f { return vec3f(u.x, (floor(u.yz * g.yz) + 0.5) / g.yz) * 2.0 - 1.0; }
fn aim(u: vec4f, v: vec4f) -> vec3f {
    let drift = n(5).xyz * sin(n(6).xyz + n(7).xyz); let g = n(4);
    let a = n(0).xyz + drift; let b = n(1).xyz - drift.zxy; let c = n(2).xyz; let f = n(3).xyz + n(8).xyz;
    // Нити вместо сплошного облака: две координаты зерна идут ступенями.
    var p = mix(threads(u, was(4)), threads(u, will(4)), front(u.x)) * g.w;
    // Последний проход бывает неполным: число сминаний тоже меняется плавно.
    for (var k = 0; f32(k) < g.x; k++) { p = mix(p, sin(a * p.yzx + f) + c * cos(b * p), min(g.x - f32(k), 1.0)); }
    return p;
}
fn place(u: vec4f, v: vec4f) -> vec3f { return (aim(u, v) - n(15).xyz) * n(14).xyz; }
` };
