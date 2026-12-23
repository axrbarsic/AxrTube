// Список эффектов витрины. Новый эффект — ещё одна строка: кто сочиняет сцены и кто рисует.
import { Renderer } from '../gpu/renderer.js';
import { Swarm } from '../gpu/swarm.js';
import { creature as creatureGpu } from '../gpu/kinds/creature.js';
import { silk as silkGpu } from '../gpu/kinds/silk.js';
import { web as webGpu } from '../gpu/kinds/web.js';
import { fluid as fluidGpu } from '../gpu/kinds/fluid.js';
import { life as lifeGpu } from '../gpu/kinds/life.js';
import { Scenes } from './scene.js';
import { Muse } from './muse.js';
import { creature } from './kinds/creature.js';
import { silk } from './kinds/silk.js';
import { web, fluid, life } from './kinds/flat.js';

const swarm = (key, kind, gpu) => ({ key, name: kind.name, scenes: () => new Muse(kind), open: shared => Swarm.open(shared, { ...gpu, live: kind.live }) });
export const MODES = [
    swarm('creature', creature, creatureGpu), swarm('silk', silk, silkGpu), swarm('web', web, webGpu), swarm('fluid', fluid, fluidGpu), swarm('life', life, lifeGpu),
    { key: 'pulse', name: 'Импульс', scenes: () => new Scenes(), open: Renderer.open },
];
