// Зерно сцены — 64 случайных бита от системы. По коду любую понравившуюся сцену можно вырастить заново.
export function newCode() {
    const [a, b] = crypto.getRandomValues(new Uint32Array(2));
    return (BigInt(a) << 32n | BigInt(b)).toString(36);
}

export function luck(code) {
    let whole = 0n;
    for (const c of code) whole = whole * 36n + BigInt(parseInt(c, 36) || 0);
    let a = Number(whole & 0xffffffffn) | 0, b = Number(whole >> 32n & 0xffffffffn) | 0, c = 0x9e3779b9 | 0, d = 1;
    const next = () => {
        const t = (a + b | 0) + d | 0;
        d = d + 1 | 0; a = b ^ b >>> 9; b = c + (c << 3) | 0; c = (c << 21 | c >>> 11) + t | 0;
        return (t >>> 0) / 4294967296;
    };
    for (let n = 0; n < 12; n++) next();
    const between = (low, high) => low + next() * (high - low);
    return { next, between, four: () => [next(), next(), next(), next()], pick: list => list[Math.floor(next() * list.length)], chance: part => next() < part };
}
