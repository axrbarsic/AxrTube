// Повороты: [x, y, z, w].
export const still = () => [0, 0, 0, 1];
export const around = (angle, [x, y, z]) => { const s = Math.sin(angle / 2); return [x * s, y * s, z * s, Math.cos(angle / 2)]; };
export const times = ([ax, ay, az, aw], [bx, by, bz, bw]) => [
    aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
    aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz];
export const unit = v => { const n = Math.hypot(...v) || 1; return v.map(x => x / n); };
export const blend = (a, b, t) => {
    let dot = a.reduce((sum, x, n) => sum + x * b[n], 0);
    if (dot < 0) { b = b.map(x => -x); dot = -dot; }
    if (dot > 0.9995) return unit(a.map((x, n) => x + (b[n] - x) * t));
    const whole = Math.acos(dot), p = Math.sin((1 - t) * whole) / Math.sin(whole), q = Math.sin(t * whole) / Math.sin(whole);
    return a.map((x, n) => x * p + b[n] * q);
};
export const columns = ([x, y, z, w]) => [
    [1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0],
    [2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0],
    [2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0]];
