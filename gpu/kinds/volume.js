// Твёрдость тела: частицы раскладываются по кубикам вокруг него, и видно, куда падает тень; карта глубины говорит, что чем закрыто.
export const CELLS = [40, 48, 40], VOLUME = CELLS[0] * CELLS[1] * CELLS[2], MAP = [208, 288], PIXELS = MAP[0] * MAP[1];

export const volume = /* wgsl */`
// Прошлый кадр: сначала число частиц в кубиках, за ним ближайшая частица в каждой клетке карты и сколько там видимых частиц.
@group(0) @binding(6) var<storage, read_write> tally: array<atomic<u32>>;
// Густота кубиков, свет в них, готовая карта глубины и карта тесноты.
@group(0) @binding(7) var<storage, read_write> cubes: array<f32>;
const CELLS = vec3i(${CELLS.join(', ')}); const VOLUME = ${VOLUME}; const PIXELS = ${PIXELS}; const CELL = 0.085; const MAP = vec2i(${MAP.join(', ')}); const WINDOW = vec2f(0.50, 0.70);

fn cube(c: vec3i) -> i32 { return (c.z * CELLS.y + c.y) * CELLS.x + c.x; }
fn isIn(c: vec3i) -> bool { return all(c >= vec3i(0)) && all(c < CELLS); }
// p — место относительно середины существа, в координатах глаза.
fn cellAt(p: vec3f) -> vec3f { return p / CELL + vec3f(CELLS) * 0.5; }
fn thick(p: vec3f) -> f32 { let c = vec3i(floor(cellAt(p))); if (!isIn(c)) { return 0.0; } return cubes[cube(c)]; }
fn sunward() -> vec3f { return seen(-0.42, 0.72, -0.55); }

@compute @workgroup_size(8, 8, 4) fn mass(@builtin(global_invocation_id) id: vec3u) {
    let c = vec3i(id); if (!isIn(c)) { return; }
    var sum = 0.0;
    for (var k = 0; k < 27; k++) {
        let d = vec3i(k % 3, k / 3 % 3, k / 9) - 1; if (!isIn(c + d)) { continue; }
        sum += (1.0 - exp(-f32(atomicLoad(&tally[cube(c + d)])) * 0.08)) / f32(1 << u32(dot(d, d)));
    }
    cubes[cube(c)] = sum / 8.0;
}
@compute @workgroup_size(8, 8, 4) fn lit(@builtin(global_invocation_id) id: vec3u) {
    let c = vec3i(id); if (!isIn(c)) { return; }
    atomicStore(&tally[cube(c)], 0u);
    let p = (vec3f(c) + 0.5 - vec3f(CELLS) * 0.5) * CELL; let sun = sunward(); var dark = 0.0;
    for (var k = 3; k < 15; k++) { dark += thick(p + sun * f32(k) * CELL * 1.1); }
    cubes[VOLUME + cube(c)] = exp(-dark * 0.7);
}
// Сколько солнца доходит до места на теле.
fn sunlight(p: vec3f) -> f32 {
    let q = cellAt(p) - 0.5; let c = vec3i(floor(q)); let f = fract(q);
    if (any(c < vec3i(0)) || any(c >= CELLS - 1)) { return 1.0; }
    var sum = 0.0;
    for (var k = 0; k < 8; k++) { let d = vec3i(k & 1, (k >> 1) & 1, k >> 2); let part = mix(1.0 - f, f, vec3f(d)); sum += cubes[VOLUME + cube(c + d)] * part.x * part.y * part.z; }
    return sum;
}

// Карта глубины: клетка около десяти точек экрана, хранит ближайшую к глазу частицу тела.
fn spot(at: vec3f) -> vec2i { let middle = nest(); return vec2i(floor(((at.xy / at.z - middle.xy / middle.z) / WINDOW + 0.5) * vec2f(MAP))); }
fn onMap(c: vec2i) -> bool { return all(c >= vec2i(0)) && all(c < MAP); }
fn leave(at: vec3f) { let c = spot(at); if (at.z > 0.3 && onMap(c)) { atomicMax(&tally[VOLUME + c.y * MAP.x + c.x], u32(max(40.0 - at.z, 0.0) * 1e6)); if (open(at) > 0.5) { atomicAdd(&tally[VOLUME + PIXELS + c.y * MAP.x + c.x], 1u); } } }
@compute @workgroup_size(8, 8) fn sift(@builtin(global_invocation_id) id: vec3u) {
    let c = vec2i(id.xy); if (!onMap(c)) { return; }
    var near = 0u;
    for (var k = 0; k < 5; k++) { let q = c + vec2i(select(0, k * 2 - 3, k == 1 || k == 2), select(0, k * 2 - 7, k > 2)); if (onMap(q)) { near = max(near, atomicLoad(&tally[VOLUME + q.y * MAP.x + q.x])); } }
    cubes[2 * VOLUME + c.y * MAP.x + c.x] = select(99.0, 40.0 - f32(near) / 1e6, near > 0u);
    var sum = 0u; for (var k = 0; k < 9; k++) { let q = c + vec2i(k % 3, k / 3) - 1; if (onMap(q)) { sum += atomicLoad(&tally[VOLUME + PIXELS + q.y * MAP.x + q.x]); } }
    cubes[2 * VOLUME + PIXELS + c.y * MAP.x + c.x] = max(f32(sum) / 9.0, f32(atomicLoad(&tally[VOLUME + PIXELS + c.y * MAP.x + c.x])));
}
// Сколько видимых частиц теснится вокруг места на экране.
fn crowd(at: vec3f) -> f32 {
    let middle = nest(); let q = ((at.xy / at.z - middle.xy / middle.z) / WINDOW + 0.5) * vec2f(MAP) - 0.5; let c = vec2i(floor(q)); let f = fract(q); var sum = 0.0;
    if (!onMap(c) || !onMap(c + 1)) { return 8.0; }
    for (var k = 0; k < 4; k++) { let d = vec2i(k & 1, k >> 1); let part = mix(1.0 - f, f, vec2f(d)); sum += cubes[2 * VOLUME + PIXELS + (c.y + d.y) * MAP.x + c.x + d.x] * part.x * part.y; }
    return sum;
}
@compute @workgroup_size(8, 8) fn wipe(@builtin(global_invocation_id) id: vec3u) { let c = vec2i(id.xy); if (onMap(c)) { let at = VOLUME + c.y * MAP.x + c.x; atomicStore(&tally[at], 0u); atomicStore(&tally[at + PIXELS], 0u); } }
// Видно ли место, или тело его закрыло.
fn open(at: vec3f) -> f32 {
    let c = spot(at); if (at.z < 0.3 || !onMap(c)) { return 1.0; }
    // Дальняя сторона едва просвечивает: иначе перёд и зад сливаются и тело кажется плоским.
    return 1.0 - 0.97 * smoothstep(0.05, 0.14, at.z - cubes[2 * VOLUME + c.y * MAP.x + c.x]);
}

// Сколько света проходит сквозь тело по лучу из точки p.
fn through(p: vec3f, way: vec3f, dark: f32) -> f32 {
    let half_ = vec3f(CELLS) * CELL * 0.5; let a = (-half_ - p) / way; let b = (half_ - p) / way;
    let low = min(a, b); let high = max(a, b); let start = max(max(low.x, max(low.y, low.z)), 0.0); let end = min(high.x, min(high.y, high.z));
    if (end <= start) { return 1.0; }
    var sum = 0.0; let leap = (end - start) / 9.0;
    for (var k = 0; k < 9; k++) { sum += thick(p + way * (start + leap * (f32(k) + 0.5))); }
    return exp(-sum * leap / CELL * dark);
}

// Свет на поверхности: солнце с тенью, блик, отражённый от земли свет и светлая кромка.
fn shine(p: vec3f, normal: vec3f, at: vec3f) -> f32 {
    let sun = sunward(); let view = -normalize(at); let sky = 0.5 + 0.5 * dot(normal, seen(0.0, 1.0, 0.0));
    let corner = exp(-0.55 * (thick(p + normal * 0.16) + thick(p + normal * 0.30))); let day = sunlight(p + normal * 0.10);
    let gleam = pow(max(dot(normal, normalize(sun + view)), 0.0), 36.0); let back = max(dot(normal, seen(0.80, 0.10, 0.45)), 0.0);
    let rim = pow(1.0 - max(dot(normal, view), 0.0), 4.0);
    return (0.03 + 0.11 * sky) * corner + (1.15 * max(dot(normal, sun), 0.0) + 1.1 * gleam) * day + (0.50 * back * back + 0.30 * rim * back) * corner;
}
`;
