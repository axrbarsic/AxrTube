// Числа трёх плоских эффектов: смысл каждого — в одноимённом файле gpu/kinds.
const table = fill => dice => { const p = new Array(64).fill(0); fill(p, dice); return p; };

export const web = {
    name: 'Сеть', pace: 1.2,
    grow: table((p, { between: b, next, chance }) => {
        const wide = Math.exp(b(0, 1.2));
        for (const at of [0, 20]) {
            p.splice(at, 4, b(3, 14) * wide, b(-2, 34) * wide, b(0.4, 3), 0);
            p.splice(at + 4, 4, b(0.25, 1.3), b(-0.2, 1.1), b(0.4, 3), 0);
            p.splice(at + 8, 4, b(0.1, 0.8), b(-0.05, 1.1), b(0.4, 3), 0);
            p.splice(at + 12, 4, b(0.7, 1.7), b(-0.5, 1.9), b(0.4, 3), 0);
        }
        p.splice(16, 4, Math.exp(b(-8, -4.2)), chance(0.5) ? next() : 0, b(0, 12), b(0.05, 0.24));
        p.splice(36, 4, next(), next(), b(0.78, 0.95), 0);
    }),
    tone: it => ({ grain: it.grain * 0.62, contrast: it.contrast }),
};

export const fluid = {
    name: 'Жидкость', pace: 1.3,
    grow: table((p, { between: b, next, chance }) => {
        for (let n = 0; n < 7; n++) p.splice(n * 8, 8, next(), next(), next(), chance(0.5) ? next() : 0, b(0.3, 2.5), next(), next() ** 2, b(0.5, 5));
        p.splice(56, 8, next(), next(), 0, 0, b(0.1, 0.6), Math.exp(b(6.3, 7.8)), b(1, 14), 0);
    }),
    tone: it => ({ grain: it.grain * 0.8 }),
};

export const life = {
    name: 'Жизнь', pace: 1.6,
    grow: table((p, { between: b, next, chance }) => {
        // Кто к кому тянется: знак и сила независимы в обе стороны, поэтому породы гоняются друг за другом.
        for (let n = 0; n < 32; n++) p[n] = b(-1, 1);
        // К своим тянет почти всегда, иначе породы не собираются в тела.
        for (let n = 0; n < 8; n++) p[n < 4 ? n * 5 : (n + 3) % 8 * 4 + 7 - n] = b(0.3, 1.8);
        p.splice(32, 12, b(2.6, 4.4), b(1.3, 1.9), b(0.10, 0.2), b(5, 12), b(0.25, 0.9), b(3000, 8000), chance(0.5) ? b(0, 1.2) : 0, b(0.01, 0.25), next(), next(), 0, 0);
    }),
    tone: it => ({ grain: it.grain * 0.75 }),
};
