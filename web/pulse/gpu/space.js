// Формы во весь экран и выбор фигуры. Перевод SwarmSpace.swift и конца SwarmShapes.swift.
export const space = /* wgsl */`
const room = vec3f(3.5, 1.7, 1.7);

fn nebula(f: Figure, u: vec4f, time: f32) -> vec3f {
    var p = (u.xyz * 2.0 - 1.0) * 1.15; let k = 1.3 + 2.2 * f.a.xyz; let t = time * 0.35 * f.pace;
    for (var i = 0; i < 4; i++) {
        let often = 1.0 + 0.8 * f32(i);
        p += (0.34 / often) * sin(p.yzx * k * often + f.b.xyz * tau + t * vec3f(1.0, 1.4, 0.8) + f32(i) * 1.7);
    }
    return p * room * 0.88;
}
fn mass(f: Figure, u: vec4f, time: f32) -> vec3f {
    let d = ball(u.xy); let t = time * 0.8 * f.pace;
    let r = 0.62 + 0.42 * sin(dot(d, f.a.xyz * 7.0) + t) * sin(dot(d.zxy, f.b.xyz * 9.0) - t * 1.3 + f.c.x * tau)
        + 0.24 * sin(dot(d.yzx, f.c.xyz * 14.0) + t * 1.9);
    return d * r * (0.55 + 0.45 * pow(u.z, 0.3)) * room * vec3f(1.0, 0.95, 0.95);
}
fn sheets(f: Figure, u: vec4f, time: f32) -> vec3f {
    let layers = f32(2 + f.folds % 4); let id = floor(u.z * layers); let t = time * f.pace; let at = u.xy * 2.0 - 1.0;
    var wave = sin(at.x * (3.0 + 5.0 * f.a.x) + t * 1.6 + id * 2.1) * cos(at.y * (2.0 + 4.0 * f.a.y) - t + id);
    wave += 0.45 * sin(at.x * 11.0 * (0.5 + f.a.z) - at.y * 7.0 + t * 2.3);
    let up = (id + 0.5) / layers * 2.0 - 1.0;
    return vec3f(at.x * room.x, up * 1.35 + wave * (0.20 + 0.22 * f.b.x), at.y * room.z);
}
fn streams(f: Figure, u: vec4f, time: f32) -> vec3f {
    let count = f32(6 + f.folds * 3); let id = floor(u.y * count); let t = time * f.pace; let x = u.x * 2.0 - 1.0;
    let k = fract(f.a + id * vec4f(0.618, 0.755, 0.570, 0.819));
    var at = (k.xy * 2.0 - 1.0) * 1.1;
    at += (0.25 + 0.45 * k.z) * vec2f(sin(x * (2.0 + 5.0 * k.w) + t * 1.7 + k.x * tau), cos(x * (2.0 + 4.0 * k.z) - t * 1.3 + k.y * tau));
    return vec3f(x * room.x, at.x, at.y) + ball(u.zw) * (0.015 + 0.11 * k.w * u.z);
}
fn grid(f: Figure, u: vec4f, time: f32) -> vec3f {
    let n = vec3f(26.0, 13.0, 9.0) + floor(f.a.xyz * 8.0); var p = (floor(u.xyz * n) + 0.5) / n * 2.0 - 1.0;
    let t = time * f.pace; let far = length(p.xy * vec2f(1.8, 1.0));
    p.z += 0.30 * sin(far * (4.0 + 6.0 * f.b.x) - t * 2.4);
    p.y += 0.16 * sin(p.x * (3.0 + 5.0 * f.b.y) + t * 1.7);
    return p * room + ball(u.wx) * 0.008;
}
fn dust(f: Figure, u: vec4f, time: f32) -> vec3f {
    let p = u.xyz * 2.0 - 1.0; let id = floor(u.w * f32(9 + f.turns * 4));
    var heart = fract(f.a.xyz + id * vec3f(0.618, 0.755, 0.570)) * 2.0 - 1.0;
    heart += 0.2 * sin(time * f.pace * vec3f(1.0, 1.3, 0.9) + id);
    return select(p, heart + p * 0.16 * length(p), fract(u.w * 7.0) < 0.45) * room;
}
fn tunnel(f: Figure, u: vec4f, time: f32) -> vec3f {
    var deep = fract(u.x + time * 0.12 * abs(f.pace)); let count = f32(10 + f.folds * 2);
    deep = mix(deep, (floor(deep * count) + 0.5) / count, select(0.0, 0.85, f.a.x > 0.5));
    let t = u.y * tau + deep * (2.0 + 6.0 * f.a.y) + time * 0.5 * f.pace;
    let r = 1.15 + (0.12 + 0.25 * f.a.z) * sin(f32(f.folds) * t + deep * 9.0);
    return vec3f(r * cos(t) * 2.1, r * sin(t) * 1.1, 2.4 - deep * 7.0) + fuzz(u.zw, u.w, 0.03);
}

fn shape(f: Figure, u: vec4f, now: f32) -> vec3f {
    // Копии в ряду отражены через одну.
    let copy = i32(fract(u.w * 61.7 + u.x * 13.3) * f32(f.copies)); let time = now + f.seed;
    var p: vec3f;
    switch (f.kind) {
        case 0: { p = bloom(f, u); }
        case 1: { p = knot(f, u); }
        case 2: { p = urchin(f, u); }
        case 3: { p = mandala(f, u, time); }
        case 4: { p = galaxy(f, u, time); }
        case 5: { p = helix(f, u, time); }
        case 6: { p = crystal(f, u, time); }
        case 7: { p = loops(f, u, time); }
        case 8: { p = flower(f, u, time); }
        case 11: { p = starry(f, u); }
        case 12: { p = comets(f, u, time); }
        case 13: { p = tornado(f, u, time); }
        case 15: { p = tesseract(f, u, time); }
        case 16: { p = lattice(f, u, time); }
        case 17: { p = gyroid(f, u, time); }
        case 18: { p = braid(f, u, time); }
        case 19: { p = globe(f, u, time); }
        case 20: { p = nebula(f, u, time); }
        case 21: { p = mass(f, u, time); }
        case 22: { p = sheets(f, u, time); }
        case 23: { p = streams(f, u, time); }
        case 24: { p = grid(f, u, time); }
        case 25: { p = dust(f, u, time); }
        case 26: { p = tunnel(f, u, time); }
        default: { p = rings(f, u, time); }
    }
    if ((copy & 1) != 0) { p.x = -p.x; }
    p *= f.size;
    p.x += (f32(copy) - 0.5 * f32(f.copies - 1)) * f.gap;
    return p;
}
`;
