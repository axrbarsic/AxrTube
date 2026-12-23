// Полёт частиц и рисование. Перевод PulseShader.swift; отличие одно: длинная сторона фигур идёт вдоль вертикального экрана.
export const world = /* wgsl */`
struct World {
    colors: array<vec4f, 5>, turn: array<vec4f, 3>, turnWas: array<vec4f, 3>, bands: array<vec4f, 6>, genes: array<Gene, 4>,
    size: vec2f, time: f32, dt: f32,
    age: f32, energy: f32, flash: f32, voice: f32, presence: f32, sinceShock: f32, shock: f32, distance: f32,
    keep: f32, contrast: f32, share: f32, spread: f32, order: f32, stiffness: f32, damping: f32, swell: f32,
    shareBefore: f32, grain: f32, light: f32, style: i32, isNew: i32, folds: i32, pad1: i32, pad2: i32,
};
struct Mote { at: vec4f, speed: vec4f, was: vec4f };
@group(0) @binding(0) var<uniform> w: World;

fn fate(id: u32) -> vec4f {
    var v = vec4u(id, id * 7u + 13u, id * 31u + 101u, id * 113u + 7u) * 1664525u + 1013904223u;
    v += v.yzwx * v.wxyz; v ^= v >> vec4u(16u); v += v.yzwx * v.wxyz;
    return vec4f(v >> vec4u(8u)) / 16777216.0;
}
`;

export const flight = /* wgsl */`
@group(0) @binding(1) var<storage, read_write> motes: array<Mote>;

fn wind(p: vec3f, t: f32) -> vec3f {
    var q = p * 2.1 + vec3f(t * 0.31, -t * 0.23, t * 0.27);
    let a = vec3f(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
    q = q.yzx * 2.3 + a * 0.8;
    return a + 0.55 * vec3f(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
}
fn band(x: f32) -> f32 {
    let at = clamp(x, 0.0, 1.0) * 23.0; let low = min(i32(at), 22);
    return mix(w.bands[low / 4][low % 4], w.bands[(low + 1) / 4][(low + 1) % 4], smoothstep(0.0, 1.0, at - f32(low)));
}

@compute @workgroup_size(256) fn fly(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let u = fate(id); let v = fate(id + 7000003u); let h = fate(id + 40009u);
    var m = motes[id];
    if (w.isNew != 0) { m.at = vec4f(ball(v.xy) * (0.3 + 1.6 * v.z), 0.0); m.speed = vec4f(0.0); }
    let was = m.at; let dt = w.dt;
    var p = m.at.xyz; var s = m.speed.xyz; let blow = wind(p, w.time);

    let since = w.age - mix(v.x, u.x, w.order) * w.spread;
    let moved = since >= 0.0; let side = v.y < select(w.shareBefore, w.share, moved);
    var goal = grow(w.genes[select(2, 0, moved) + select(0, 1, side)], u, h, w.time, w.voice);
    let loud = band(abs(fract(u.x * f32(w.folds) + 0.25) * 2.0 - 1.0));
    let far = length(goal); let away = goal / max(far, 0.12);
    goal *= 1.0 + w.swell * (loud * (0.25 + 0.75 * v.z) + 0.3 * w.voice) * select(1.0, 0.6, side) - 0.08 * w.swell;
    // Удар проходит по фигуре изнутри наружу гребнем.
    let front = (far - w.sinceShock * 5.0) / 0.20; let crest = exp(-front * front) * w.shock * exp(-w.sinceShock * 2.2);
    goal += away * crest * (0.16 + 0.30 * v.w * v.w);
    // Редкие искры вылетают на громких полосах звука.
    goal += away * loud * smoothstep(0.90, 1.0, v.w) * 0.55 + blow * (0.004 + 0.022 * w.energy * v.w * v.w);

    // Летит по дуге: вокруг чего, решает выступление, у каждой частицы изгиб чуть свой.
    let axis = normalize(vec3f(sin(f32(w.style) * 2.4), cos(f32(w.style) * 1.7), 0.6) + 0.35 * (v.xyz - 0.5));
    goal += cross(axis, goal - p) * w.damping * (0.6 + 0.8 * v.z) * select(-1.0, 1.0, (w.style & 1) != 0);
    let haste = w.stiffness * (0.75 + 0.5 * v.z) * select(1.0, 0.35 + 0.65 * smoothstep(0.0, 0.03, since), moved) * (0.12 + 0.88 * w.presence);
    // Точное решение для пружины без отскока: одинаково плавно при любой частоте кадров.
    let gap = p - goal; let n = s + haste * gap; let fade = exp(-haste * dt);
    p = goal + (gap + n * dt) * fade;
    s = (s - haste * n * dt) * fade;

    let heat = 0.34 + 1.35 * loud + min(length(s) * 0.012, 0.35) + 1.6 * crest + 0.2 * w.flash;
    motes[id] = Mote(vec4f(p, m.at.w + (heat - m.at.w) * min(dt * 24.0, 1.0)), vec4f(s, 0.0), was);
}
`;

export const dashes = /* wgsl */`
@group(0) @binding(1) var<storage, read> motes: array<Mote>;
struct Dash { @builtin(position) place: vec4f, @location(0) at: vec2f, @location(1) @interpolate(flat) body: vec3f };

fn project(q: vec3f, x: vec4f, y: vec4f, z: vec4f) -> vec4f {
    let p = x.xyz * q.x + y.xyz * q.y + z.xyz * q.z; let away = w.distance - p.z;
    return vec4f(vec2f(-p.y, p.x) * 3.15 * w.size.x * 0.5 / max(away, 0.01), p.z, away);
}
@vertex fn dash(@builtin(vertex_index) corner: u32, @builtin(instance_index) id: u32) -> Dash {
    let u = fate(id + 90001u); let m = motes[id];
    // Черта идёт ровно от места в прошлом кадре: соседние кадры смыкаются в непрерывный путь.
    let now = project(m.at.xyz, w.turn[0], w.turn[1], w.turn[2]); let was = project(m.was.xyz, w.turnWas[0], w.turnWas[1], w.turnWas[2]);
    if (min(now.w, was.w) < 0.35) { return Dash(vec4f(-9.0, -9.0, 0.0, 1.0), vec2f(0.0), vec3f(0.0, 1.0, 0.0)); }
    var way = now.xy - was.xy; let run = length(way);
    let size = w.size.x * w.grain * (0.5 + 0.9 * u.y * u.y) * 4.2 / now.w;
    let r = clamp(size * 0.5, 0.8, w.size.x * 0.010); let half_ = min(run * 0.5, w.size.x * 0.5);
    way = select(vec2f(1.0, 0.0), way / max(run, 0.001), run > 0.01);
    let at = vec2f(select(-half_ - r, half_ + r, (corner & 1u) != 0u), select(-r, r, (corner & 2u) != 0u));
    let place = (now.xy + was.xy) * 0.5 + way * at.x + vec2f(-way.y, way.x) * at.y;
    let deep = clamp(0.55 + 0.72 * now.z, 0.05, 2.0);
    let light = m.at.w * deep * min(size * size, 1.0) * smoothstep(0.35, 1.2, now.w) * (0.10 + 0.90 * w.presence)
        * pow(r / (r + half_), 0.98) * (0.75 + 0.9 * step(0.86, u.x)) * (0.25 + 1.6 * (1.0 - w.keep)) * w.light;
    return Dash(vec4f(place / (w.size * 0.5), 0.5, 1.0), at, vec3f(half_, r, light));
}
@fragment fn dot_(in: Dash) -> @location(0) vec4f {
    let to = vec2f(max(abs(in.at.x) - in.body.x, 0.0), in.at.y) / in.body.y;
    return vec4f(in.body.z * (1.0 - smoothstep(0.15, 1.0, dot(to, to))), 0.0, 0.0, 0.0);
}
`;

export const screen = /* wgsl */`
@group(1) @binding(0) var soft: sampler;
@group(1) @binding(1) var scene: texture_2d<f32>;

@vertex fn corner(@builtin(vertex_index) id: u32) -> @builtin(position) vec4f {
    return vec4f(f32((id << 1u) & 2u) * 2.0 - 1.0, f32(id & 2u) * 2.0 - 1.0, 0.0, 1.0);
}
// Прежний кадр гаснет не сразу: быстрые частицы тянут за собой световой след.
@fragment fn trail(@builtin(position) at: vec4f) -> @location(0) vec4f {
    return vec4f(max(textureLoad(scene, vec2i(at.xy), 0).x * w.keep - 0.0004, 0.0), 0.0, 0.0, 1.0);
}
// Уменьшенные копии кадра для ореола.
@fragment fn shrink(@builtin(position) at: vec4f) -> @location(0) vec4f {
    return textureSampleLevel(scene, soft, at.xy * 2.0 / vec2f(textureDimensions(scene)), 0.0);
}
fn hash(q: vec2f) -> f32 { var p = fract(q * vec2f(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

@fragment fn tone(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let uv = at.xy / w.size;
    var light = textureSampleLevel(scene, soft, uv, 0.0).x;
    let halo = textureSampleLevel(scene, soft, uv, 3.0).x * 0.22 + textureSampleLevel(scene, soft, uv, 5.0).x * 0.26;
    light += halo * (0.10 + 0.25 * w.voice);
    // Логарифм, как у глаза: видна и одинокая искра, и отдельные частицы в самой гуще.
    var amount = log(1.0 + light * 7.0) / log(78.0);
    amount = mix(amount, amount * amount * (3.0 - 2.0 * amount), w.contrast);
    amount += (hash(at.xy + fract(w.time) * 61.0) - 0.5) * (0.006 + 0.016 * amount);
    let level = clamp(amount, 0.0, 1.0) * 4.0; let low = min(i32(level), 3);
    return vec4f(mix(w.colors[low].rgb, w.colors[low + 1].rgb, level - f32(low)), 1.0);
}
`;
