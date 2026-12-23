// Мягкая пружина: общий для «Существ» и «Шёлка». Цель вычисляет сам эффект функцией aim(), её размер и центр приходят в числах 14 и 15.
export const numbers = /* wgsl */`
// n — нынешние числа; was и will — сцены, между которыми идёт превращение.
fn n(at: i32) -> vec4f { return w.s[at]; }
fn was(at: i32) -> vec4f { return w.s[16 + at]; }
fn will(at: i32) -> vec4f { return w.s[32 + at]; }
// То, что плавно менять нельзя (число рёбер и нитей), сменяется узкой волной вдоль тела.
fn front(x: f32) -> f32 { return smoothstep(0.0, 1.0, (w.phase * 1.35 - x) / 0.35); }
fn wind(p: vec3f, t: f32) -> vec3f {
    let q = p * 2.1 + vec3f(t * 0.31, -t * 0.23, t * 0.27);
    return vec3f(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
}
`;

export const spring = numbers + /* wgsl */`
@compute @workgroup_size(256) fn fly(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let u = fate(id); let v = fate(id + 7000003u); var m = motes[id];
    if (w.isNew != 0) { m.at = vec4f((v.xyz - 0.5) * vec3f(3.0, 1.5, 1.5), 0.0); m.speed = vec4f(0.0); }
    let blow = wind(m.at.xyz, w.time);
    var goal = place(u, v);
    let loud = band(u.x); let far = length(goal); let away = goal / max(far, 0.1);
    let edge = (far - w.sinceShock * 2.6) / 0.45; let crest = exp(-edge * edge) * w.shock * exp(-w.sinceShock * 1.4);
    goal += away * (crest * (0.12 + 0.3 * v.w * v.w) + loud * w.swell * 0.12);
    // Вдох стягивает тело, всплеск разбрасывает: большинство недалеко, немногих через весь экран.
    let out = max(w.puff, 0.0); let spark = v.w * v.w * v.w;
    goal *= 1.0 + 0.3 * min(w.puff, 0.0);
    goal += (away * (0.05 + 1.6 * spark) + (v.zxy - 0.5) * (0.05 + 1.2 * spark) + blow * 0.05) * out;
    // Часть частиц не в фигуре: она плывёт вокруг, как планктон, и заполняет экран.
    let isLoose = v.w < 0.10;
    if (isLoose) { goal = (vec3f(v.x, u.y, u.z) - 0.5) * vec3f(3.2, 1.7, 1.6) + blow * 0.16; }
    let haste = (20.0 + 10.0 * v.z) * (1.0 + 0.9 * min(abs(w.puff), 1.0)) * (0.12 + 0.88 * w.presence) * select(1.0, 0.25, isLoose);
    let gap = m.at.xyz - goal; let k = m.speed.xyz + haste * gap; let fade = exp(-haste * w.dt);
    let s = (m.speed.xyz - haste * k * w.dt) * fade;
    let heat = select(0.4 + 1.1 * loud + min(length(s) * 0.02, 0.5) + 0.9 * crest + 0.8 * abs(w.puff), 0.22 + 0.3 * out, isLoose);
    motes[id] = Mote(vec4f(goal + (gap + k * w.dt) * fade, m.at.w + (heat - m.at.w) * min(w.dt * 8.0, 1.0)), vec4f(s, 0.0), m.at);
}
`;
