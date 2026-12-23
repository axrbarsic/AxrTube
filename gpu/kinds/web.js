// Живая сеть: частицы оставляют след и поворачивают туда, где он гуще. Алгоритм Джеффа Джонса (2010), зависимость чутья от следа — идея Сейджа Дженсона («36 Points»); код и числа свои.
const W = 512, H = 1112, CELLS = W * H;
export const web = { count: 320_000, light: 0.75, isFlat: true, grids: [CELLS * 4, CELLS * 4, CELLS * 4],
    runs: [['roam', 1250], ['wide', W / 8, H / 8], ['tall', W / 8, H / 8]], code: /* wgsl */`
@group(0) @binding(3) var<storage, read_write> drops: array<atomic<u32>>;
@group(0) @binding(4) var<storage, read_write> path: array<f32>;
@group(0) @binding(5) var<storage, read_write> half_: array<f32>;
const G = vec2i(${W}, ${H});
fn cell(q: vec2i) -> u32 { let c = (q % G + G) % G; return u32(c.y * G.x + c.x); }
fn smell(q: vec2f) -> f32 { return path[cell(vec2i(floor(q)))]; }
fn curve(a: vec4f, s: f32) -> f32 { return a.x + a.y * pow(s, a.z); }

@compute @workgroup_size(256) fn roam(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let v = luck(id); let u = fate(id); var m = motes[id]; let g = vec2f(G);
    if (w.isNew != 0 || v.w < w.p[4].x * w.speed) { m.at = vec4f(v.xy, 0.0, 0.0); m.speed = vec4f(v.z * 6.2832, 0.0, 0.0, 0.0); }
    var at = m.at.xy * g; var way = m.speed.x; let kin = select(0, 5, u.w < w.p[4].y);
    let s = clamp(smell(at + w.p[4].z * vec2f(cos(way), sin(way))) * w.p[4].w, 0.0, 1.0);
    let reach = curve(w.p[kin], s); let open_ = curve(w.p[kin + 1], s); let bend = curve(w.p[kin + 2], s) * w.speed; let step_ = curve(w.p[kin + 3], s);
    let ahead = smell(at + reach * vec2f(cos(way), sin(way)));
    let left = smell(at + reach * vec2f(cos(way - open_), sin(way - open_))); let right = smell(at + reach * vec2f(cos(way + open_), sin(way + open_)));
    if (ahead < left && ahead < right) { way += select(-bend, bend, v.x < 0.5); } else if (left > right) { way -= bend; } else if (right > left) { way += bend; }
    way += (v.y - 0.5) * 0.25 * w.speed;
    // Удар расходится кругом и раздвигает сеть.
    let gap = at - w.p[9].xy * g; let far = length(gap); let front = (far - w.sinceShock * 900.0) / 60.0;
    let crest = exp(-front * front) * w.shock * exp(-w.sinceShock * 1.6);
    let next_ = at + (vec2f(cos(way), sin(way)) * step_ * (0.8 + 1.4 * w.energy + 0.8 * w.voice) + gap / max(far, 1.0) * crest * 12.0) * w.speed;
    at = fract(next_ / g);
    atomicAdd(&drops[cell(vec2i(at * g))], 1u);
    let isTorn = any(abs(at - m.at.xy) > vec2f(0.2));
    let heat = 0.16 + 1.1 * s * s + 0.9 * crest + 0.25 * w.flash * s;
    let was = select(m.at, vec4f(at, 0.0, 0.0), isTorn || w.isNew != 0);
    motes[id] = Mote(vec4f(at, 0.0, mix(m.at.w, heat, 0.25)), vec4f(way, 0.0, 0.0, 0.0), was);
}
@compute @workgroup_size(8, 8) fn wide(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); var sum = 0.0;
    for (var k = -1; k <= 1; k++) { let o = cell(c + vec2i(k, 0)); sum += path[o] + f32(atomicLoad(&drops[o])) * w.speed; }
    half_[cell(c)] = sum / 3.0;
}
@compute @workgroup_size(8, 8) fn tall(@builtin(global_invocation_id) q: vec3u) {
    let c = vec2i(q.xy); let o = cell(c);
    let sum = half_[cell(c - vec2i(0, 1))] + half_[o] + half_[cell(c + vec2i(0, 1))];
    path[o] = select(sum / 3.0 * pow(w.p[9].z, w.speed), 0.0, w.isNew != 0);
    atomicStore(&drops[o], 0u);
}
` };
