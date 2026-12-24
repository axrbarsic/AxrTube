import { numbers } from './spring.js';
import { figure } from './figure.js';
import { terrain, ROWS, COLUMNS, FEED } from './terrain.js';
import { loom, loomSize, knitting } from './loom.js';
import { dance } from './dance.js';
import { volume, CELLS, VOLUME, MAP, PIXELS } from './volume.js';

// «Полёт»: один рой на всё. Одни частицы лежат на волнах, из других собрана фигура. Превращение — в dance.js, кто куда летит — в loom.js.
const COUNT = 400_128, BOXES = [CELLS[0] / 8, CELLS[1] / 8, CELLS[2] / 4];

// Места частиц уже повёрнуты к глазу: вправо, вверх, вдаль.
const camera = /* wgsl */`
fn bulk(m: Mote) -> f32 { return m.was.w; }
fn project(q: vec3f, x: vec4f, y: vec4f, z: vec4f) -> vec4f { return vec4f(q.xy * 1.45 * w.size.y * 0.5 / max(q.z, 0.01), 0.6, q.z); }
`;

export const aloft = { count: COUNT, light: 1, camera, runs: [['mass', ...BOXES], ['lit', ...BOXES], ['sift', MAP[0] / 8, MAP[1] / 8], ['wipe', MAP[0] / 8, MAP[1] / 8], ['rise', COLUMNS / 8, Math.ceil(ROWS / 8)], ['hide', COLUMNS / 16], ['fly', COUNT / 256]],
    grids: [FEED * 4, ROWS * COLUMNS * 16, COUNT * 16, (VOLUME + 2 * PIXELS) * 4, 2 * (VOLUME + PIXELS) * 4, loomSize(COUNT)], jobs: knitting(COUNT), code: numbers + terrain + volume + figure + loom(COUNT) + dance + /* wgsl */`
@group(0) @binding(5) var<storage, read_write> pull: array<vec4f>;

// Вольные частицы: звёзды, пыль навстречу и шлейф за существом. Их место известно точно, пружина им не нужна.
const STARS = 0.02; const DUST = 0.06; const WAKE = 0.13;
fn astray(u: vec4f, v: vec4f, body: vec3f) -> vec4f {
    if (v.w < STARS) {
        let a = (fract(v.x - feed[4] / 1.8) - 0.5) * 1.8; let b = v.z * v.z * 1.1 - 0.12;
        let at = seen(sin(a) * cos(b), sin(b), cos(a) * cos(b)) * 9.0;
        return vec4f(at, (0.5 + 5.0 * pow(u.x, 6.0)) * above(at, true) * open(at));
    }
    if (v.w < DUST) {
        let p = (fract((v.xyz * vec3f(7.0, 5.0, 8.0) - eye()) / vec3f(7.0, 5.0, 8.0) + vec3f(0.5, 0.5, 0.0)) - vec3f(0.5, 0.5, 0.0)) * vec3f(7.0, 5.0, 8.0);
        let at = seen(p.x, p.y, p.z); return vec4f(at, 0.30 * smoothstep(8.0, 5.0, p.z) * above(at, false));
    }
    let age = fract(v.x * 53.0 + feed[7] * 0.5 * (0.7 + 0.6 * v.y));
    let at = nest() + body * (1.0 + 0.5 * age) + seen(0.0, 0.25 * age, -age * feed[15] * 0.55) + wind(body + v.xyz, feed[7]) * 0.12 * age;
    return vec4f(at, 0.55 * (1.0 - age) * (1.0 - age) * smoothstep(0.0, 0.08, age));
}
fn face(p: vec3f) -> vec3f { let q = w.turn[0].xyz * p.x + w.turn[1].xyz * p.y + w.turn[2].xyz * p.z; return vec3f(-q.y, q.x, -q.z); }

@compute @workgroup_size(256) fn fly(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    if (w.isNew != 0) { atomicStore(&loom[id], id); atomicStore(&loom[CROWD + i32(id)], id); }
    let v = fate(id + 7000003u); let m = motes[id]; let home = nest();
    var at = vec3f(0.0); var heat = 0.0; var bulk = 0.8;
    if (isAir(id)) {
        var one = flesh(1, seed(1, id)); var way = Way(one.at, 0.0, 0.0, 0.0);
        if (w.phase > 0.0) {
            let two = flesh(2, seed(2, id)); way = travel(one.at, two.at, pull[id].w, v);
            one = Skin(way.at, normalize(mix(one.normal, two.normal, way.part) + 0.0001), mix(one.shine, two.shine, way.part));
        }
        // Не камень, а сгусток дымки: частицы чуть парят над поверхностью, каждая седьмая отходит дальше и плывёт.
        var goal = one.at; let loose = fract(v.y * 29.3 + v.x * 5.1); let blow = wind(goal * 1.7 + v.xyz * 0.3, feed[7] * 1.4);
        let mist = select(0.003 + 0.013 * loose * loose, 0.02 + 0.10 * fract(loose * 91.0), loose > 0.86);
        goal += (one.normal * mist + blow * mist * 0.32) * (1.0 - 0.7 * way.arc);
        let was = select(m.speed.xyz, goal, w.isNew != 0); let pace = select(pull[id].xyz, vec3f(0.0), w.isNew != 0);
        let haste = 20.0 + 10.0 * v.z; let gap = was - goal; let k = pace + haste * gap; let fade = exp(-haste * w.dt);
        let here = goal + (gap + k * w.dt) * fade;
        pull[id] = vec4f((pace - haste * k * w.dt) * fade, pull[id].w); motes[id].speed = vec4f(here, 0.0);
        let wide_ = mix(w.s[16 + 8].w, w.s[32 + 8].w, way.part); let body = face(here);
        if (v.w < WAKE) { let free = astray(fate(id), v, body); at = free.xyz; heat = free.w; } else {
            at = home + body; bulk = select(1.25, 3.6, loose > 0.86) * clamp(sqrt(wide_), 0.6, 1.15);
            let cell = vec3i(floor(cellAt(body))); let flow = smoothstep(0.0, 0.5, way.arc);
            if (loose <= 0.86) { leave(at); if (isIn(cell)) { atomicAdd(&tally[cube(cell)], 1u); } }
            var normal = face(one.normal); if (flow > 0.0) { normal = normalize(mix(normal, slope(body, normal), flow) + 1e-5); }
            // Чем теснее частицам на экране, тем слабее светит каждая: яркость места задаёт свет на поверхности, а не число частиц в нём.
            let facing = max(-dot(normal, at) / length(at), flow * 0.35); let seen_ = open(at); let room = pow(9.0 / max(crowd(at), 3.0), mix(1.12, 0.45, flow));
            // Свет считается только там, где поверхность видна.
            if (facing > -0.05 && seen_ > 0.0) {
                heat = (0.03 + 2.9 * pow(shine(body, normal, at), 1.5)) * (1.0 + 1.5 * step(one.shine, 0.5) * one.shine) + select(0.0, one.shine * 0.8, one.shine > 0.5);
                heat *= 0.14 * room * smoothstep(-0.05, 0.12, facing);
            }
            // Густота гуляет по телу медленными волнами: где-то плотнее, где-то сквозит.
            let q = body * 2.6 + vec3f(0.0, feed[7] * 0.22, feed[7] * 0.15); let thin = 0.5 + 0.5 * sin(q.x + 1.7 * sin(q.y * 1.3 + q.z)) * sin(q.y * 1.1 + 1.3 * sin(q.z * 1.4 - q.x));
            heat *= (0.58 + 0.60 * thin) * select(1.0, 0.075, loose > 0.86);
            // В потоке нити светятся сами, и по ним бегут огоньки.
            heat = heat * mix(1.0, 0.55, flow) + (0.07 * flow + 0.7 * way.spark) * seen_ * select(1.0, 0.1, loose > 0.86);
            // Воздух между ближним и дальним боком: чем дальше от глаза, тем темнее.
            heat *= exp(clamp((length(home) - length(at)) * 0.8, -1.5, 0.35)) * above(at, false);
        }
    } else {
        let ground = onWaves(fate(id), v, vec4f(home, 0.35));
        at = select(ground.xyz, vec3f(0.0, 0.0, -1.0), ground.z < 0.0); heat = ground.w;
    }
    // Перескочившая на новое место загорается там заново, а не чертит полосу через экран.
    let jumped = w.isNew != 0 || distance(at, m.at.xyz) > 0.5 + 12.0 * w.dt;
    motes[id].at = vec4f(at, select(m.at.w + (heat - m.at.w) * min(w.dt * 14.0, 1.0), 0.0, jumped));
    motes[id].was = vec4f(select(m.at.xyz, at, jumped), bulk);
}
` };
