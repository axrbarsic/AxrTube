import { genome } from './genome.js';
import { world, flight, dashes, screen } from './pulse.js';

export const COUNT = 200_000;
const SCENE = 'r16float', LEVELS = 6, GENE = 96;
const MATRIX = [0x030B07, 0x06402A, 0x12A05A, 0x4FFF94, 0xE4FFEF];
// Смещения в World, в четвёрках байт: цвета, повороты, полосы, сцены, остальное.
const AT = { turn: 20, was: 32, bands: 44, genes: 68, rest: 452 };
const WORLD = 480;

export class Renderer {
    static async create(canvas) {
        const adapter = await navigator.gpu?.requestAdapter({ powerPreference: 'high-performance' });
        if (!adapter) throw new Error('no-webgpu');
        const device = await adapter.requestDevice();
        const it = new Renderer(canvas, device);
        await it.build();
        return it;
    }

    constructor(canvas, device) {
        Object.assign(this, { canvas, device, count: COUNT, isNew: true, hasTrail: false, side: 0 });
        this.format = navigator.gpu.getPreferredCanvasFormat();
        this.context = canvas.getContext('webgpu');
        this.context.configure({ device, format: this.format, alphaMode: 'opaque' });
        this.bytes = new ArrayBuffer(WORLD * 4);
        [this.f, this.i] = [new Float32Array(this.bytes), new Int32Array(this.bytes)];
        this.uniforms = device.createBuffer({ size: WORLD * 4, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST });
        this.motes = device.createBuffer({ size: COUNT * 48, usage: GPUBufferUsage.STORAGE });
        this.soft = device.createSampler({ magFilter: 'linear', minFilter: 'linear', mipmapFilter: 'linear' });
    }

    async build() {
        const { device } = this, head = genome + world;
        const module = code => device.createShaderModule({ code });
        const flying = module(head + flight), dashing = module(head + dashes), screening = module(head + screen);
        const { VERTEX, FRAGMENT, COMPUTE } = GPUShaderStage;
        const group = entries => device.createBindGroupLayout({ entries });
        const layout = (...bindGroupLayouts) => device.createPipelineLayout({ bindGroupLayouts });
        const uniform = visibility => ({ binding: 0, visibility, buffer: { type: 'uniform' } });
        this.layouts = {
            fly: group([uniform(COMPUTE), { binding: 1, visibility: COMPUTE, buffer: { type: 'storage' } }]),
            draw: group([uniform(VERTEX | FRAGMENT), { binding: 1, visibility: VERTEX, buffer: { type: 'read-only-storage' } }]),
            picture: group([{ binding: 0, visibility: FRAGMENT, sampler: {} }, { binding: 1, visibility: FRAGMENT, texture: {} }]),
        };
        const { fly, draw, picture } = this.layouts;
        const add = { srcFactor: 'one', dstFactor: 'one' };
        const paint = (code, vertex, fragment, format, blend, topology = 'triangle-list') => device.createRenderPipelineAsync({
            layout: layout(draw, picture), vertex: { module: code, entryPoint: vertex },
            fragment: { module: code, entryPoint: fragment, targets: [{ format, blend }] }, primitive: { topology },
        });
        [this.fly, this.dots, this.fade, this.shrink, this.tone] = await Promise.all([
            device.createComputePipelineAsync({ layout: layout(fly), compute: { module: flying, entryPoint: 'fly' } }),
            paint(dashing, 'dash', 'dot_', SCENE, { color: add, alpha: add }, 'triangle-strip'),
            paint(screening, 'corner', 'trail', SCENE), paint(screening, 'corner', 'shrink', SCENE), paint(screening, 'corner', 'tone', this.format),
        ]);
        const binds = l => device.createBindGroup({ layout: l, entries: [
            { binding: 0, resource: { buffer: this.uniforms } }, { binding: 1, resource: { buffer: this.motes } }] });
        [this.flyGroup, this.drawGroup] = [binds(fly), binds(draw)];
    }

    resize(width, height) {
        if (this.canvas.width === width && this.canvas.height === height && this.scenes) return;
        Object.assign(this.canvas, { width, height });
        this.scenes?.forEach(s => s.texture.destroy());
        this.scenes = [0, 1].map(() => this.scene(width, height));
        this.hasTrail = false;
    }

    scene(width, height) {
        const texture = this.device.createTexture({ size: [width, height], format: SCENE, mipLevelCount: LEVELS,
            usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.TEXTURE_BINDING });
        const bind = view => this.device.createBindGroup({ layout: this.layouts.picture,
            entries: [{ binding: 0, resource: this.soft }, { binding: 1, resource: view }] });
        const views = Array.from({ length: LEVELS }, (_, n) => texture.createView({ baseMipLevel: n, mipLevelCount: 1 }));
        return { texture, views, levels: views.map(bind), all: bind(texture.createView()) };
    }

    // Оттенок зелёного у каждой сцены свой: от лаймового до морского.
    paint(hue) {
        MATRIX.forEach((c, n) => {
            const [r, g, b] = [c >> 16 & 255, c >> 8 & 255, c & 255].map(x => x / 255), room = (g - Math.min(r, b)) * 0.55;
            this.f.set([r + Math.max(-hue, 0) * room * 0.7, g, Math.min(b + (hue > 0 ? hue * 0.5 : hue * 0.6) * room, 1), 1], n * 4);
        });
    }

    // state: всё, что меняется от кадра к кадру; имена те же, что в World.
    draw(state) {
        const { f, i, device } = this;
        state.turn.forEach((c, n) => f.set(c, AT.turn + n * 4));
        (this.turnWas ?? state.turn).forEach((c, n) => f.set(c, AT.was + n * 4));
        this.turnWas = state.turn;
        f.set(state.bands, AT.bands);
        state.genes.forEach((g, n) => {
            const at = AT.genes + n * GENE;
            f.set([...g.base, ...g.a, ...g.b, ...g.c, ...g.fit, g.stretch, g.axis, g.birth, g.steps.length], at);
            g.steps.forEach((o, k) => f.set([...o.head, ...o.a, ...o.b], at + 24 + k * 12));
        });
        this.paint(state.hue);
        const s = state;
        f.set([this.canvas.width, this.canvas.height, s.time, s.dt, s.age, s.energy, s.flash, s.voice, s.presence, s.sinceShock, s.shock, s.distance,
            this.hasTrail ? s.keep : 0, s.contrast, s.share, s.spread, s.order, s.stiffness, s.damping, s.swell, s.shareBefore, s.grain, s.light], AT.rest);
        i.set([s.style, this.isNew ? 1 : 0, s.folds], AT.rest + 23);
        device.queue.writeBuffer(this.uniforms, 0, this.bytes);

        const now = this.scenes[this.side], old = this.scenes[1 - this.side], encoder = device.createCommandEncoder();
        const flying = encoder.beginComputePass();
        flying.setPipeline(this.fly);
        flying.setBindGroup(0, this.flyGroup);
        flying.dispatchWorkgroups(Math.ceil(COUNT / 256));
        flying.end();

        const paint = (view, jobs) => {
            const run = encoder.beginRenderPass({ colorAttachments: [{ view, loadOp: 'clear', storeOp: 'store' }] });
            run.setBindGroup(0, this.drawGroup);
            for (const [pipeline, picture, vertices, instances] of jobs) {
                run.setPipeline(pipeline);
                run.setBindGroup(1, picture);
                run.draw(vertices, instances);
            }
            run.end();
        };
        paint(now.views[0], [[this.fade, old.levels[0], 3, 1], [this.dots, old.levels[0], 4, this.count]]);
        for (let n = 1; n < LEVELS; n++) paint(now.views[n], [[this.shrink, now.levels[n - 1], 3, 1]]);
        paint(this.context.getCurrentTexture().createView(), [[this.tone, now.all, 3, 1]]);
        device.queue.submit([encoder.finish()]);
        [this.side, this.isNew, this.hasTrail] = [1 - this.side, false, true];
    }
}
