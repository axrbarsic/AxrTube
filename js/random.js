// Вся случайность страницы. Источник — система: она постоянно подмешивает физический шум микросхемы. Формул вроде Math.random здесь нет.
const pool = new Uint32Array(4096);
let left = 0;

export function word() {
    if (!left) left = crypto.getRandomValues(pool).length;
    return pool[--left];
}
export const next = () => word() / 4294967296;
export const between = (low, high) => low + next() * (high - low);
export const chance = part => next() < part;

// Случайные байты прямо для видеокарты: по 64 КБ, больше система за раз не отдаёт.
export function noise(words) {
    const all = new Uint32Array(words);
    for (let n = 0; n < words; n += 16384) crypto.getRandomValues(all.subarray(n, Math.min(n + 16384, words)));
    return all;
}

// Зерно сцены — 384 случайных бита, это около 10 в 115-й степени вариантов: больше, чем атомов в видимой Вселенной (10 в 80-й).
export function newCode() {
    let whole = 0n;
    for (let n = 0; n < 12; n++) whole = whole << 32n | BigInt(word());
    return whole.toString(36);
}

function lane(whole, c, d) {
    let a = Number(whole & 0xffffffffn) | 0, b = Number(whole >> 32n & 0xffffffffn) | 0;
    const step = () => {
        const t = (a + b | 0) + d | 0;
        d = d + 1 | 0; a = b ^ b >>> 9; b = c + (c << 3) | 0; c = (c << 21 | c >>> 11) + t | 0;
        return t >>> 0;
    };
    for (let n = 0; n < 12; n++) step();
    return step;
}

// Разворачивает код в числа сцены: понравившуюся можно вырастить заново. Короткие коды первой версии читаются по-прежнему.
export function luck(code) {
    let whole = 0n;
    for (const c of code) whole = whole * 36n + BigInt(parseInt(c, 36) || 0);
    const lanes = [lane(whole, 0x9e3779b9 | 0, 1)];
    if (code.length > 13) for (const n of [64n, 192n]) lanes.push(lane(whole >> n, Number(whole >> n + 64n & 0xffffffffn) | 0, Number(whole >> n + 96n & 0xffffffffn) | 0));
    if (code.length > 13) lanes.push(lane(whole >> 320n, 0x243f6a88, 1));
    const next = () => lanes.reduce((sum, step) => (sum ^ step()) >>> 0, 0) / 4294967296;
    const between = (low, high) => low + next() * (high - low);
    return { next, between, four: () => [next(), next(), next(), next()], pick: list => list[Math.floor(next() * list.length)], chance: part => next() < part };
}
