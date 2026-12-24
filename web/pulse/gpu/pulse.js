// Полёт частиц и рисование. Перевод PulseShader.swift; отличие одно: длинная сторона фигур идёт вдоль вертикального экрана.
export const world = /* wgsl */`
struct World {
    colors: array<vec4f, 5>, turn: array<vec4f, 3>, turnWas: array<vec4f, 3>, bands: array<vec4f, 6>, genes: array<Gene, 6>, minds: array<vec4f, 3>,
    size: vec2f, time: f32, dt: f32,
    phase: f32, energy: f32, flash: f32, voice: f32, presence: f32, sinceShock: f32, shock: f32, distance: f32,
    keep: f32, contrast: f32, swell: f32, grain: f32, light: f32, isNew: i32, pad1: i32, pad2: i32,
};
struct Mote { at: vec4f, speed: vec4f, was: vec4f };
@group(0) @binding(0) var<uniform> w: World;
`;

// Превращение для сцен с разным строением: частицы перелетают из одной в другую.
export const morph = /* wgsl */`
// Где частица на пути между сценами: x — откуда, y — куда (номера сцен), z — сколько пройдено, w — середина пути (0 на концах).
struct Path { from_: i32, to_: i32, part: f32, middle: f32 };
fn path(u: vec4f, v: vec4f) -> Path {
    // Соседние по строению частицы трогаются почти вместе, поэтому превращение идёт волной.
    let x = w.phase - 0.5 * (0.85 * u.x + 0.15 * v.x); let t = select(x, x + 1.0, x < 0.0);
    return Path(select(1, 0, x < 0.0), select(2, 1, x < 0.0), t * t * t * (t * (t * 6.0 - 15.0) + 10.0), 16.0 * t * t * (1.0 - t) * (1.0 - t));
}
// Летит не по прямой: дугой и чуть завиваясь в потоке, как дым.
fn along(a: vec3f, b: vec3f, way: Path, bend: f32, blow: vec3f, v: vec4f) -> vec3f {
    return mix(a, b, way.part) + way.middle * (cross(normalize(vec3f(0.7, 0.2, 0.4) + 0.5 * (v.xyz - 0.5)), b - a) * bend * 0.35 + blow * (0.03 + 0.07 * v.z));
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

    let way = path(u, v);
    // minds: доля второй фигуры, сколько раз полосы ритма ложатся на тело, изгиб пути.
    let from_ = w.minds[way.from_]; let to_ = w.minds[way.to_];
    let old = grow(w.genes[way.from_ * 2 + select(0, 1, v.y < from_.x)], u, h, w.time, w.voice);
    let new_ = grow(w.genes[way.to_ * 2 + select(0, 1, v.y < to_.x)], u, h, w.time, w.voice);
    var goal = along(old, new_, way, to_.z, blow, v);
    let loud = mix(band(abs(fract(u.x * from_.y + 0.25) * 2.0 - 1.0)), band(abs(fract(u.x * to_.y + 0.25) * 2.0 - 1.0)), way.part);
    let far = length(goal); let away = goal / max(far, 0.12);
    goal *= 1.0 + w.swell * (loud * (0.25 + 0.75 * v.z) + 0.3 * w.voice) * 0.8 - 0.08 * w.swell;
    // Волна от касания проходит по фигуре изнутри наружу.
    let front = (far - w.sinceShock * 2.6) / 0.45; let crest = exp(-front * front) * w.shock * exp(-w.sinceShock * 1.4);
    goal += away * crest * (0.12 + 0.24 * v.w * v.w);
    // Редкие искры вылетают на громких полосах ритма.
    goal += away * loud * smoothstep(0.90, 1.0, v.w) * 0.45 + blow * (0.004 + 0.022 * w.energy * v.w * v.w);

    // Пружина только сглаживает мелочи: сам путь уже непрерывен.
    let haste = (13.0 + 9.0 * v.z) * (0.12 + 0.88 * w.presence);
    let gap = p - goal; let n = s + haste * gap; let fade = exp(-haste * dt);
    p = goal + (gap + n * dt) * fade;
    s = (s - haste * n * dt) * fade;

    let heat = 0.34 + 1.35 * loud + min(length(s) * 0.03, 0.35) + 0.9 * crest + 0.2 * w.flash;
    motes[id] = Mote(vec4f(p, m.at.w + (heat - m.at.w) * min(dt * 8.0, 1.0)), vec4f(s, 0.0), was);
}
`;

export const camera = /* wgsl */`
// Во сколько раз частица крупнее обычной.
fn bulk(m: Mote) -> f32 { return 1.0; }
fn project(q: vec3f, x: vec4f, y: vec4f, z: vec4f) -> vec4f {
    let p = x.xyz * q.x + y.xyz * q.y + z.xyz * q.z; let away = w.distance - p.z;
    return vec4f(vec2f(-p.y, p.x) * 3.15 * w.size.x * 0.5 / max(away, 0.01), p.z, away);
}
`;

export const dashes = /* wgsl */`
@group(0) @binding(1) var<storage, read> motes: array<Mote>;
struct Dash { @builtin(position) place: vec4f, @location(0) at: vec2f, @location(1) @interpolate(flat) body: vec3f };

@vertex fn dash(@builtin(vertex_index) corner: u32, @builtin(instance_index) id: u32) -> Dash {
    let u = fate(id + 90001u); let m = motes[id];
    // Черта идёт ровно от места в прошлом кадре: соседние кадры смыкаются в непрерывный путь.
    let now = project(m.at.xyz, w.turn[0], w.turn[1], w.turn[2]); let was = project(m.was.xyz, w.turnWas[0], w.turnWas[1], w.turnWas[2]);
    if (min(now.w, was.w) < 0.35) { return Dash(vec4f(-9.0, -9.0, 0.0, 1.0), vec2f(0.0), vec3f(0.0, 1.0, 0.0)); }
    var way = now.xy - was.xy; let run = length(way);
    let size = w.size.x * w.grain * (0.5 + 0.9 * u.y * u.y) * bulk(m) * 4.2 / now.w;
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
    return vec4f(max(textureSampleLevel(scene, soft, at.xy / w.size, 0.0).x * w.keep - 0.0004, 0.0), 0.0, 0.0, 1.0);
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
