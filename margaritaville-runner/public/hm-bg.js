// Margaritaville backgrounds with one shared render loop: off, Matrix Rain,
// broken TV (5 variants), local video, Brooklyn (own WebGL scene) and an
// experimental camera with shader effects. Stops when hidden; any failure
// keeps the working UI and falls back to the Matrix background.
const HMBackground = (() => {
  'use strict';
  let cfg = null, opts = { experimental: false, active: false };
  let c2d, ctx, video, gl, glCanvas, grid, raf = 0, last = 0;
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const VIDEO_KEY = 'bg-video', VIDEO_NAME_KEY = 'margaritaville.houseman.bgvideo.name';
  let videoURL = null, videoState = 'none', cameraState = '', camStream = null, camVideo = null, camFacing = null, camPending = null;

  function els() {
    if (c2d) return;
    c2d = document.getElementById('hm-bg2d'); ctx = c2d.getContext('2d', { alpha: false });
    video = document.getElementById('hm-bgvideo'); glCanvas = document.getElementById('hm-bggl');
    grid = document.querySelector('.hm-bg-grid');
    addEventListener('resize', resize); resize();
    document.addEventListener('visibilitychange', () => { if (document.hidden) { stopLoop(); video.pause(); stopCamera(); } else apply(); });
  }
  function resize() {
    if (!c2d) return;
    const dpr = Math.min(devicePixelRatio || 1, 2), w = c2d.clientWidth || innerWidth, h = c2d.clientHeight || innerHeight;
    c2d.width = Math.round(w * dpr); c2d.height = Math.round(h * dpr); ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    const gdpr = Math.min(devicePixelRatio || 1, 1.5) * 0.75;
    glCanvas.width = Math.round(w * gdpr); glCanvas.height = Math.round(h * gdpr);
    matrix.reset(w, h); tv.reset();
  }
  const W = () => c2d.clientWidth || innerWidth, H = () => c2d.clientHeight || innerHeight;

  // ---------- Matrix Rain ----------
  const matrix = (() => {
    const GLYPHS = 'ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789ABCDEFGHJKLMNPRSTUVXYZ日月火水木金土';
    let streams = [], w = 0, h = 0;
    const pick = () => GLYPHS[(Math.random() * GLYPHS.length) | 0];
    const make = initial => { const size = 11 + Math.random() * 9, length = 8 + ((Math.random() * 18) | 0); return { x: Math.random() * w, y: initial ? Math.random() * (h + length * size) - length * size : -Math.random() * h * 0.5, size, length, speed: 26 + Math.random() * 70, dim: 0.45 + Math.random() * 0.55, chars: Array.from({ length }, pick) }; };
    return {
      reset(W, H) { w = W; h = H; streams = Array.from({ length: 80 }, () => make(true)); },
      draw(dt, speed) {
        ctx.fillStyle = '#040805'; ctx.fillRect(0, 0, w, h); ctx.textAlign = 'center'; ctx.textBaseline = 'top';
        for (const s of streams) {
          s.y += s.speed * dt * speed;
          if (Math.random() < 0.04) s.chars[(Math.random() * s.length) | 0] = pick();
          ctx.font = s.size.toFixed(1) + 'px ui-monospace, Menlo, monospace';
          for (let i = 0; i < s.length; i++) {
            const y = s.y - i * s.size; if (y < -s.size || y > h) continue;
            const f = 1 - i / s.length;
            ctx.fillStyle = i === 0 ? 'rgba(205,255,215,' + (0.82 * s.dim).toFixed(3) + ')' : 'rgba(40,215,100,' + (0.42 * f * f * s.dim).toFixed(3) + ')';
            ctx.fillText(s.chars[i], s.x, y);
          }
          if (s.y - s.length * s.size > h) Object.assign(s, make(false));
        }
      }
    };
  })();

  // ---------- Broken TV ----------
  const tv = (() => {
    let off = document.createElement('canvas'), octx = off.getContext('2d'), img = null, acc = 0, t = 0;
    return {
      reset() { img = null; },
      draw(dt, p) {
        const variant = p.variant, size = variant === 'snow' ? 1 : Math.max(1, Math.round(p.size));
        const w = Math.max(40, Math.ceil(W() / (size * 2))), h = Math.max(60, Math.ceil(H() / (size * 2)));
        if (!img || img.width !== w || img.height !== h) { off.width = w; off.height = h; img = octx.createImageData(w, h); }
        acc += dt * p.speed; t += dt * p.speed;
        if (acc >= 1 / 30) {
          acc = 0;
          const d = img.data, bright = p.brightness, green = p.green, roll = (t * 0.35 % 1) * h;
          for (let y = 0; y < h; y++) {
            const band = Math.max(0, 1 - Math.abs(y - roll) / (h * 0.08)) * 0.35;
            const scan = y % 2 ? 0.82 : 1;
            const tear = variant === 'tear' ? Math.round(Math.sin(y * 0.09 + t * 7) * 6 + (Math.random() < 0.02 ? (Math.random() - 0.5) * w * 0.6 : 0)) : 0;
            for (let x = 0; x < w; x++) {
              let v = Math.random();
              if (variant === 'contrast') v = v > 0.5 ? 1 : 0;
              else if (variant === 'snow') v = 0.25 + v * 0.55;
              else if (variant === 'tear') v = ((x + tear) & 7) < 2 ? v * 0.4 : v;
              v = Math.min(1, (v * 0.85 + band) * scan * bright);
              const i = (y * w + x) * 4;
              if (variant === 'terminal') { d[i] = v * 40; d[i + 1] = v * 255; d[i + 2] = v * 90; }
              else { const g = v * 255; d[i] = g * (1 - green * 0.7); d[i + 1] = g; d[i + 2] = g * (1 - green * 0.6); }
              d[i + 3] = 255;
            }
          }
          octx.putImageData(img, 0, 0);
        }
        ctx.imageSmoothingEnabled = false; ctx.globalAlpha = 0.55;
        ctx.fillStyle = '#000'; ctx.fillRect(0, 0, W(), H());
        ctx.drawImage(off, 0, 0, W(), H()); ctx.globalAlpha = 1;
      }
    };
  })();

  // ---------- WebGL helpers ----------
  function glInit() {
    if (gl !== undefined) return gl;
    try { gl = glCanvas.getContext('webgl', { alpha: false, antialias: true, preserveDrawingBuffer: false }) || null; } catch { gl = null; }
    return gl;
  }
  function program(vs, fs) {
    const sh = (type, src) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); return s; };
    const p = gl.createProgram(); gl.attachShader(p, sh(gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl.FRAGMENT_SHADER, fs)); gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    return p;
  }

  // ---------- Brooklyn: own procedural bridge scene ----------
  const brooklyn = (() => {
    let prog = null, buf = null, count = 0, tex = null, loc = {};
    const VS = `attribute vec3 p;attribute vec3 n;attribute vec2 uv;uniform mat4 mvp;varying vec3 vn;varying vec2 vuv;varying vec3 vp;
      void main(){vn=n;vuv=uv;vp=p;gl_Position=mvp*vec4(p,1.);}`;
    const FS = `precision mediump float;varying vec3 vn;varying vec2 vuv;varying vec3 vp;uniform sampler2D tex;uniform float hue,bright,contrast,time;
      vec3 hueRot(vec3 c,float a){const vec3 k=vec3(.57735);float ca=cos(a);return c*ca+cross(k,c)*sin(a)+k*dot(k,c)*(1.-ca);}
      void main(){vec3 L=normalize(vec3(cos(time*.2),.8,sin(time*.2)));vec3 N=normalize(vn);float d=max(dot(N,L),0.);
        vec3 V=normalize(vec3(0.,.3,1.));float s=pow(max(dot(reflect(-L,N),V),0.),18.)*.35;
        vec3 base=texture2D(tex,vuv).rgb;vec3 c=base*(.28+d*.9)+s;c=hueRot(c,hue);c=(c-.5)*contrast+.5;c*=bright;
        float fog=clamp((vp.z+18.)/40.,0.,1.);gl_FragColor=vec4(mix(vec3(.01,.03,.02),c,.25+fog*.75),1.);}`;
    function box(out, x, y, z, sx, sy, sz, tile = 1) {
      const P = [[-1,-1,1],[1,-1,1],[1,1,1],[-1,1,1],[-1,-1,-1],[1,-1,-1],[1,1,-1],[-1,1,-1]].map(([a,b,c]) => [x + a * sx, y + b * sy, z + c * sz]);
      const F = [[0,1,2,3,[0,0,1]],[5,4,7,6,[0,0,-1]],[1,5,6,2,[1,0,0]],[4,0,3,7,[-1,0,0]],[3,2,6,7,[0,1,0]],[4,5,1,0,[0,-1,0]]];
      for (const [a, b, c, d, nn] of F) {
        const u = tile * Math.max(sx, sz) / 2, v = tile * sy / 2;
        const q = [[P[a],0,0],[P[b],u,0],[P[c],u,v],[P[a],0,0],[P[c],u,v],[P[d],0,v]];
        for (const [pt, s, t] of q) out.push(pt[0], pt[1], pt[2], nn[0], nn[1], nn[2], s, t);
      }
    }
    function build() {
      const v = [];
      box(v, 0, -0.2, 0, 16, 0.18, 1.2, 0.6);                 // deck
      for (const x of [-6, 6]) {                                // stone towers with twin legs and arches
        box(v, x, 2.2, -0.75, 0.55, 2.6, 0.45); box(v, x, 2.2, 0.75, 0.55, 2.6, 0.45);
        box(v, x, 4.9, 0, 0.6, 0.35, 1.3); box(v, x, 3.3, 0, 0.5, 0.18, 1.0); box(v, x, -1.6, 0, 0.9, 1.3, 1.6);
      }
      for (const side of [-0.95, 0.95]) for (let i = -16; i < 16; i++) {   // catenary cables and suspenders
        const xa = i, xb = i + 1, ya = cable(xa), yb = cable(xb);
        box(v, (xa + xb) / 2, (ya + yb) / 2, side, 0.5, 0.03 + Math.abs(yb - ya) / 2, 0.03, 0.2);
        if (Math.abs(xa) !== 6) box(v, xa, (ya - 0.1) / 2, side, 0.02, Math.max(0.01, (ya + 0.1) / 2), 0.02, 0.1);
      }
      for (let i = 0; i < 70; i++) { const x = (Math.random() - 0.5) * 40, h = 1 + Math.random() * 6; box(v, x, -2 + h, -10 - Math.random() * 8, 0.4 + Math.random(), h, 0.4 + Math.random(), 0.8); } // skyline
      return new Float32Array(v);
    }
    // Main span sags from the tower tops (y 5.1) to y 1.0 mid-span; side spans run down to the deck.
    function cable(x) { const d = Math.abs(x); return d <= 6 ? 1.0 + 4.1 * Math.pow(d / 6, 2) : 5.1 - (d - 6) * 0.5; }
    function brickTexture() {
      const c = document.createElement('canvas'); c.width = c.height = 256; const g = c.getContext('2d');
      g.fillStyle = '#3a2a22'; g.fillRect(0, 0, 256, 256);
      for (let row = 0; row < 16; row++) for (let col = 0; col < 8; col++) {
        const x = col * 32 + (row % 2 ? 16 : 0), y = row * 16, k = 0.75 + Math.random() * 0.35;
        g.fillStyle = 'rgb(' + Math.round(150 * k) + ',' + Math.round(98 * k) + ',' + Math.round(72 * k) + ')';
        g.fillRect(x + 1, y + 1, 30, 14); g.fillRect(x - 255, y + 1, 30, 14);
      }
      const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, c);
      gl.generateMipmap(gl.TEXTURE_2D); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.REPEAT);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
      return t;
    }
    function persp(f, a, n, fa) { const t = 1 / Math.tan(f / 2); return [t / a,0,0,0, 0,t,0,0, 0,0,(fa + n) / (n - fa),-1, 0,0,2 * fa * n / (n - fa),0]; }
    function mul(a, b) { const o = new Array(16).fill(0); for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) for (let k = 0; k < 4; k++) o[j * 4 + i] += a[k * 4 + i] * b[j * 4 + k]; return o; }
    function lookAt(e, c) { const z = norm(sub(e, c)), x = norm(cross([0, 1, 0], z)), y = cross(z, x); return [x[0],y[0],z[0],0, x[1],y[1],z[1],0, x[2],y[2],z[2],0, -dot(x,e),-dot(y,e),-dot(z,e),1]; }
    const sub = (a, b) => [a[0]-b[0], a[1]-b[1], a[2]-b[2]], dot = (a, b) => a[0]*b[0]+a[1]*b[1]+a[2]*b[2], cross = (a, b) => [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]], norm = a => { const l = Math.hypot(...a) || 1; return a.map(x => x / l); };
    return {
      draw(time, p) {
        if (!glInit()) return false;
        if (!prog) {
          prog = program(VS, FS); buf = gl.createBuffer(); const data = build(); count = data.length / 8;
          gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW); tex = brickTexture();
          for (const k of ['p', 'n', 'uv']) loc[k] = gl.getAttribLocation(prog, k);
          for (const k of ['mvp', 'tex', 'hue', 'bright', 'contrast', 'time']) loc[k] = gl.getUniformLocation(prog, k);
        }
        gl.viewport(0, 0, glCanvas.width, glCanvas.height); gl.enable(gl.DEPTH_TEST);
        gl.clearColor(0.01, 0.03, 0.02, 1); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
        gl.useProgram(prog); gl.bindBuffer(gl.ARRAY_BUFFER, buf);
        const stride = 32;
        gl.enableVertexAttribArray(loc.p); gl.vertexAttribPointer(loc.p, 3, gl.FLOAT, false, stride, 0);
        gl.enableVertexAttribArray(loc.n); gl.vertexAttribPointer(loc.n, 3, gl.FLOAT, false, stride, 12);
        gl.enableVertexAttribArray(loc.uv); gl.vertexAttribPointer(loc.uv, 2, gl.FLOAT, false, stride, 24);
        const a = time * 0.08, r = 22 / p.scale;
        const view = lookAt([Math.sin(a) * r, 4 + Math.sin(time * 0.05) * 1.5, Math.cos(a) * r], [0, 2, 0]);
        gl.uniformMatrix4fv(loc.mvp, false, new Float32Array(mul(persp(0.9, glCanvas.width / glCanvas.height, 0.1, 100), view)));
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, tex); gl.uniform1i(loc.tex, 0);
        gl.uniform1f(loc.hue, p.hue * Math.PI / 180); gl.uniform1f(loc.bright, p.brightness); gl.uniform1f(loc.contrast, p.contrast); gl.uniform1f(loc.time, time);
        gl.drawArrays(gl.TRIANGLES, 0, count);
        return true;
      }
    };
  })();

  // ---------- Camera effects ----------
  const CAMERA_EFFECTS = {
    'Классика': [['normal', 'Обычное'], ['matte', 'Матовость'], ['grid', 'Сетка'], ['kaleido', 'Калейдоскоп'], ['glitch', 'Глитч']],
    'Приборы': [['night', 'Ночное видение'], ['thermal', 'Тепловизор']],
    'Пиксели': [['pixel', 'Пикселизация'], ['gameboy', 'Game Boy'], ['lego', 'Lego'], ['ascii', 'ASCII']],
    'Ретро': [['crt', 'CRT'], ['dither', 'Dithering'], ['halftone', 'Полутон']],
    'Рисунок': [['comic', 'Комикс'], ['cartoon', 'Мультфильм'], ['pencil', 'Карандаш'], ['blueprint', 'Чертёж'], ['chalk', 'Мел']],
    'Неон': [['neon', 'Неон'], ['neonshadow', 'Неон с тенью'], ['tron', 'Tron'], ['electric', 'Электрические контуры']],
    'Рельеф': [['emboss', 'Тиснение'], ['metal', 'Металл'], ['metals', 'Таблица металлов'], ['stone', 'Камень'], ['paper', 'Бумага'], ['wood', 'Дерево']]
  };
  const FX_INDEX = Object.fromEntries(Object.values(CAMERA_EFFECTS).flat().map(([id], i) => [id, i]));
  const camera = (() => {
    let prog = null, buf = null, tex = null, loc = {};
    const VS = 'attribute vec2 a;varying vec2 v;void main(){v=a*.5+.5;v.y=1.-v.y;gl_Position=vec4(a,0.,1.);}';
    const FS = `precision mediump float;
uniform sampler2D T;uniform vec2 R,TR;uniform float t,halo,depth,light;uniform int fx;uniform float mir;varying vec2 v;
vec3 tx(vec2 u){return texture2D(T,clamp(u,0.,1.)).rgb;}
float lu(vec3 c){return dot(c,vec3(.299,.587,.114));}
float rn(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
vec2 cover(vec2 u){float ar=R.x/R.y,tr=TR.x/TR.y;vec2 s=ar>tr?vec2(1.,tr/ar):vec2(ar/tr,1.);u=(u-.5)*s+.5;u.x=mix(u.x,1.-u.x,mir);return u;}
float sob(vec2 u,float r){vec2 p=r/R;float a=lu(tx(u+p*vec2(-1.,1.))),b=lu(tx(u+p*vec2(0.,1.))),c=lu(tx(u+p*vec2(1.,1.))),d=lu(tx(u+p*vec2(-1.,0.))),f=lu(tx(u+p*vec2(1.,0.))),g=lu(tx(u+p*vec2(-1.,-1.))),h=lu(tx(u+p*vec2(0.,-1.))),i=lu(tx(u+p*vec2(1.,-1.)));
 float gx=-a-2.*d-g+c+2.*f+i,gy=-a-2.*b-c+g+2.*h+i;return length(vec2(gx,gy));}
vec3 hsv(vec3 c){vec4 K=vec4(0.,-1./3.,2./3.,-1.);vec4 p=mix(vec4(c.bg,K.wz),vec4(c.gb,K.xy),step(c.b,c.g));vec4 q=mix(vec4(p.xyw,c.r),vec4(c.r,p.yzx),step(p.x,c.r));float d=q.x-min(q.w,q.y);return vec3(abs(q.z+(q.w-q.y)/(6.*d+1e-10)),d/(q.x+1e-10),q.x);}
vec3 rgbh(float h){return clamp(abs(mod(h*6.+vec3(0.,4.,2.),6.)-3.)-1.,0.,1.);}
vec3 relief(vec2 u,out float dif,out float spe){vec2 p=1.5/R;float dx=lu(tx(u+vec2(p.x,0.)))-lu(tx(u-vec2(p.x,0.))),dy=lu(tx(u+vec2(0.,p.y)))-lu(tx(u-vec2(0.,p.y)));
 vec3 n=normalize(vec3(-dx*(2.+depth*14.),-dy*(2.+depth*14.),1.));float a=light*6.2832;vec3 L=normalize(vec3(cos(a),sin(a),.7));dif=max(dot(n,L),0.);spe=pow(max(dot(reflect(-L,n),vec3(0.,0.,1.)),0.),28.);return n;}
vec3 glow(vec2 u,vec3 col){float e=sob(u,1.)*1.6;float g=(sob(u,3.+halo*6.)+sob(u,7.+halo*10.))*.35*halo;return col*(smoothstep(.15,.7,e)+g);}
void main(){vec2 u=cover(v);vec3 c=tx(u),o=c;float l=lu(c);vec2 px=v*R;
 if(fx==0){o=c;}
 else if(fx==1){vec3 s=vec3(0.);for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++)s+=tx(u+vec2(float(i),float(j))*4./R);o=mix(s/25.,vec3(1.),.18);}
 else if(fx==2){vec2 g=abs(fract(px/36.)-.5);o=mix(c*.85,vec3(.3,1.,.6),step(.47,max(g.x,g.y))*.6);}
 else if(fx==3){vec2 q=v-.5;float r=length(q),a=atan(q.y,q.x)+t*.1;float s=6.2832/8.;a=mod(a,s);a=abs(a-s*.5);o=tx(cover(vec2(cos(a),sin(a))*r+.5));}
 else if(fx==4){float b=step(.93,rn(vec2(floor(v.y*24.),floor(t*8.))));vec2 sh=vec2(b*(rn(vec2(t))-.5)*.2,0.);o=vec3(tx(u+sh+vec2(.008,0.)).r,tx(u+sh).g,tx(u+sh-vec2(.008,0.)).b);o*=.9+.1*sin(px.y*1.5);}
 else if(fx==5){float n=rn(px+t)*.18;o=vec3(.1,1.,.25)*(pow(l,.7)*1.4+n);o*=1.-length(v-.5)*1.1;}
 else if(fx==6){float k=l;o=k<.25?mix(vec3(0.,0.,.3),vec3(.3,0.,.8),k*4.):k<.5?mix(vec3(.3,0.,.8),vec3(1.,0.,0.),(k-.25)*4.):k<.75?mix(vec3(1.,0.,0.),vec3(1.,.8,0.),(k-.5)*4.):mix(vec3(1.,.8,0.),vec3(1.),(k-.75)*4.);}
 else if(fx==7){vec2 s=vec2(14.)/R;o=tx(cover((floor(v/s)+.5)*s));}
 else if(fx==8){vec2 s=vec2(6.)/R;float k=lu(tx(cover((floor(v/s)+.5)*s)));o=k<.25?vec3(.06,.22,.06):k<.5?vec3(.19,.38,.19):k<.75?vec3(.55,.67,.06):vec3(.61,.74,.06);}
 else if(fx==9){vec2 cell=vec2(18.);vec2 id=floor(px/cell),f=fract(px/cell)-.5;vec3 b=tx(cover((id+.5)*cell/R));b=floor(b*5.)/5.;float d=length(f);float stud=smoothstep(.32,.28,d);float hl=smoothstep(.3,.0,length(f-vec2(-.1,-.1)));o=b*(.8+.2*(f.x-f.y))+stud*(hl*.25-.05*step(.29,d))-(step(.47,max(abs(f.x),abs(f.y))))*.25;}
 else if(fx==10){vec2 cell=vec2(9.,14.);vec2 id=floor(px/cell),f=fract(px/cell);float k=lu(tx(cover((id+.5)*cell/R)));float g=0.;vec2 q=f-.5;
  if(k>.15)g=max(g,step(length(q),.12));if(k>.3)g=max(g,step(abs(q.y),.06)*step(abs(q.x),.35));if(k>.45)g=max(g,step(abs(q.x),.06)*step(abs(q.y),.35));if(k>.6)g=max(g,step(abs(q.x-q.y),.07)*step(length(q),.45));if(k>.75)g=max(g,step(abs(q.x+q.y),.07)*step(length(q),.45));if(k>.88)g=max(g,step(max(abs(q.x),abs(q.y)),.38));o=vec3(.2,1.,.45)*g;}
 else if(fx==11){vec2 q=v*2.-1.;q*=1.+dot(q,q)*.08;vec2 w=q*.5+.5;vec3 m=tx(cover(w));float sl=.75+.25*sin(w.y*R.y*1.4);vec3 mask=vec3(mod(px.x,3.)<1.?1.:.7,mod(px.x+1.,3.)<1.?1.:.7,mod(px.x+2.,3.)<1.?1.:.7);o=m*sl*mask*(1.-dot(q,q)*.25);if(abs(q.x)>1.||abs(q.y)>1.)o=vec3(0.);}
 else if(fx==12){int x=int(mod(px.x,4.)),y=int(mod(px.y,4.));float b=0.;
  if(y==0){b=x==0?0.:x==1?8.:x==2?2.:10.;}else if(y==1){b=x==0?12.:x==1?4.:x==2?14.:6.;}else if(y==2){b=x==0?3.:x==1?11.:x==2?1.:9.;}else{b=x==0?15.:x==1?7.:x==2?13.:5.;}
  o=step(vec3((b+.5)/16.),c);}
 else if(fx==13){float a=.785;mat2 m=mat2(cos(a),-sin(a),sin(a),cos(a));vec2 q=m*px/8.;vec2 f=fract(q)-.5;float r=(1.-l)*.62;o=mix(vec3(.96,.94,.88),vec3(.08),step(length(f),r));}
 else if(fx==14){vec3 p=floor(c*4.+.5)/4.;float e=sob(u,1.5);o=p*(1.-smoothstep(.3,.5,e));vec2 f=fract(px/5.)-.5;o*=.85+.15*step(length(f),.25);}
 else if(fx==15){vec3 s=vec3(0.);for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)s+=tx(u+vec2(float(i),float(j))*2./R);s/=9.;o=floor(s*6.+.5)/6.;o*=1.-smoothstep(.4,.8,sob(u,1.))*.85;}
 else if(fx==16){float e=sob(u,1.2);float hatch=step(.5,fract((px.x+px.y)/6.))*step(l,.45)*.25;o=vec3(.95,.94,.9)-vec3(smoothstep(.08,.6,e)*.85+hatch);}
 else if(fx==17){float e=smoothstep(.15,.5,sob(u,1.2));vec2 g=abs(fract(px/24.)-.5);o=mix(vec3(.04,.24,.57),vec3(.85,.93,1.),e)+step(.48,max(g.x,g.y))*.12;}
 else if(fx==18){float e=smoothstep(.12,.45,sob(u,1.4))*(.75+.25*rn(floor(px/2.)));o=mix(vec3(.08,.2,.14),vec3(.92,.95,.9),e);}
 else if(fx==19){vec3 col=rgbh(fract(v.x*.5+v.y*.3+t*.05))*1.3;o=glow(u,col);}
 else if(fx==20){vec3 col=rgbh(fract(t*.05+.55))*1.2;o=glow(u,col)+glow(u+vec2(.012,.016)*(1.+halo),vec3(.6,0.,.8))*.55;}
 else if(fx==21){o=glow(u,vec3(.2,.9,1.2));vec2 q=v-vec2(.5,.62);if(q.y>0.){vec2 gp=vec2(q.x/q.y,1./q.y-t*.6);vec2 gg=abs(fract(gp*vec2(4.,1.))-.5);o+=vec3(.1,.6,.9)*step(.46,max(gg.x,gg.y))*min(1.,q.y*3.);}}
 else if(fx==22){vec2 j=(vec2(rn(vec2(floor(t*14.),v.y)),rn(vec2(v.x,floor(t*14.))))-.5)*.006;float e=sob(u+j,1.);float f=step(.4,rn(vec2(floor(t*10.))));o=vec3(.55,.45,1.2)*smoothstep(.2,.6,e)*(.7+.3*f)+glow(u,vec3(.3,.2,.9))*.4;}
 else{float dif,spe;vec3 n=relief(u,dif,spe);
  if(fx==23){o=vec3(.5+(dif-.5)*.9);}
  else if(fx==24){vec3 m=mix(vec3(.45,.47,.5),vec3(.95),pow(l,1.2));o=m*(.35+dif*.75)+spe*.9;}
  else if(fx==25){vec3 h=hsv(c);vec3 m;
   if(h.y<.18){m=h.z<.25?vec3(.32,.33,.35):h.z<.5?vec3(.55,.57,.6):h.z<.75?vec3(.78,.8,.84):vec3(.92,.92,.95);}
   else{float hh=h.x*6.;m=hh<.5?vec3(.95,.55,.42):hh<1.2?vec3(.82,.5,.25):hh<2.?vec3(1.,.8,.36):hh<3.?vec3(.42,.72,.58):hh<3.7?vec3(.56,.76,.86):hh<4.4?vec3(.38,.48,.92):hh<5.2?vec3(.66,.46,.86):vec3(.96,.62,.66);}
   o=m*(.3+dif*.85)+spe*.85*m;}
  else if(fx==26){float g=rn(floor(px/3.))*.15+rn(floor(px/11.))*.1;o=vec3(.52,.5,.47)*(.4+dif*.75)+g-.1;}
  else if(fx==27){float fib=rn(vec2(floor(px.x/2.),floor(px.y/7.)))*.06;o=vec3(.93,.91,.85)*(.65+dif*.4)-fib;}
  else{float ring=sin((length((v-vec2(.3,-.4))*vec2(1.,3.))*80.)+rn(floor(px/40.))*2.)*.5+.5;vec3 wood=mix(vec3(.45,.27,.13),vec3(.7,.47,.25),ring);o=wood*(.45+dif*.7)+spe*.25;}}
 gl_FragColor=vec4(o,1.);}`;
    return {
      draw(time, p) {
        if (!glInit() || !camVideo || camVideo.readyState < 2) return false;
        if (!prog) {
          prog = program(VS, FS); buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1,1,-1,-1,1,-1,1,1,-1,1,1]), gl.STATIC_DRAW);
          tex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, tex);
          for (const [k, val] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]]) gl.texParameteri(gl.TEXTURE_2D, k, val);
          loc.a = gl.getAttribLocation(prog, 'a'); for (const k of ['T', 'R', 'TR', 't', 'halo', 'depth', 'light', 'fx', 'mir']) loc[k] = gl.getUniformLocation(prog, k);
        }
        gl.viewport(0, 0, glCanvas.width, glCanvas.height); gl.disable(gl.DEPTH_TEST); gl.useProgram(prog);
        gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.enableVertexAttribArray(loc.a); gl.vertexAttribPointer(loc.a, 2, gl.FLOAT, false, 0, 0);
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, tex);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, camVideo);
        gl.uniform1i(loc.T, 0); gl.uniform2f(loc.R, glCanvas.width, glCanvas.height); gl.uniform2f(loc.TR, camVideo.videoWidth || 1, camVideo.videoHeight || 1);
        gl.uniform1f(loc.t, time); gl.uniform1f(loc.halo, p.halo); gl.uniform1f(loc.depth, p.depth); gl.uniform1f(loc.light, p.orbit ? (time * 0.08) % 1 : p.light);
        gl.uniform1i(loc.fx, FX_INDEX[p.effect] ?? 0); gl.uniform1f(loc.mir, camFacing === 'user' ? 1 : 0);
        gl.drawArrays(gl.TRIANGLES, 0, 6);
        return true;
      }
    };
  })();
  async function startCamera(facing) {
    if (camStream && camFacing === facing) return;
    if (camPending) return camPending;
    stopCamera();
    cameraState = 'requesting';
    camPending = (async () => {
      try {
        if (!navigator.mediaDevices?.getUserMedia) throw new Error('unsupported');
        const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: facing, width: { ideal: 1280 } }, audio: false });
        if (!wantCamera()) { stream.getTracks().forEach(t => t.stop()); return; }
        camStream = stream; camFacing = facing;
        camVideo ||= Object.assign(document.createElement('video'), { muted: true, playsInline: true });
        camVideo.setAttribute('playsinline', ''); camVideo.srcObject = stream; await camVideo.play().catch(() => {});
        cameraState = 'live';
      } catch (e) { cameraState = 'unavailable'; }
      finally { camPending = null; }
    })();
    return camPending;
  }
  function stopCamera() { camStream?.getTracks().forEach(t => t.stop()); camStream = null; camFacing = null; if (camVideo) camVideo.srcObject = null; if (cameraState === 'live') cameraState = 'stopped'; }
  const wantCamera = () => opts.active && opts.experimental && cfg?.kind === 'camera' && !document.hidden;

  // ---------- Local video ----------
  async function loadVideo() {
    if (videoURL || videoState === 'loading') return;
    videoState = 'loading';
    try {
      const blob = await HMStore.getMedia(VIDEO_KEY);
      if (!blob) { videoState = 'none'; return; }
      videoURL = URL.createObjectURL(blob); video.src = videoURL; videoState = 'ready';
    } catch { videoState = 'error'; }
  }
  async function setVideo(file) {
    try { await HMStore.putMedia(VIDEO_KEY, file); localStorage.setItem(VIDEO_NAME_KEY, file.name || 'video'); } catch { return false; }
    if (videoURL) URL.revokeObjectURL(videoURL);
    videoURL = null; videoState = 'none'; await loadVideo(); apply(); return true;
  }

  // ---------- Loop ----------
  function stopLoop() { if (raf) cancelAnimationFrame(raf); raf = 0; }
  function frame(now) {
    raf = requestAnimationFrame(frame);
    const dt = Math.min(0.05, (now - (last || now)) / 1000); last = now;
    const time = now / 1000, k = cfg.kind;
    let glOn = false, videoOn = false;
    if (k === 'tv') tv.draw(dt, cfg.tv);
    else if (k === 'brooklyn') { try { glOn = brooklyn.draw(time, cfg.brooklyn); } catch (e) { console.warn(e); glOn = false; } if (!glOn) matrix.draw(dt, 1); }
    else if (k === 'camera') { let ok = false; try { ok = wantCamera() && camera.draw(time, cfg.camera); } catch (e) { console.warn(e); } glOn = ok; if (!ok) matrix.draw(dt, 1); }
    else if (k === 'video') { videoOn = videoState === 'ready' && !video.paused && video.readyState >= 2; if (!videoOn) matrix.draw(dt, 1); }
    else if (k === 'matrix') matrix.draw(dt, cfg.matrixSpeed);
    glCanvas.style.opacity = glOn ? '1' : '0';
    video.style.opacity = videoOn ? '1' : '0';
    if (k === 'off' || reduced.matches) { stopLoop(); paintStatic(); }
  }
  function paintStatic() { if (!ctx) return; ctx.fillStyle = cfg?.kind === 'off' ? '#000' : '#040805'; ctx.fillRect(0, 0, W(), H()); glCanvas.style.opacity = '0'; video.style.opacity = '0'; }
  function apply() {
    if (!cfg) return;
    els();
    const active = opts.active && !document.hidden;
    const v = cfg.video;
    video.style.filter = 'blur(' + (v.matte * 14).toFixed(1) + 'px) brightness(' + v.brightness + ') sepia(' + (v.green * 0.8) + ') hue-rotate(' + (v.green * 70) + 'deg) saturate(' + (1 + v.green) + ')';
    grid.hidden = !(cfg.kind === 'video' && v.grid);
    if (cfg.kind === 'video' && active) { loadVideo().then(() => { if (videoState === 'ready' && opts.active && !document.hidden) video.play().catch(() => {}); }); } else video.pause();
    if (wantCamera()) startCamera(cfg.camera.facing === 'user' ? 'user' : 'environment'); else stopCamera();
    if (!active) { stopLoop(); return; }
    if (cfg.kind === 'off' || reduced.matches) { stopLoop(); paintStatic(); return; }
    if (!raf) { last = 0; raf = requestAnimationFrame(frame); }
  }
  reduced.addEventListener?.('change', apply);
  return {
    configure(next, o) { cfg = JSON.parse(JSON.stringify(next)); opts = { ...opts, ...o }; apply(); },
    setVideo, cameraEffects: CAMERA_EFFECTS,
    get videoName() { try { return localStorage.getItem(VIDEO_NAME_KEY) || ''; } catch { return ''; } },
    get cameraState() { return cameraState; }
  };
})();
window.HMBackground = HMBackground;
