// Жизнь: восемь пород частиц, каждая по-своему тянется к другим или бежит от них. Идея Particle Life (Джеффри Вентрелла, hunar4321); здесь силы идут через поля, поэтому частиц сотни тысяч.
const W = 160, H = 348, CELLS = W * H, X = W / 8, Y = Math.ceil(H / 8);
export const life = { count: 240_000, light: 0.9, isFlat: true, grids: [CELLS * 32, CELLS * 48, CELLS * 48],
    runs: [['across', X, Y], ['along', X, Y], ['live', 938]], code: /* wgsl */`
@group(0) @binding(3) var<storage, read_write> drops: array<atomic<u32>>;
@group(0) @binding(4) var<storage, read_write> field: array<vec4f>;
@group(0) @binding(5) var<storage, read_write> half_: array<vec4f>;
const G = vec2i(${W}, ${H});
fn cell(q: vec2i) -> u32 { let c = (q % G + G) % G; return u32(c.y * G.x + c.x); }
fn part(o: u32, k: u32) -> f32 { return f32(atomicLoad(&drops[o * 8u + k])) / 256.0; }
// Породы сглажены широко (притяжение издалека), общая гуща узко (теснота вблизи).
@compute @workgroup_size(8, 8) fn across(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); if (c.y >= G.y) { return; }
    var x = vec4f(0.0); var y = vec4f(0.0); var z = 0.0; var far = 0.0; var near = 0.0;
    for (var k = -9; k <= 9; k++) {
        let o = cell(c + vec2i(k, 0)); let d = f32(k * k); let g = exp(-d / (2.0 * w.p[8].x * w.p[8].x)); let h = exp(-d / (2.0 * w.p[8].y * w.p[8].y));
        let s = vec4f(part(o, 0u), part(o, 1u), part(o, 2u), part(o, 3u)); let t = vec4f(part(o, 4u), part(o, 5u), part(o, 6u), part(o, 7u));
        x += s * g; y += t * g; z += dot(s + t, vec4f(1.0)) * h; far += g; near += h;
    }
    let o = cell(c) * 3u; half_[o] = x / far; half_[o + 1u] = y / far; half_[o + 2u] = vec4f(z / near);
}
@compute @workgroup_size(8, 8) fn along(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); if (c.y >= G.y) { return; }
    var x = vec4f(0.0); var y = vec4f(0.0); var z = 0.0; var far = 0.0; var near = 0.0;
    for (var k = -9; k <= 9; k++) {
        let o = cell(c + vec2i(0, k)) * 3u; let d = f32(k * k); let g = exp(-d / (2.0 * w.p[8].x * w.p[8].x)); let h = exp(-d / (2.0 * w.p[8].y * w.p[8].y));
        x += half_[o] * g; y += half_[o + 1u] * g; z += half_[o + 2u].x * h; far += g; near += h;
    }
    let o = cell(c); field[o * 3u] = x / far; field[o * 3u + 1u] = y / far; field[o * 3u + 2u] = vec4f(z / near);
    for (var k = 0u; k < 8u; k++) { atomicStore(&drops[o * 8u + k], 0u); }
}
fn pull(q: vec2f, kin: i32) -> f32 {
    let p = q - 0.5; let c = vec2i(floor(p)); let f = fract(p); var sum = 0.0;
    for (var k = 0; k < 4; k++) {
        let s = vec2i(k & 1, k >> 1u); let o = cell(c + s) * 3u; let part = select(1.0 - f.x, f.x, s.x == 1) * select(1.0 - f.y, f.y, s.y == 1);
        let crowd = field[o + 2u].x * w.p[8].z;
        sum += part * (dot(field[o], w.p[kin]) - w.p[9].x * crowd * crowd + dot(field[o + 1u], w.p[(kin + 3) % 8].wzyx));
    }
    return sum;
}
@compute @workgroup_size(256) fn live(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let v = luck(id); let u = fate(id); var m = motes[id]; let g = vec2f(G); let kin = i32(id & 7u);
    if (w.isNew != 0 || v.w < w.dt * w.p[9].w) { m = Mote(vec4f(v.xy, 0.0, 0.0), vec4f(0.0), vec4f(v.xy, 0.0, 0.0)); }
    let at = m.at.xy * g;
    let force = 0.5 * vec2f(pull(at + vec2f(1.0, 0.0), kin) - pull(at - vec2f(1.0, 0.0), kin), pull(at + vec2f(0.0, 1.0), kin) - pull(at - vec2f(0.0, 1.0), kin));
    let gap = at - w.p[10].xy * g; let far = length(gap); let front = (far - w.sinceShock * 300.0) / 14.0; let crest = exp(-front * front) * w.shock * exp(-w.sinceShock * 2.0);
    // Боковая доля силы закручивает породы друг вокруг друга.
    let push = force + vec2f(-force.y, force.x) * w.p[9].z * select(-1.0, 1.0, (kin & 1) == 0);
    var s = (m.speed.xy + (push * w.p[9].y * (0.6 + 1.6 * w.energy + 1.2 * band(f32(kin) / 7.0)) + gap / max(far, 1.0) * crest * 2600.0 + (v.xy - 0.5) * 200.0) * w.dt * w.speed) * exp(-w.dt * w.p[8].w);
    s *= min(1.0, 160.0 / max(length(s), 1.0));
    let next_ = fract(m.at.xy + s * w.dt / g); let isTorn = any(abs(next_ - m.at.xy) > vec2f(0.2));
    let p = next_ * g - 0.5; let c = vec2i(floor(p)); let f = fract(p);
    for (var k = 0; k < 4; k++) {
        let h = vec2i(k & 1, k >> 1u); let share = select(1.0 - f.x, f.x, h.x == 1) * select(1.0 - f.y, f.y, h.y == 1);
        atomicAdd(&drops[cell(c + h) * 8u + u32(kin)], u32(share * 256.0));
    }
    let heat = 0.22 + 0.75 * f32((kin * 3) % 8) / 7.0 * (0.4 + band(f32(kin) / 7.0) * 1.6) + min(length(s) * 0.004, 0.4) + crest;
    motes[id] = Mote(vec4f(next_, 0.0, mix(m.at.w, heat, min(w.dt * 14.0, 1.0))), vec4f(s, 0.0, 0.0), select(m.at, vec4f(next_, 0.0, 0.0), isTorn || w.isNew != 0));
}
` };
