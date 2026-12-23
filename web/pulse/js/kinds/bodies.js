// Двойник gpu/kinds/bodies.js: по нему процессор примеряет тело к экрану и сравнивает с прежними.
const { sin, cos, exp, floor, hypot, max, abs, PI } = Math, TAU = 6.2832;
const pow = (x, n) => max(x, 0.001) ** n, grid = (x, n) => n > 0.5 ? (floor(x * n) + 0.5) / n : x, fract = x => x - floor(x);
const cross = ([a, b, c], [x, y, z]) => [b * z - c * y, c * x - a * z, a * y - b * x], unit = q => { const n = hypot(...q) || 1; return q.map(x => x / n); };

function ripple(p, u, v, t) {
    const i = floor(u[0] * p[0]), y = i / p[0] * p[1], k = (p[2] + p[3] * sin(y * p[4] - t * p[5])) * cos(i * p[6]);
    const far = y / 8 - p[7], r = hypot(k, far) + p[8] * sin(y * p[9] + t * p[10]);
    const q = p[11] * sin(k * 2) + sin(y * p[12]) * k * (p[13] + p[14] * sin(far * p[15] - r * p[16] + t * p[17]));
    const turn = r * p[18] + r * r * p[19] - t * p[20], side = v[1] < 0.5 ? 1 : -1;
    return [q * sin(turn) + r * 39, (q + p[21] * cos(turn)) * (1 + (side - 1) * p[22]), q * cos(turn) * 0.6 + p[23] * k * sin(far + t)].map(x => x / 40);
}

function anatomy(p, u, v, t) {
    const isSkin = u[3] < p[2], limbs = p[16], one = floor(u[0] * limbs);
    const s = isSkin ? (v[0] < 0.5 ? u[0] : grid(u[0], p[0])) : p[17] + (p[18] - p[17]) * (one + 0.5) / limbs;
    let x = 0, y = 0;
    for (let k = 0; k < 10; k++) { const q = s * (k + 0.5) / 10, step = exp(q * p[13]) * s / 10; x += cos(q * p[12]) * step; y += sin(q * p[12]) * step; }
    const ax = cos(s * p[12]), ay = sin(s * p[12]), big = exp(s * p[13]), wave = p[14] * sin(s * p[15] - t * p[10]) * (0.3 + s), spine = [x - ay * wave, y + ax * wave, 0];
    const thick = p[11] * big * pow(s, p[6]) * pow(1 - s, p[7]) * 2 * (1 + p[9] * sin(s * p[8] * TAU - t * p[10] * 1.6));
    if (isSkin) {
        const a = (v[0] < 0.5 ? grid(u[1], p[1]) : u[1]) * TAU, r = thick * (1 + p[4] * cos(p[3] * a + s * 4));
        return [spine[0] - ay * cos(a) * r, spine[1] + ax * cos(a) * r, sin(a) * r * p[5]];
    }
    const a = p[33] > 0.5 ? one * 2.39996 : v[1] < 0.5 ? PI : 0, l = u[1], lean = p[23], out = [-ay * cos(a), ax * cos(a), sin(a)], ahead = [ax, ay, 0], c = p[20];
    const reach = p[19] * big * pow(sin((one + 0.5) / limbs * PI), p[32]), far = sin(c * l) / c, bent = (1 - cos(c * l)) / c + p[21] * l * sin(l * 7 - t * p[22] + one * 0.7);
    const fork = (v[2] < 0.5 ? 1 : -1) * p[34] * max(l - 0.45, 0), strand = (floor(v[0] * p[35]) - 0.5 * (p[35] - 1)) * 0.03, side = cross(out, ahead);
    return [0, 1, 2].map(n => spine[n] + out[n] * thick * 0.9 + reach * ((out[n] * cos(lean) + ahead[n] * sin(lean)) * far
        + (ahead[n] * cos(lean) - out[n] * sin(lean)) * (bent + fork + strand * (1 - l * 0.6))) + side[n] * reach * fork * 0.5);
}

function radial(p, u, v, t) {
    const isRing = v[0] < p[10], h = (isRing ? grid(u[1], p[0]) : u[1]) * 3.14159, a = (isRing ? u[0] : grid(u[0], p[1])) * TAU + p[9] * h;
    const shell = floor(v[1] * p[6]), wave = abs(sin(p[2] * a * 0.5 + t * p[8]) * sin(p[3] * h)) ** p[5];
    const r = (1 + p[4] * wave) * (1 - shell / p[6] * 0.75) * (1 + p[11] * sin(t * 1.7 + h * 2 + shell));
    return [cos(h) * p[7] * r, sin(h) * cos(a) * r, sin(h) * sin(a) * r];
}

function branch(p, u, v, t) {
    let a = floor(v[0] * p[8]) / p[8] * TAU, b = 0, size = 1, x = u[0];
    const at = [0, 0, 0], end = floor(u[1] * p[1]);
    for (let k = 0; k < 7 && k <= end; k++) {
        const part = k === end ? u[3] : 1, bow = p[7] * part + p[4] * sin(t * p[5] + k * 1.3 + a) * part;
        [cos(a + bow) * cos(b), sin(a + bow) * cos(b), sin(b)].forEach((d, n) => { at[n] += d * size * part; });
        x *= p[0];
        const turn = floor(x) / max(p[0] - 1, 1) * 2 - 1;
        x = fract(x); a += bow + turn * p[2]; b += turn * p[6] * (k & 1 ? -1 : 1); size *= p[3];
    }
    return at;
}

function ribbon(p, u, v, t) {
    const isFringe = v[0] < p[14], s = (isFringe ? grid(u[0], p[13]) : u[0]) * TAU, turn = [p[3] + t * p[12], p[4] + 0.7 * t * p[12], p[5] - 0.8 * t * p[12]], late = [turn[2], turn[0], turn[1]];
    const at = [0, 1, 2].map(n => sin(p[n] * s + turn[n]) + p[9] * sin(p[6 + n] * s - late[n])), way = [0, 1, 2].map(n => p[n] * cos(p[n] * s + turn[n]) + p[9] * p[6 + n] * cos(p[6 + n] * s - late[n]));
    const flat = unit(cross(way, [0.3 + 0.4 * at[0], 0.5 + 0.4 * at[1], 0.8 + 0.4 * at[2]])), up = unit(cross(flat, way));
    const l = (isFringe ? u[1] : grid(u[1], p[15])) - 0.5, frill = p[11] * sin(s * p[16] - t * 2) * abs(l) * 2, wide = p[10] * (1 + 0.7 * sin(s * p[17] + turn[0]));
    return at.map((x, n) => x + (flat[n] * l + up[n] * frill) * wide);
}

const BODIES = [ripple, anatomy, radial, branch, ribbon];
export const body = (p, u, v, t) => BODIES[p[28]](p, u, v, t);
