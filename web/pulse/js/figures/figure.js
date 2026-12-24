// Фигуры «Полёта»: чертёж выбирает породу, числа внутри неё придумывает случай. Каждая фигура — до 64 деталей, а с повторами до нескольких сотен.
import { Kit } from './kit.js';
import { castle, pagoda, ship, engine } from './built.js';
import { snow, crystal, flower, medusa, beast, tree, wild } from './grown.js';

// Чертёж, наклон вперёд от и до, как быстро поворачивается. Замок стоит ровно и виден чуть сверху, снежинка показывает лицо.
const PLANS = [[castle, -0.85, -0.4, 0.4], [pagoda, -0.7, -0.25, 0.4], [ship, -0.8, -0.2, 0.35], [engine, -0.6, 0.6, 0.5], [snow, -1.6, -1.05, 0.45], [crystal, -0.6, 0.5, 0.5],
    [flower, -1.1, -0.35, 0.4], [medusa, -0.3, 0.6, 0.4], [beast, -0.9, -0.3, 0.35], [tree, -0.75, -0.3, 0.4], [wild, -0.8, 0.5, 0.5], [wild, -0.8, 0.5, 0.5]];

export const figure = {
    name: 'Полёт',
    look: p => ({ cells: p.cells, kind: p[28], plan: 0 }),
    grow(dice) {
        const { between: b, chance, pick, next } = dice, tools = { b, chance, pick, whole: (low, high) => Math.floor(b(low, high + 1)) };
        const p = new Array(64).fill(0), kit = new Kit(), kind = Math.floor(next() * PLANS.length), [plan, low, high, spin] = PLANS[kind];
        plan(kit, tools);
        const packed = kit.pack();
        if (!packed) return null;
        p[28] = Math.min(kind, 10);
        // Последнее число — поверхность: на маленькой фигуре частицам тесно, и светить им надо слабее.
        p.splice(32, 4, low, high, spin * b(0.6, 1.5) * (chance(0.5) ? 1 : -1), Math.min(Math.max(packed.area / 14, 0.2), 1.6));
        return Object.assign(p, packed);
    },
    // Твёрдому телу длинный след и крупное зерно вредят.
    tone: it => ({ grain: 0.95, trail: Math.min(it.trail * 0.3, 0.05), contrast: 0.75, rush: it.rush * 0.8 }),
};
