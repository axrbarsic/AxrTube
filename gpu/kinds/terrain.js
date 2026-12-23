// Ущелье из «Волн 3D» приложения. Высоты считаются один раз за кадр веером из глаза, частицы берут их готовыми.
export const ROWS = 190, COLUMNS = 240, FEED = 16 + 400 + 40 * 24;

export const terrain = /* wgsl */`
// Числа полёта, дорога и недавние полосы ритма: пишет js/terrain.js.
@group(0) @binding(3) var<storage, read_write> feed: array<f32>;
// Высота, высота над дном, громкость и линия, ниже которой всё закрыто ближними склонами.
@group(0) @binding(4) var<storage, read_write> fan: array<vec4f>;
const ROWS = ${ROWS}; const COLUMNS = ${COLUMNS}; const NEAR = 0.22; const REACH = 34.0; const FOCAL = 1.45;

fn eye() -> vec3f { return vec3f(feed[0], feed[1], feed[2]); }
fn wide() -> f32 { return w.size.x / w.size.y / FOCAL * 1.5 + 0.10; }

// Неровность. Клетки считаются целыми от начала пути, поэтому узор не кончается и не повторяется.
fn grain(cell: vec2i) -> f32 {
    var h = u32(cell.x) * 374761393u + u32(cell.y) * 668265263u + u32(feed[9]) * 2246822519u;
    h = (h ^ (h >> 13u)) * 1274126177u;
    return f32((h ^ (h >> 16u)) & 0xffffffu) / 16777215.0;
}
fn rough(q: vec2f, often: f32) -> f32 {
    let p = q * often; let cell = vec2i(floor(p)) + vec2i(0, i32(feed[3] * often));
    let f = fract(p); let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(grain(cell), grain(cell + vec2i(1, 0)), u.x), mix(grain(cell + vec2i(0, 1)), grain(cell + vec2i(1, 1)), u.x), u.y);
}
fn crest(x: f32, blunt: f32) -> f32 { let n = x * 2.0 - 1.0; return 1.0 - sqrt(n * n + blunt) + sqrt(blunt); }

fn tune(slot: i32, u: f32) -> f32 {
    let at = clamp(u, 0.0, 1.0) * 23.0; let low = min(i32(at), 22); let t = at - f32(low); let o = 416 + slot * 24;
    return mix(feed[o + low], feed[o + low + 1], t * t * (3.0 - 2.0 * t));
}
fn heard(u: f32, far: f32) -> f32 {
    let at = clamp(far * 38.0 + 1.0 - feed[7], 0.0, 38.999); let slot = i32(at);
    return mix(tune(slot, u), tune(slot + 1, u), fract(at));
}

@compute @workgroup_size(8, 8) fn rise(@builtin(global_invocation_id) id: vec3u) {
    if (id.x >= u32(COLUMNS) || id.y >= u32(ROWS)) { return; }
    let away = NEAR * pow(REACH / NEAR, f32(id.y) / f32(ROWS - 1)); let across = (f32(id.x) / f32(COLUMNS - 1) * 2.0 - 1.0) * wide() * away;
    let c = cos(feed[4]); let n = sin(feed[4]); let to = vec2f(across * c + away * n, away * c - across * n);
    let at = clamp((to.y + 8.0) / 0.25, 0.0, 198.999); let mark = 16 + i32(at) * 2;
    let center = mix(feed[mark], feed[mark + 2], fract(at)); let bottom = mix(feed[mark + 1], feed[mark + 3], fract(at));
    let p = eye().xz + to; let bend = rough(p, 0.25); let a = abs(p.x - center + (bend - 0.5) * 1.2);
    let gorge = 0.1 + 0.7 * rough(vec2f(3.0, p.y), 0.125); let wall = smoothstep(gorge, gorge + 2.4, a); let high = smoothstep(2.5, 11.0, a);
    let q = p + vec2f(bend, rough(p + 40.0, 0.25)) * 1.6; let blunt = min(0.04 + 0.03 * away, 0.45);
    let r1 = crest(rough(q, 0.5), blunt); let r2 = crest(rough(q + 9.0, 1.0), blunt * 4.0); let ridge = r1 * r1 * (0.62 + 0.38 * r2);
    // Валы идут по всему полю навстречу и сами меняют форму.
    let roll = crest(rough(q * vec2f(0.8, 1.0) + vec2f(w.time * 0.10, w.time * 0.22), 0.5), blunt + 0.02);
    let dune = roll * roll * smoothstep(1.2, 4.5, away) * 1.15;
    let fine = (rough(p, 2.0) - 0.5) * smoothstep(16.0, 7.0, away) * 0.35;
    // Басы на дне ущелья, шипящие на дальних склонах; громкое уходит волной к горизонту.
    let spread = a / 4.2; let turn = fract(spread * 0.5) * 2.0;
    let loud = heard(select(turn, 2.0 - turn, turn > 1.0), away / REACH) * exp(-max(spread - 1.2, 0.0) * 0.5);
    // Кольцо от всплеска бежит от места под существом.
    let ring = (length(vec2f(across, away - w.distance)) - feed[10] * 7.0) / 0.7;
    let wave = exp(-ring * ring) * feed[11] * exp(-feed[10] * 1.5) * 0.55;
    let tall = (wall * (0.15 + 1.35 * ridge) + high * (0.4 + 1.1 * r1) + dune) * feed[8] + fine * (0.25 + 0.9 * wall)
        + loud * (0.35 + wall * (0.35 + 1.9 * ridge)) * smoothstep(0.6, 3.0, away) + wave;
    fan[id.y * u32(COLUMNS) + id.x] = vec4f(bottom + tall, tall, loud + wave, 0.0);
}

// Каждый столбец веера — один луч взгляда: чем выше ближние склоны, тем больше они заслоняют.
@compute @workgroup_size(16) fn hide(@builtin(global_invocation_id) id: vec3u) {
    if (id.x >= u32(COLUMNS)) { return; }
    var top = -9.0;
    for (var n = 0; n < ROWS; n++) {
        let at = n * COLUMNS + i32(id.x); fan[at].w = top;
        top = max(top, (fan[at].x - feed[1]) / (NEAR * pow(REACH / NEAR, f32(n) / f32(ROWS - 1))));
    }
}

fn reach(row: f32, column: f32) -> vec4f {
    let y = clamp(row, 0.0, f32(ROWS) - 1.001); let x = clamp(column, 0.0, f32(COLUMNS) - 1.001);
    let at = i32(y) * COLUMNS + i32(x);
    return mix(mix(fan[at], fan[at + 1], fract(x)), mix(fan[at + COLUMNS], fan[at + COLUMNS + 1], fract(x)), fract(y));
}
// Мир глазами летящего: вправо, вверх, вдаль.
fn seen(across: f32, up: f32, away: f32) -> vec3f {
    let c = cos(feed[5]); let n = sin(feed[5]); let rise = up * c - away * n; let a = cos(feed[6]); let b = sin(feed[6]);
    return vec3f(across * a - rise * b, across * b + rise * a, away * c + up * n);
}

// Место частицы на волнах и её свет. lamp — где висит существо и сколько от него света.
fn onWaves(u: vec4f, v: vec4f, lamp: vec4f) -> vec4f {
    // Четыре слоя: чем ближе, тем гуще. Часть частиц лежит волнистыми нитями, остальные россыпью.
    let tile = f32(4 << u32(u.z * 4.0)); let span = tile * 0.95 + 0.9; let isThread = v.z < 0.42;
    let x = u.x * span; let line = floor(u.y * 24.0);
    let sway = (rough(vec2f(x * 4.0 / tile, line * 3.7), 0.5) - 0.5) * 3.2 + (rough(vec2f(x * 4.0 / tile, line * 5.3), 1.0) - 0.5) * 1.2;
    let z = select(u.y, (line + 0.5 + sway) / 24.0, isThread) * tile;
    let dz = (fract((z - feed[2]) / tile + 0.05) - 0.05) * tile; let middle = dz * tan(feed[4]);
    let dx = middle + (fract((x - feed[0] - middle) / span + 0.5) - 0.5) * span;
    let c = cos(feed[4]); let n = sin(feed[4]); let across = dx * c - dz * n; let away = dz * c + dx * n;
    if (away < NEAR * 1.2 || abs(across) > away * wide()) { return vec4f(0.0, 0.0, -1.0, 0.0); }
    let row = log(away / NEAR) / log(REACH / NEAR) * f32(ROWS - 1); let column = (across / (away * wide()) * 0.5 + 0.5) * f32(COLUMNS - 1);
    let here = reach(row, column);
    // Уклон — по соседям в веере.
    let sx = (reach(row, column + 1.5).x - reach(row, column - 1.5).x) / (away * wide() * 6.0 / f32(COLUMNS - 1));
    let sz = (reach(row + 1.5, column).x - reach(row - 1.5, column).x) / (away * 3.0 * log(REACH / NEAR) / f32(ROWS - 1));
    let normal = normalize(vec3f(-sx, 1.0, -sz));
    // Каждая девятая отрывается от склона и плывёт вверх.
    let flies = v.x < 0.11; let age = fract(v.x * 71.0 + w.time * (0.08 + 0.10 * v.y)); let up = select(0.0, age * (0.4 + 0.9 * v.w + 1.6 * here.z), flies);
    let height = here.x + up - feed[1]; let at = seen(across, height, away);
    let shown = smoothstep(-0.035, 0.0, height / away - reach(row - 1.2, column).w + 0.012);
    let sun = max(dot(normal, vec3f(-0.84, 0.44, 0.31)), 0.0); let moon = max(dot(normal, vec3f(0.90, 0.42, -0.11)), 0.0); let top = smoothstep(0.2, 2.0, here.y);
    var light = 0.05 + 1.15 * sun * sun + 0.30 * moon * moon + 0.95 * top * top + here.z * (0.35 + 1.5 * top);
    let to = lamp.xyz - at; light += lamp.w / (1.0 + 0.7 * dot(to, to));
    if (flies) { light = (0.3 + here.z) * smoothstep(0.0, 0.12, age) * smoothstep(1.0, 0.45, age); }
    light *= shown * smoothstep(tile, tile * 0.7, dz) * smoothstep(-0.05 * tile, 0.0, dz) * exp(-away * away * 0.0022) * select(0.75, 1.0, isThread);
    return vec4f(at, light);
}
`;
