// Пять способов вырастить тело. Двойник для процессора — js/kinds/bodies.js, числа обязаны совпадать.
// o — где в w.s лежат числа сцены; u — место на теле, v — разброс частицы, t — время тела.
export const bodies = /* wgsl */`
fn g(o: i32, n: i32) -> f32 { return w.s[o + n / 4][n % 4]; }
fn grid(x: f32, n: f32) -> f32 { return select(x, (floor(x * n) + 0.5) / n, n > 0.5); }

// 0. Тело из ряби синусов, по мотивам yuruyurau.
fn ripple(o: i32, u: vec4f, v: vec4f, t: f32) -> vec3f {
    let i = floor(u.x * g(o, 0)); let y = i / g(o, 0) * g(o, 1);
    let k = (g(o, 2) + g(o, 3) * sin(y * g(o, 4) - t * g(o, 5))) * cos(i * g(o, 6));
    let far = y / 8.0 - g(o, 7); let r = length(vec2f(k, far)) + g(o, 8) * sin(y * g(o, 9) + t * g(o, 10));
    let q = g(o, 11) * sin(k * 2.0) + sin(y * g(o, 12)) * k * (g(o, 13) + g(o, 14) * sin(far * g(o, 15) - r * g(o, 16) + t * g(o, 17)));
    let turn = r * g(o, 18) + r * r * g(o, 19) - t * g(o, 20); let side = select(-1.0, 1.0, v.y < 0.5);
    return vec3f(q * sin(turn) + r * 39.0, (q + g(o, 21) * cos(turn)) * mix(1.0, side, g(o, 22)), q * cos(turn) * 0.6 + g(o, 23) * k * sin(far + t)) / 40.0;
}
// 1. Анатомия: хребет, кожа кольцами и нитями, конечности. Отсюда черви, медузы, раковины, рыбы, многоножки.
fn anatomy(o: i32, u: vec4f, v: vec4f, t: f32) -> vec3f {
    let isSkin = u.w < g(o, 2); let limbs = g(o, 16); let one = floor(u.x * limbs);
    let s = select(mix(g(o, 17), g(o, 18), (one + 0.5) / limbs), select(grid(u.x, g(o, 0)), u.x, v.x < 0.5), isSkin);
    var at = vec2f(0.0);
    for (var k = 0; k < 10; k++) { let q = s * (f32(k) + 0.5) / 10.0; at += vec2f(cos(q * g(o, 12)), sin(q * g(o, 12))) * exp(q * g(o, 13)) * s / 10.0; }
    let along = vec2f(cos(s * g(o, 12)), sin(s * g(o, 12))); let across = vec2f(-along.y, along.x); let big = exp(s * g(o, 13));
    let spine = vec3f(at + across * g(o, 14) * sin(s * g(o, 15) - t * g(o, 10)) * (0.3 + s), 0.0);
    let thick = g(o, 11) * big * pow(max(s, 0.001), g(o, 6)) * pow(max(1.0 - s, 0.001), g(o, 7)) * 2.0 * (1.0 + g(o, 9) * sin(s * g(o, 8) * 6.2832 - t * g(o, 10) * 1.6));
    if (isSkin) {
        let a = select(u.y, grid(u.y, g(o, 1)), v.x < 0.5) * 6.2832; let r = thick * (1.0 + g(o, 4) * cos(g(o, 3) * a + s * 4.0));
        return spine + vec3f(across * cos(a) * r, sin(a) * r * g(o, 5));
    }
    let a = select(select(0.0, 3.14159, v.y < 0.5), one * 2.39996, g(o, 33) > 0.5); let l = u.y; let lean = g(o, 23);
    let out = vec3f(across * cos(a), sin(a)); let ahead = vec3f(along, 0.0); let c = g(o, 20);
    let reach = g(o, 19) * big * pow(max(sin((one + 0.5) / limbs * 3.14159), 0.001), g(o, 32));
    let far = sin(c * l) / c; let bent = (1.0 - cos(c * l)) / c + g(o, 21) * l * sin(l * 7.0 - t * g(o, 22) + one * 0.7);
    let fork = select(-1.0, 1.0, v.z < 0.5) * g(o, 34) * max(l - 0.45, 0.0); let strand = (floor(v.x * g(o, 35)) - 0.5 * (g(o, 35) - 1.0)) * 0.03;
    return spine + out * thick * 0.9 + reach * ((out * cos(lean) + ahead * sin(lean)) * far + (ahead * cos(lean) - out * sin(lean)) * (bent + fork + strand * (1.0 - l * 0.6))) + cross(out, ahead) * reach * fork * 0.5;
}
// 2. Лучистый шар: параллели и меридианы, гребни, иглы, оболочка в оболочке.
fn radial(o: i32, u: vec4f, v: vec4f, t: f32) -> vec3f {
    let isRing = v.x < g(o, 10); let h = select(u.y, grid(u.y, g(o, 0)), isRing) * 3.14159; let a = select(grid(u.x, g(o, 1)), u.x, isRing) * 6.2832 + g(o, 9) * h;
    let shell = floor(v.y * g(o, 6)); let wave = pow(abs(sin(g(o, 2) * a * 0.5 + t * g(o, 8)) * sin(g(o, 3) * h)), g(o, 5));
    let r = (1.0 + g(o, 4) * wave) * (1.0 - shell / g(o, 6) * 0.75) * (1.0 + g(o, 11) * sin(t * 1.7 + h * 2.0 + shell));
    return vec3f(cos(h) * g(o, 7), sin(h) * cos(a), sin(h) * sin(a)) * r;
}
// 3. Ветвистое: коралл, папоротник, нервная клетка.
fn branch(o: i32, u: vec4f, v: vec4f, t: f32) -> vec3f {
    let trunk = floor(v.x * g(o, 8)); var a = trunk / g(o, 8) * 6.2832; var b = 0.0; var at = vec3f(0.0); var size = 1.0; var x = u.x;
    let end = floor(u.y * g(o, 1)); 
    for (var k = 0; k < 7; k++) {
        if (f32(k) > end) { break; }
        let part = select(1.0, u.w, f32(k) == end); let bow = g(o, 7) * part + g(o, 4) * sin(t * g(o, 5) + f32(k) * 1.3 + a) * part;
        at += vec3f(cos(a + bow) * cos(b), sin(a + bow) * cos(b), sin(b)) * size * part;
        x *= g(o, 0); let pick = floor(x); x = fract(x); let turn = pick / max(g(o, 0) - 1.0, 1.0) * 2.0 - 1.0;
        a += bow + turn * g(o, 2); b += turn * g(o, 6) * select(-1.0, 1.0, (k & 1) == 0); size *= g(o, 3);
    }
    return at;
}
// 4. Лента: замкнутый хребет-узел с оборками и бахромой.
fn ribbon(o: i32, u: vec4f, v: vec4f, t: f32) -> vec3f {
    let s = select(u.x, grid(u.x, g(o, 13)), v.x < g(o, 14)) * 6.2832; let n = vec3f(g(o, 0), g(o, 1), g(o, 2)); let m = vec3f(g(o, 6), g(o, 7), g(o, 8));
    let turn = vec3f(g(o, 3), g(o, 4), g(o, 5)) + t * g(o, 12) * vec3f(1.0, 0.7, -0.8);
    let at = sin(n * s + turn) + g(o, 9) * sin(m * s - turn.zxy); let way = n * cos(n * s + turn) + g(o, 9) * m * cos(m * s - turn.zxy);
    let flat_ = normalize(cross(way, vec3f(0.3, 0.5, 0.8) + 0.4 * at) + 0.0001); let up = normalize(cross(flat_, way) + 0.0001);
    let l = select(grid(u.y, g(o, 15)), u.y, v.x < g(o, 14)) - 0.5; let frill = g(o, 11) * sin(s * g(o, 16) - t * 2.0) * abs(l) * 2.0;
    return at + (flat_ * l + up * frill) * g(o, 10) * (1.0 + 0.7 * sin(s * g(o, 17) + turn.x));
}
fn body(o: i32, u: vec4f, v: vec4f, t: f32) -> vec3f {
    switch (i32(g(o, 28))) {
        case 0: { return ripple(o, u, v, t); }
        case 1: { return anatomy(o, u, v, t); }
        case 2: { return radial(o, u, v, t); }
        case 3: { return branch(o, u, v, t); }
        default: { return ribbon(o, u, v, t); }
    }
}
`;
