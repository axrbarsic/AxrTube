// Искривление пространства: одна и та же постройка в разных пространствах — разные фигуры. Двойник — warp() в gpu/kinds/figure.js.
const { exp, sin, cos, atan2, hypot, floor } = Math;

// Двенадцать чисел: волна по высоте, сужение, доли, чаша, седло, скрутка, изгиб. power — насколько смело гнуть.
export function bend({ b, chance }, power) {
    const on = (part, low, high) => chance(part * (0.5 + 0.5 * power)) ? b(low, high) * power * (chance(0.5) ? 1 : -1) : 0;
    return [on(0.6, 0.15, 0.6), b(1.2, 5), b(0, 6.28), on(0.5, 0.15, 0.5), on(0.5, 0.12, 0.42), floor(b(2, 8)), b(-3, 3), on(0.45, 0.15, 0.6),
        on(0.4, 0.1, 0.38), floor(b(2, 6)), on(0.5, 0.4, 2), on(0.5, 0.12, 0.42)];
}

export function warp([x, y, z], o) {
    const a = atan2(z, x), r = hypot(x, z) * exp(o[0] * sin(o[1] * y + o[2])) * (1 + o[3] * y / 1.3) * (1 + o[4] * cos(o[5] * a + o[6] * y)), t = a + o[10] * y;
    return [r * cos(t) + o[11] * y * y, y + o[7] * r * r + o[8] * r * cos(o[9] * a), r * sin(t)];
}
