// Список эффектов витрины. Новый эффект — ещё одна строка: кто сочиняет сцены и кто рисует.
import { Renderer } from '../gpu/renderer.js';
import { Swarm } from '../gpu/swarm.js';
import { creature as creatureGpu } from '../gpu/kinds/creature.js';
import { silk as silkGpu } from '../gpu/kinds/silk.js';
import { web as webGpu } from '../gpu/kinds/web.js';
import { fluid as fluidGpu } from '../gpu/kinds/fluid.js';
import { life as lifeGpu } from '../gpu/kinds/life.js';
import { aloft as aloftGpu } from '../gpu/kinds/aloft.js';
import { Scenes } from './scene.js';
import { Muse } from './muse.js';
import { Breath } from './breath.js';
import { Aloft } from './aloft.js';
import { creature } from './kinds/creature.js';
import { figure } from './figures/figure.js';
import { silk } from './kinds/silk.js';
import { web, fluid, life } from './kinds/flat.js';

// Lead: кто ведёт сцены; без него — ровный Director.
const swarm = (key, kind, gpu, Lead) => ({ key, Lead, name: kind.name, scenes: () => new Muse(kind), open: shared => Swarm.open(shared, { ...gpu, live: kind.live }) });
// Подбор пар для превращения считает видеокарта, а когда — решает ведущий.
class Flight extends Aloft { constructor(scenes, held) { super(scenes, held, aloftGpu.jobs); } }
export const MODES = [
    swarm('aloft', figure, aloftGpu, Flight),
    swarm('creature', creature, creatureGpu, Breath), swarm('silk', silk, silkGpu), swarm('web', web, webGpu), swarm('fluid', fluid, fluidGpu), swarm('life', life, lifeGpu),
    { key: 'pulse', name: 'Импульс', scenes: () => new Scenes(), open: Renderer.open },
];
