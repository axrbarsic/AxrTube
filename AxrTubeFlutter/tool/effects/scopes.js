import {gl, canvas, program, target, screen, whole, blend} from './gl.js';

const size = () => [canvas.width, canvas.height];

export async function fog() {
  const make = name => program('screen.vert', name);
  const [push, press, settle, carry, picture] = await Promise.all(['fog_push.frag', 'fog_press.frag', 'fog_settle.frag', 'fog_carry.frag', 'fog_picture.frag'].map(make));
  const aspect = canvas.width / canvas.height, rows = 80, columns = Math.min(320, Math.max(rows, Math.round(rows * aspect)));
  const pair = (format, w, h) => [target(format, w, h), target(format, w, h)];
  const air = pair('RG16F', columns, rows), pressure = pair('R16F', columns, rows), smoke = pair('RG16F', columns * 2, rows * 2), waves = target('R32F', 128, 7);
  return (sound, colors) => {
    waves.fill(sound.waves);
    const now = {'now.cells': [columns, rows], 'now.step_': sound.step, 'now.aspect': aspect, 'now.level': sound.level, 'now.hit': sound.hit,
      'now.surge': sound.surge, 'now.presence': sound.presence, 'now.time': sound.time};
    const run = (tool, list, textures) => { list[1].draw(); tool.use(now, textures); whole(); list.reverse(); };
    run(push, air, {air: air[0], waves});
    for (let i = 0; i < 16; i++) run(press, pressure, {pressure: pressure[0], air: air[0]});
    run(settle, air, {air: air[0], pressure: pressure[0]});
    run(carry, smoke, {smoke: smoke[0], air: air[0], waves});
    screen();
    picture.use({'fog.colors': colors, 'fog.size': size(), 'fog.time': sound.time, 'fog.level': sound.level, 'fog.hit': sound.hit,
      'fog.presence': sound.presence, 'fog.sparks': 1}, {waves, smoke: smoke[0], air: air[0]});
    whole();
  };
}

export async function waves() {
  const [rise, sky, rock, spark, tone] = await Promise.all([['screen.vert', 'waves_rise.frag'], ['waves_sky.vert', 'light.frag'],
    ['waves_rock.vert', 'waves_rock.frag'], ['waves_spark.vert', 'dot.frag'], ['screen.vert', 'waves_tone.frag']].map(pair => program(...pair)));
  const [w, h] = size(), grid = target('RGBA32F', 240, 190), history = target('R32F', 24, 40), path = target('RG32F', 200, 1), scene = target('R16F', w, h, {mips: true});
  const rough = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER, rough);
  for (const [format, spot] of [[gl.R16F, gl.COLOR_ATTACHMENT0], [gl.DEPTH_COMPONENT24, gl.DEPTH_ATTACHMENT]]) {
    const layer = gl.createRenderbuffer();
    gl.bindRenderbuffer(gl.RENDERBUFFER, layer);
    gl.renderbufferStorageMultisample(gl.RENDERBUFFER, 4, format, w, h);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, spot, gl.RENDERBUFFER, layer);
  }
  const center = z => 2.5 * Math.sin(z * 0.17) + 1.05 * Math.sin(z * 0.31 + 2) + 0.28 * Math.sin(z * 0.67);
  const floor = z => 0.72 * Math.sin(z * 0.43) + 0.52 * Math.sin(z * 0.23 + 1.3) + 0.20 * Math.sin(z * 0.89 + 0.4);
  let z = 0;
  return (sound, colors) => {
    z += sound.step * (1.9 + 3 * sound.energy);
    history.fill(sound.history);
    path.fill(Float32Array.from({length: 400}, (_, i) => (i % 2 ? floor : center)(z - 8 + (i >> 1) * 0.25)));
    const yaw = Math.atan2(center(z + 3.2) - center(z + 0.5), 3.2);
    const flight = {'w.colors': colors, 'w.eye': [center(z + 0.2), Math.max(floor(z), floor(z + 1)) + 1.1, z], 'w.size': [w, h], 'w.yaw': yaw, 'w.pitch': -0.08,
      'w.roll': yaw * 0.3, 'w.time': sound.time, 'w.level': sound.level, 'w.presence': 1, 'w.shift': sound.shift, 'w.energy': sound.energy, 'w.flash': sound.flash, 'w.sparks': 1};
    grid.draw();
    rise.use(flight, {history, path});
    whole();
    gl.bindFramebuffer(gl.FRAMEBUFFER, rough);
    gl.viewport(0, 0, w, h);
    gl.depthMask(true);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.depthFunc(gl.LEQUAL);
    blend('over');
    gl.depthMask(false);
    sky.use({...flight, solid: 1});
    gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 82, 24);
    gl.depthMask(true);
    rock.use(flight, {grid});
    gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 480, 189);
    gl.depthMask(false);
    spark.use({...flight, edge: 0.25}, {history, path});
    gl.drawArrays(gl.POINTS, 0, 98304);
    gl.disable(gl.DEPTH_TEST);
    blend();
    scene.draw();
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, rough);
    gl.blitFramebuffer(0, 0, w, h, 0, 0, w, h, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    scene.shrink();
    screen();
    tone.use(flight, {scene});
    whole();
  };
}

export async function swarm(kind = 0, isPulse = false) {
  const outputs = ['at_now', 'speed_now'], count = isPulse ? 96000 : 72000;
  const [fly, dots, fade, tone] = await Promise.all([program(isPulse ? 'pulse_fly.vert' : 'swarm_fly.vert', 'none.frag', {outputs}),
    isPulse ? program('pulse_dash.vert', 'pulse_dash.frag') : program('swarm_spark.vert', 'dot.frag'),
    program('screen.vert', 'swarm_trail.frag'), program('screen.vert', 'swarm_tone.frag')]);
  const [w, h] = size(), history = target('R32F', 24, 40), scenes = [target('R16F', w, h, {mips: true}), target('R16F', w, h, {mips: true})];
  const motes = [0, 1].map(() => {
    const id = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, id);
    gl.bufferData(gl.ARRAY_BUFFER, count * 32, gl.DYNAMIC_COPY);
    return id;
  });
  const feed = (buffer, slot, offset, each = 0) => {
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.enableVertexAttribArray(slot);
    gl.vertexAttribPointer(slot, 4, gl.FLOAT, false, 32, offset);
    gl.vertexAttribDivisor(slot, each);
  };
  const luck = () => [Math.random(), Math.random(), Math.random(), Math.random()];
  const figure = (kind, scale) => ({a: luck(), b: luck(), c: luck(), gap: 0, size: scale, seed: Math.random() * 100, pace: 1, kind, folds: 5, copies: 1, turns: 3});
  const figures = [figure(kind, isPulse ? 1.3 : 1), figure(isPulse ? 25 : 4, isPulse ? 1 : 1.45)];
  let isNew = 1, was, shock = 10;
  return (sound, colors) => {
    shock = sound.hit > 0.34 && shock > 0.28 ? 0 : shock + sound.step;
    history.fill(sound.history);
    const a = 0.8 * Math.sin(sound.time * 0.7), b = 0.35 * Math.sin(sound.time * 0.5 + 1), [c, s, d, n] = [Math.cos(a), Math.sin(a), Math.cos(b), Math.sin(b)];
    const turn = [c, s * n, -s * d, 0, 0, d, n, 0, s, -c * n, c * d, 0];
    const values = {'w.colors': colors, 'w.turn': turn, 'w.turnWas': was ?? turn, 'w.spin': [0, 1, 0, 0], 'w.size': [w, h], 'w.time': sound.time, 'w.dt': sound.step,
      'w.age': sound.time, 'w.energy': sound.energy, 'w.flash': sound.flash, 'w.voice': sound.level, 'w.presence': 1, 'w.sinceShock': shock, 'w.shock': 0.6,
      'w.distance': 4.2, 'w.keep': isNew ? 0 : Math.exp(-sound.step / (isPulse ? 0.03 : 0.045)), 'w.contrast': isPulse ? 0.5 : 0, 'w.share': isPulse ? 0.35 : 0.2,
      'w.shareBefore': 0.2, 'w.spread': isPulse ? 0.02 : 0.8, 'w.order': 0.5, 'w.stiffness': isPulse ? 55 : 30, 'w.damping': 0.6, 'w.swell': 0.4};
    was = turn;
    fly.use(values, {history});
    fly.ints({'w.style': 1, 'w.isNew': isNew});
    figures.concat(figures).forEach((f, i) => {
      const {kind, folds, copies, turns, ...rest} = f, name = key => `figures[${i}].${key}`, named = map => Object.fromEntries(Object.entries(map).map(([k, v]) => [name(k), v]));
      fly.use(named(rest), {history});
      fly.ints(named({kind, folds, copies, turns}));
    });
    feed(motes[0], 0, 0);
    feed(motes[0], 1, 16);
    gl.bindBuffer(gl.ARRAY_BUFFER, null);
    gl.enable(gl.RASTERIZER_DISCARD);
    gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, motes[1]);
    gl.beginTransformFeedback(gl.POINTS);
    gl.drawArrays(gl.POINTS, 0, count);
    gl.endTransformFeedback();
    gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, null);
    gl.disable(gl.RASTERIZER_DISCARD);
    motes.reverse();

    gl.disableVertexAttribArray(1);
    gl.disableVertexAttribArray(0);
    scenes[1].draw();
    fade.use(values, {scene: scenes[0]});
    whole();
    blend('add');
    dots.use({...values, edge: 0.15});
    dots.ints({'w.isNew': isNew});
    if (isPulse) {
      feed(motes[0], 0, 0, 1);
      feed(motes[1], 1, 0, 1);
      gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, count);
      gl.vertexAttribDivisor(0, 0);
      gl.vertexAttribDivisor(1, 0);
    } else {
      feed(motes[0], 0, 0);
      gl.drawArrays(gl.POINTS, 0, count);
    }
    gl.disableVertexAttribArray(1);
    gl.disableVertexAttribArray(0);
    blend();
    scenes[1].shrink();
    screen();
    tone.use(values, {scene: scenes[1]});
    whole();
    scenes.reverse();
    isNew = 0;
  };
}
