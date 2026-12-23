// Двойник gpu/genome.js для процессора: по нему сцену примеряют к экрану и сравнивают с прежними до показа.
const { sin, cos, abs, sqrt, floor, exp, max, min, hypot, acos, asin, PI } = Math, tau = 2 * PI;
const fract = x => x - floor(x), mix = (a, b, t) => a + (b - a) * t, clamp = (x, a, b) => min(max(x, a), b);
const spin = (x, y, t) => { const c = cos(t), s = sin(t); return [x * c - y * s, x * s + y * c]; };
const ball = (u, v) => { const z = v * 2 - 1, r = sqrt(max(1 - z * z, 0)); return [r * cos(u * tau), z, r * sin(u * tau)]; };
const order = (p, axis) => axis === 1 ? [p[1], p[2], p[0]] : axis === 2 ? [p[2], p[0], p[1]] : p;
const restore = (p, axis) => axis === 1 ? [p[2], p[0], p[1]] : axis === 2 ? [p[1], p[2], p[0]] : p;
const stairs = (x, n) => n > 0.5 ? (floor(x * n) + 0.5) / n : x;
const superform = (t, m, [x, y, z]) => clamp(max(abs(cos(m * t / 4)) ** y + abs(sin(m * t / 4)) ** z, 1e-4) ** (-1 / x), 0.15, 1.8);
const three = f => [f(0), f(1), f(2)];

function root({ base, a, b, c }, u, t) {
    const q = three(n => stairs(u[n], base[n + 1])), s = q[0] * tau;
    switch (base[0]) {
    case 0: return three(n => (q[n] * 2 - 1) * (0.4 + a[n]));
    case 1: { const k = mix(1, q[2] ** 0.4, a[0]); return ball(q[0], q[1]).map(x => x * k); }
    case 2: { const r = (0.12 + 0.4 * a[0]) * mix(1, sqrt(q[2]), a[1]), v = q[1] * tau + floor(a[2] * 5) * s, far = 0.75 + r * cos(v); return [far * cos(s), far * sin(s), r * sin(v)]; }
    case 3: { const h = q[1] * 2 - 1, r = mix(a[0], a[1], q[1]) + a[2] * h * h, k = mix(1, sqrt(q[2]), a[3]); return [h * 1.4 * k, r * cos(s) * k, r * sin(s) * k]; }
    case 4: return three(n => sin((1 + floor(a[n] * 6)) * s + c[n] * tau + t * 0.2) + 0.5 * a[3] * sin((1 + floor(b[n] * 9)) * s + c[(n + 2) % 3] * tau));
    case 5: { const p = asin(clamp(q[1] * 2 - 1, -1, 1)), r = superform(s - 3.14159, 2 + floor(a[0] * 9), three(n => 0.35 + b[n] * 2.6)),
        e = superform(p, 1 + floor(a[1] * 7), three(n => 0.6 + c[n] * 2.6)), k = mix(1, q[2], a[3] * 0.5); return [r * cos(s) * e * cos(p) * k, r * sin(s) * e * cos(p) * k, e * sin(p) * k]; }
    case 6: { const d = ball(q[0], q[1]), v = acos(clamp(d[1], -1, 1)), n = three(i => 1 + floor(a[i] * 8)),
        r = (0.65 + 0.4 * sin(n[0] * s + b[0] * tau + t * 0.3) * sin(n[1] * v) + 0.25 * a[3] * cos(n[2] * v - n[0] * s)) * mix(1, q[2], b[3] * 0.5); return d.map(x => x * r); }
    case 7: { const r = q[0] ** (0.4 + a[0]), arms = 1 + floor(a[1] * 7), v = floor(q[1] * arms) / arms * tau + r * (2 + 12 * a[2]) + q[2] * a[3];
        return [r * cos(v), r * sin(v), (b[0] - 0.5) * 2 * r * r + (q[2] - 0.5) * b[1] * 0.5]; }
    default: return three(n => sin((1 + floor(a[n] * 5)) * s + c[n] * tau) + (q[1] - 0.5) * (0.4 + 1.6 * a[3]) * cos((1 + floor(b[n] * 5)) * s + c[(n + 1) % 3] * tau + t * 0.3));
    }
}

function change(p0, { head: [kind, axis, rate], a, b }, h, t, voice) {
    const time = t * rate, live = 0.7 + 0.6 * voice;
    let p = order(p0, axis), [x, y, z] = p;
    const r = hypot(x, y, z), xy = v => { [x, y] = spin(x, y, v); }, yz = v => { [y, z] = spin(y, z, v); };
    switch (kind) {
    case 0: yz(x * (a[0] - 0.5) * 9 * live + time); break;
    case 1: { const k = (0.08 + 0.34 * a[3]) * live; [x, y, z] = three(n => p[n] + k * sin(p[(n + 1) % 3] * (1 + 5 * a[n]) + b[n] * tau + time * [1, 1.3, 0.8][n])); break; }
    case 2: [x, y, z] = three(n => abs(p[n]) - (0.15 + 0.6 * a[n])); xy(b[0] * tau + time * 0.3); yz(b[1] * tau); break;
    case 3: { const n = 2 + floor(a[0] * 9), k = floor(h * n * 2), mirror = fract(k * 0.5) > 0.25 ? -1 : 1; x += a[1] * 1.2; y *= mirror;
        xy(floor(k * 0.5) / n * tau + time * 0.4); if (a[2] >= 0.5) z *= mirror; break; }
    case 4: { const c = three(n => p[n] - (a[n] - 0.5) * 0.9), k = (0.25 + 0.6 * a[3]) / (c[0] ** 2 + c[1] ** 2 + c[2] ** 2 + 0.10 + 0.25 * b[0]); [x, y, z] = c.map(v => v * k); break; }
    case 5: { const k = 1 + (0.12 + 0.35 * a[0]) * live * sin(r * (3 + 12 * a[1]) - time * 3 + b[0] * tau); x *= k; y *= k; z *= k; break; }
    case 6: xy((a[0] - 0.5) * 10 * live * exp(-(x * x + y * y) * (0.5 + 2.5 * a[1])) + time * 0.5); break;
    case 7: { const n = 2 + floor(a[0] * 6), k = floor(h * n), v = k / n * tau + time * 0.5, small = 0.28 + 0.4 * a[1], far = 0.6 + 0.6 * a[3];
        xy(k * b[0] * tau); x *= small; y *= small; z *= small;
        if (a[2] > 0.5) { x += (k - 0.5 * (n - 1)) * 1.5 * small; y += 0.3 * sin(v); z += 0.3 * cos(v); }
        else { x += cos(v) * far; y += sin(v) * far; z += (a[3] - 0.5) * sin(v * 2) * far; } break; }
    case 8: { const v = x * (a[0] - 0.5) * 3.6 * live + 0.2 * sin(time); x *= 0.6; y += 0.5; xy(v); break; }
    case 9: { const n = 2 + floor(a[0] * 6), k = mix(1, (floor(r * n) + 0.5) / n / max(r, 0.05), 0.6 + 0.4 * a[1]); x *= k; y *= k; z *= k; break; }
    case 10: { const k = three(n => 1 + 2.2 * a[n]), part = 0.45 + 0.55 * a[3], e = [sin(k[0] * y + b[0] * tau) - cos(k[1] * x + time * 0.4),
        sin(k[1] * z + b[1] * tau) - cos(k[2] * y), sin(k[2] * x + b[2] * tau) - cos(k[0] * z)]; [x, y, z] = three(n => mix(p[n], e[n] * 0.8, part)); break; }
    case 11: xy(a[0] * tau + time * 0.3); yz(a[1] * tau); x *= 0.45 + 1.1 * b[0]; y *= 0.45 + 1.1 * b[1]; z *= 0.45 + 1.1 * b[2]; x += (a[2] - 0.5) * y * 1.4; break;
    case 12: { const k = 2.4 + 4 * a[0]; let w = [...p];
        for (let i = 0; i < 3; i++) { const q = w.map((v, n) => v * k + b[n] * tau + time * 0.6), s = q.map(sin), c = q.map(cos), slope = three(n => c[n] * c[(n + 1) % 3] - s[n] * s[(n + 2) % 3]),
            g = (s[0] * c[1] + s[1] * c[2] + s[2] * c[0] - (a[1] - 0.5)) / max(slope[0] ** 2 + slope[1] ** 2 + slope[2] ** 2, 0.3) / k; w = w.map((v, n) => v - slope[n] * g); }
        [x, y, z] = w; break; }
    case 13: { let e = h; const n = 3 + floor(a[0] * 4), small = 0.36 + 0.2 * a[1];
        for (let i = 0; i < 4; i++) { e = fract(e * 7.31 + 0.137); const k = floor(e * n); e = fract(e * n); const v = k / n * tau + time * 0.2 + b[0];
            xy(b[1] * 2); x = x * small + cos(v) * (1 - small); y = y * small + sin(v) * (1 - small); z = z * small + (a[2] - 0.5) * 2 * cos(k * 2.4) * (1 - small); } break; }
    default: { const k = mix(r / max(abs(x), abs(y), abs(z), 0.05), r / max(abs(x) + abs(y) + abs(z), 0.05) * 1.4, a[0]) * (0.8 + 0.4 * a[1]); x *= k; y *= k; z *= k; }
    }
    return restore([x, y, z], axis);
}

// Точка сцены до примерки к экрану.
export function raw(g, u, h, t, voice) {
    let p = root(g, u, t);
    g.steps.forEach((o, i) => {
        p = change(p, o, fract(h[i & 3] * (1 + 16 * floor(i / 4)) + o.head[3]), t, voice);
        const k = 1 / max(1, hypot(...p) / 4);
        p = p.map(x => x * k);
    });
    return p;
}

export function fitted(g, p) {
    const q = order(p.map((x, n) => x - g.fit[n]), g.axis).map((x, n) => x * g.fit[3] * (n ? 1 : g.stretch)), k = 1 / max(1, hypot(...q) / 5);
    return q.map(x => x * k);
}
