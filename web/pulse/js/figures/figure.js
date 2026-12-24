// Фигуры «Полёта»: чертёж выбирает породу, числа внутри неё придумывает случай. Каждая фигура — до 64 деталей, а с повторами до нескольких сотен.
// Непохожесть держится на трёх вещах: породы скрещиваются, пространство гнётся, а из заготовок берётся самая далёкая от всех прежних.
import { Kit } from './kit.js';
import { castle, pagoda, ship, engine } from './built.js';
import { supershape, knot, cage, spiral, golden } from './math.js';
import { bend } from './warp.js';
import { gap } from './mark.js';
import { snow, crystal, flower, medusa, beast, tree, wild } from './grown.js';

// Чертёж, наклон вперёд от и до, как быстро поворачивается, насколько смело гнуть пространство. Замок стоит ровно и виден чуть сверху, снежинка показывает лицо.
const PLANS = [[castle, -0.85, -0.4, 0.4, 0.45], [pagoda, -0.7, -0.25, 0.4, 0.6], [ship, -0.8, -0.2, 0.35, 0.4], [engine, -0.6, 0.6, 0.5, 0.7], [snow, -1.6, -1.05, 0.45, 0.9], [crystal, -0.6, 0.5, 0.5, 0.8],
    [flower, -1.1, -0.35, 0.4, 0.8], [medusa, -0.3, 0.6, 0.4, 0.9], [beast, -0.9, -0.3, 0.35, 0.45], [tree, -0.75, -0.3, 0.4, 0.6], [wild, -0.8, 0.5, 0.5, 1],
    [supershape, -1, 0.6, 0.5, 1], [knot, -1.3, 0.4, 0.5, 1], [cage, -0.8, 0.5, 0.45, 1], [spiral, -1.5, -0.4, 0.45, 0.8], [golden, -1.2, 0.2, 0.45, 0.9]];

// Скрещивание: на первую породу прививаются части второй, а бывает, и третьей.
function cross(kit, first, tools) {
    const { b, whole, chance, pick } = tools, grown = () => { const other = new Kit(); pick(PLANS)[0](other, tools); return other.trim(whole(6, 22)); };
    first(kit, tools);
    kit.trim(whole(10, 34));
    for (let k = whole(1, 2); k--;) {
        const { low, high, wide } = kit.sides, tall = max(wide, (high - low) / 2), way = next3(b(0, 1));
        if (way === 0) kit.graft(grown(), tall * b(0.35, 0.9), high - (high - low) * b(0, 0.25));
        if (way === 1) kit.graft(grown(), tall * b(0.35, 0.9), low + (high - low) * b(0, 0.25), { isOver: true });
        if (way === 2) kit.graft(grown(), tall * b(0.2, 0.42), low + (high - low) * b(0.2, 0.8), { far: wide * b(0.6, 0.95), copies: whole(3, 7) });
    }
}
const max = Math.max, next3 = x => Math.floor(x * 3);

export const figure = {
    name: 'Полёт',
    look: p => p.mark, gap,
    // Из скольких заготовок выбирать, сколько прошлых фигур помнить и под каким именем хранить их между запусками.
    choice: 26, memory: 400, diary: 'pulse.seen',
    grow(dice) {
        const { between: b, chance, pick, next } = dice, tools = { b, chance, pick, whole: (low, high) => Math.floor(b(low, high + 1)) };
        const p = new Array(64).fill(0), kit = new Kit(), kind = Math.floor(next() * PLANS.length), [plan, low, high, spin, brave] = PLANS[kind], isMixed = chance(0.55);
        if (isMixed) cross(kit, plan, tools); else plan(kit, tools);
        const packed = kit.pack(bend(tools, brave * b(0.5, 1.15)));
        // Слишком пустая фигура рассыпается на отдельные крошки.
        if (!packed || packed.area < 3.2) return null;
        packed.mark.kind = kind;
        // Последнее число — поверхность: на маленькой фигуре частицам тесно, и светить им надо слабее.
        p.splice(32, 4, low, high, spin * b(0.6, 1.5) * (chance(0.5) ? 1 : -1), Math.min(Math.max(packed.area / 12, 0.42), 1.6));
        p.splice(36, 16, ...packed.curve);
        p[28] = kind;
        return Object.assign(p, packed);
    },
    // Твёрдому телу длинный след и крупное зерно вредят.
    tone: it => ({ grain: 0.95, trail: Math.min(it.trail * 0.3, 0.05), contrast: 0.75, rush: it.rush * 0.8 }),
};
