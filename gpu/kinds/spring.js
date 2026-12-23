// Полёт к цели на пружине без отскока: общий для «Существ» и «Шёлка». Цель вычисляет сам эффект функцией aim(), её размер и центр приходят в числах 14 и 15.
export const spring = /* wgsl */`
fn n(old: bool, at: i32) -> vec4f { return select(w.p[at], w.o[at], old); }
fn wind(p: vec3f, t: f32) -> vec3f {
    let q = p * 2.1 + vec3f(t * 0.31, -t * 0.23, t * 0.27);
    return vec3f(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
}
@compute @workgroup_size(256) fn fly(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let u = fate(id); let v = fate(id + 7000003u); var m = motes[id];
    if (w.isNew != 0) { m.at = vec4f((v.xyz - 0.5) * vec3f(3.0, 1.5, 1.5), 0.0); m.speed = vec4f(0.0); }
    let since = w.age - mix(v.x, u.x, w.order) * w.spread; let old = since < 0.0;
    var goal = (aim(old, u, v, w.time) - n(old, 15).xyz) * n(old, 14).xyz;
    let loud = band(u.x); let far = length(goal); let away = goal / max(far, 0.1);
    let front = (far - w.sinceShock * 5.0) / 0.2; let crest = exp(-front * front) * w.shock * exp(-w.sinceShock * 2.2);
    goal += away * (crest * (0.12 + 0.3 * v.w * v.w) + loud * w.swell * 0.12);
    let blow = wind(m.at.xyz, w.time);
    // Часть частиц не в фигуре: она плывёт вокруг, как планктон, и заполняет экран.
    let isLoose = v.w < 0.10;
    if (isLoose) { goal = (vec3f(v.x, u.y, u.z) - 0.5) * vec3f(3.2, 1.7, 1.6) + blow * 0.16; }
    let haste = w.stiffness * (0.6 + 0.8 * v.z) * (0.12 + 0.88 * w.presence) * select(1.0, 0.25, isLoose);
    goal += cross(normalize(v.xyz - 0.5 + vec3f(0.6, 0.0, 0.2)), goal - m.at.xyz) * w.damping * 0.5;
    let gap = m.at.xyz - goal; let k = m.speed.xyz + haste * gap; let fade = exp(-haste * w.dt);
    let s = (m.speed.xyz - haste * k * w.dt) * fade;
    let heat = select(0.4 + 1.1 * loud + min(length(s) * 0.02, 0.5) + 1.5 * crest, 0.22, isLoose);
    motes[id] = Mote(vec4f(goal + (gap + k * w.dt) * fade, m.at.w + (heat - m.at.w) * min(w.dt * 20.0, 1.0)), vec4f(s, 0.0), m.at);
}
`;
