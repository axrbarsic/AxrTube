// Общая сцена для всех эффектов: полотно, световой след, ореол, цвет и случайные числа для частиц.
import { noise } from '../js/random.js';

export const GRIT = 1 << 19, SLICE = 256;
const SCENE = 'r16float', LEVELS = 6;
const MATRIX = [0x030B07, 0x06402A, 0x12A05A, 0x4FFF94, 0xE4FFEF];

// Числа частиц лежат в памяти видеокарты и взяты у системы, а не посчитаны по номеру частицы.
export const chance = /* wgsl */`
@group(0) @binding(2) var<storage, read> grit: array<vec4u>;
fn fate(id: u32) -> vec4f { return vec4f(grit[id & ${GRIT - 1}u] >> vec4u(8u)) / 16777216.0; }
`;

export async function openStage(canvas) {
    const adapter = await navigator.gpu?.requestAdapter({ powerPreference: 'high-performance' });
    if (!adapter) throw new Error('no-webgpu');
    const device = await adapter.requestDevice(), context = canvas.getContext('webgpu'), format = navigator.gpu.getPreferredCanvasFormat();
    context.configure({ device, format, alphaMode: 'opaque' });
    const grit = device.createBuffer({ size: GRIT * 16, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
    device.queue.writeBuffer(grit, 0, noise(GRIT * 4));
    const soft = device.createSampler({ magFilter: 'linear', minFilter: 'linear', mipmapFilter: 'linear' });
    return { canvas, device, context, format, grit, soft, stir: 0 };
}

export class Stage {
    constructor(shared, count, words) {
        Object.assign(this, { shared, canvas: shared.canvas, device: shared.device, count, isNew: true, hasTrail: false, side: 0 });
        this.bytes = new ArrayBuffer(words * 4);
        [this.f, this.i] = [new Float32Array(this.bytes), new Int32Array(this.bytes)];
        this.uniforms = this.device.createBuffer({ size: words * 4, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST });
        this.motes = this.device.createBuffer({ size: count * 48, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
    }

    // extra: буферы сетки у эффектов, где частицы оставляют след или двигают жидкость.
    async build(head, codes, entries, extra = []) {
        const { device } = this, module = code => device.createShaderModule({ code: head + code });
        const flying = module(codes.flight), dashing = module(codes.dashes), screening = module(codes.screen);
        const { VERTEX, FRAGMENT, COMPUTE } = GPUShaderStage;
        const group = list => device.createBindGroupLayout({ entries: list }), layout = (...bindGroupLayouts) => device.createPipelineLayout({ bindGroupLayouts });
        const at = (binding, visibility, type) => ({ binding, visibility, buffer: { type } });
        const fly = group([at(0, COMPUTE, 'uniform'), at(1, COMPUTE, 'storage'), at(2, COMPUTE, 'read-only-storage'), ...extra.map((_, n) => at(3 + n, COMPUTE, 'storage'))]);
        const draw = group([at(0, VERTEX | FRAGMENT, 'uniform'), at(1, VERTEX, 'read-only-storage'), at(2, VERTEX, 'read-only-storage')]);
        this.picture = group([{ binding: 0, visibility: FRAGMENT, sampler: {} }, { binding: 1, visibility: FRAGMENT, texture: {} }]);
        const add = { srcFactor: 'one', dstFactor: 'one' };
        const paint = (code, vertex, fragment, format, blend, topology = 'triangle-list') => device.createRenderPipelineAsync({
            layout: layout(draw, this.picture), vertex: { module: code, entryPoint: vertex },
            fragment: { module: code, entryPoint: fragment, targets: [{ format, blend }] }, primitive: { topology },
        });
        const run = entryPoint => device.createComputePipelineAsync({ layout: layout(fly), compute: { module: flying, entryPoint } });
        [this.dots, this.fade, this.shrink, this.tone, this.runs] = await Promise.all([
            paint(dashing, 'dash', 'dot_', SCENE, { color: add, alpha: add }, 'triangle-strip'),
            paint(screening, 'corner', 'trail', SCENE), paint(screening, 'corner', 'shrink', SCENE), paint(screening, 'corner', 'tone', this.shared.format),
            Promise.all(entries.map(async name => [name, await run(name)])).then(Object.fromEntries),
        ]);
        const grids = this.grids = extra.map(size => device.createBuffer({ size, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST }));
        const binds = (l, list) => device.createBindGroup({ layout: l, entries: list.map((buffer, binding) => ({ binding, resource: { buffer } })) });
        const main = [this.uniforms, this.motes, this.shared.grit];
        [this.flyGroup, this.drawGroup] = [binds(fly, [...main, ...grids]), binds(draw, main)];
        return this;
    }

    // Меняет чёткость. Прежний кадр остаётся и растягивается под новый размер, поэтому след не мигает.
    resize(width, height) {
        if (this.canvas.width === width && this.canvas.height === height && this.scenes) return;
        Object.assign(this.canvas, { width, height });
        const last = this.hasTrail ? this.scenes[1 - this.side] : null, gone = this.scenes?.filter(s => s !== last) ?? [];
        this.scenes = [0, 1].map(n => last && n === 1 - this.side ? last : this.scene(width, height));
        this.late = last && [width, height];
        gone.forEach(s => s.texture.destroy());
    }

    // Эффект ушёл с экрана: кадры отпускает, частицы остаются.
    rest() {
        this.scenes?.forEach(s => s.texture.destroy());
        [this.scenes, this.hasTrail, this.late] = [null, false, null];
    }

    scene(width, height) {
        const texture = this.device.createTexture({ size: [width, height], format: SCENE, mipLevelCount: LEVELS,
            usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.TEXTURE_BINDING });
        const bind = view => this.device.createBindGroup({ layout: this.picture,
            entries: [{ binding: 0, resource: this.shared.soft }, { binding: 1, resource: view }] });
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

    // jobs: [вычисление, сколько групп по каждой оси].
    show(jobs) {
        const { device, shared } = this;
        device.queue.writeBuffer(this.uniforms, 0, this.bytes);
        // Каждый кадр часть частиц получает новые числа и плавно улетает на новые места: повтора нет даже внутри одной сцены.
        device.queue.writeBuffer(shared.grit, shared.stir * 16, noise(SLICE * 4));
        shared.stir = (shared.stir + SLICE) % GRIT;

        const now = this.scenes[this.side], old = this.scenes[1 - this.side], encoder = device.createCommandEncoder();
        const flying = encoder.beginComputePass();
        flying.setBindGroup(0, this.flyGroup);
        for (const [name, x, y = 1, z = 1] of jobs) {
            flying.setPipeline(this.runs[name]);
            flying.dispatchWorkgroups(x, y, z);
        }
        flying.end();
        const paint = (view, list) => {
            const run = encoder.beginRenderPass({ colorAttachments: [{ view, loadOp: 'clear', storeOp: 'store' }] });
            run.setBindGroup(0, this.drawGroup);
            for (const [pipeline, picture, vertices, instances] of list) {
                run.setPipeline(pipeline);
                run.setBindGroup(1, picture);
                run.draw(vertices, instances);
            }
            run.end();
        };
        paint(now.views[0], [[this.fade, old.levels[0], 3, 1], [this.dots, old.levels[0], 4, this.count]]);
        for (let n = 1; n < LEVELS; n++) paint(now.views[n], [[this.shrink, now.levels[n - 1], 3, 1]]);
        paint(shared.context.getCurrentTexture().createView(), [[this.tone, now.all, 3, 1]]);
        device.queue.submit([encoder.finish()]);
        [this.side, this.isNew, this.hasTrail] = [1 - this.side, false, true];
        if (this.late) {
            this.scenes[this.side].texture.destroy();
            this.scenes[this.side] = this.scene(...this.late);
            this.late = null;
        }
    }
}
