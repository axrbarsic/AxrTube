// Кто куда летит при превращении. Каждой частице старой фигуры подбирается место в новой так, чтобы соседи остались соседями:
// обе фигуры режутся на доли с равным числом частиц по одной оси, доли — по второй, те — по третьей, и доля переходит в такую же долю.
// Тогда перетекает сама поверхность, а не облако точек. Работа разложена на пять кадров покоя.
const SLABS = 64, FINE_X = 1024, FINE_Y = 256, FINE_Z = 64;
// В воздухе частицы, чей номер по модулю 25 меньше 14.
const OF = 25, AIR = 14;

export const loomSize = count => (6 * count + 2 * (FINE_X + SLABS * FINE_Y + SLABS * SLABS * FINE_Z + SLABS + SLABS * SLABS)) * 4;

export const knitting = count => {
    const all = Math.ceil(count / 256), tables = Math.ceil((loomSize(count) / 4 - 6 * count) / 256);
    return [[['knitClear', tables], ['knitMark', all]], [['sumX', 1], ['binY', all]], [['sumY', 2 * SLABS / 16], ['binZ', all]], [['sumZ', 2 * SLABS * SLABS / 64], ['sumCells', 1], ['knitPlace', all]], [['knitTie', all]]];
};

export const loom = count => /* wgsl */`
@group(0) @binding(8) var<storage, read_write> loom: array<atomic<u32>>;
const CROWD = ${count}; const FLYERS = ${Math.floor(count / OF) * AIR + Math.min(count % OF, AIR)}u;
const SPOTS = ${2 * count}; const ORDER = ${4 * count}; const BY_X = ${6 * count}; const BY_Y = BY_X + ${2 * FINE_X}; const BY_Z = BY_Y + ${2 * SLABS * FINE_Y};
const SLAB = BY_Z + ${2 * SLABS * SLABS * FINE_Z}; const CELL_ = SLAB + ${2 * SLABS};
const DANCE = ${416 + 2 * 64 * 24};
fn isAir(id: u32) -> bool { return id % ${OF}u < ${AIR}u; }
// Место на поверхности задаёт зерно частицы. Их два: для нынешней фигуры и для следующей, роли меняются после каждого превращения.
fn slot(scene: i32) -> i32 { return ((i32(feed[DANCE + 12]) + scene + 1) & 1) * CROWD; }
fn seed(scene: i32, id: u32) -> u32 { return atomicLoad(&loom[slot(scene) + i32(id)]); }
fn flesh(scene: i32, s: u32) -> Skin { return skin(scene, fate(s), fate(s + 7000003u)); }
fn tilt() -> vec4f { return vec4f(feed[DANCE], feed[DANCE + 1], feed[DANCE + 2], feed[DANCE + 3]); }

fn spotOf(f: i32, id: u32) -> vec3i { let s = atomicLoad(&loom[SPOTS + f * CROWD + i32(id)]); return vec3i(vec3u(s, s >> 10u, s >> 20u) & vec3u(1023u)); }
// Доля, в которую попала полоска таблицы: до суммирования там числа частиц, после — сколько частиц лежит раньше.
fn share(first: i32, at: i32, size: i32, total: u32) -> i32 {
    let a = atomicLoad(&loom[first + at]); var b = total; if (at + 1 < size) { b = atomicLoad(&loom[first + at + 1]); }
    return min(i32((f32(a) + f32(b)) * ${SLABS / 2}.0 / f32(max(total, 1u))), ${SLABS - 1});
}
fn slabOf(f: i32, p: vec3i) -> i32 { return share(BY_X + f * ${FINE_X}, p.x, ${FINE_X}, FLYERS); }
fn cellOf(f: i32, p: vec3i) -> i32 { let n = f * ${SLABS} + slabOf(f, p); return n * ${SLABS} + share(BY_Y + n * ${FINE_Y}, p.y / ${1024 / FINE_Y}, ${FINE_Y}, atomicLoad(&loom[SLAB + n])); }
fn pile(first: i32, size: i32) -> u32 { var sum = 0u; for (var k = 0; k < size; k++) { let n = atomicLoad(&loom[first + k]); atomicStore(&loom[first + k], sum); sum += n; } return sum; }

@compute @workgroup_size(256) fn knitClear(@builtin(global_invocation_id) id: vec3u) { let at = u32(BY_X) + id.x; if (at < arrayLength(&loom)) { atomicStore(&loom[at], 0u); } }
@compute @workgroup_size(256) fn knitMark(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x; if (id >= u32(CROWD) || !isAir(id)) { return; }
    for (var f = 0; f < 2; f++) {
        let p = turned(tilt(), flesh(f + 1, select(seed(1, id), id, f == 1)).at); let q = vec3u(clamp((p / 4.6 + 0.5) * 1024.0, vec3f(0.0), vec3f(1023.0)));
        atomicStore(&loom[SPOTS + f * CROWD + i32(id)], q.x | (q.y << 10u) | (q.z << 20u)); atomicAdd(&loom[BY_X + f * ${FINE_X} + i32(q.x)], 1u);
    }
}
@compute @workgroup_size(1) fn sumX() { for (var f = 0; f < 2; f++) { let n = pile(BY_X + f * ${FINE_X}, ${FINE_X}); } }
@compute @workgroup_size(256) fn binY(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x; if (id >= u32(CROWD) || !isAir(id)) { return; }
    for (var f = 0; f < 2; f++) { let p = spotOf(f, id); atomicAdd(&loom[BY_Y + (f * ${SLABS} + slabOf(f, p)) * ${FINE_Y} + p.y / ${1024 / FINE_Y}], 1u); }
}
@compute @workgroup_size(16) fn sumY(@builtin(global_invocation_id) id: vec3u) { let n = i32(id.x); atomicStore(&loom[SLAB + n], pile(BY_Y + n * ${FINE_Y}, ${FINE_Y})); }
@compute @workgroup_size(256) fn binZ(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x; if (id >= u32(CROWD) || !isAir(id)) { return; }
    for (var f = 0; f < 2; f++) { let p = spotOf(f, id); atomicAdd(&loom[BY_Z + cellOf(f, p) * ${FINE_Z} + p.z / ${1024 / FINE_Z}], 1u); }
}
@compute @workgroup_size(64) fn sumZ(@builtin(global_invocation_id) id: vec3u) { let n = i32(id.x); atomicStore(&loom[CELL_ + n], pile(BY_Z + n * ${FINE_Z}, ${FINE_Z})); }
@compute @workgroup_size(1) fn sumCells() { for (var f = 0; f < 2; f++) { let n = pile(CELL_ + f * ${SLABS * SLABS}, ${SLABS * SLABS}); } }
@compute @workgroup_size(256) fn knitPlace(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x; if (id >= u32(CROWD) || !isAir(id)) { return; }
    for (var f = 0; f < 2; f++) {
        let p = spotOf(f, id); let c = cellOf(f, p);
        let rank = atomicLoad(&loom[CELL_ + c]) + atomicAdd(&loom[BY_Z + c * ${FINE_Z} + p.z / ${1024 / FINE_Z}], 1u);
        atomicStore(&loom[ORDER + f * CROWD + i32(rank)], id);
    }
}
@compute @workgroup_size(256) fn knitTie(@builtin(global_invocation_id) which: vec3u) {
    if (which.x >= FLYERS) { return; } let rank = ORDER + i32(which.x);
    let id = atomicLoad(&loom[rank]); atomicStore(&loom[slot(2) + i32(id)], atomicLoad(&loom[rank + CROWD]));
    // Её место в очереди вдоль оси, от 0 до 1: по нему частицы трогаются и делятся на нити поровну.
    pull[id].w = f32(which.x) / f32(FLYERS);
}
`;
