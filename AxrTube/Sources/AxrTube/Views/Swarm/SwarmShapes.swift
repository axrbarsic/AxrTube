/// Из чего рой складывает фигуры: по четырём случайным числам частицы — её место в фигуре.
/// Числа фигуры дробные, поэтому каждый вид — не одна картинка, а бесконечное семейство.
enum SwarmShapes {
    static let source = types + solids + curves + living + deep + space + choice

    private static let types = """

    struct Figure {
        int kind, folds, copies, turns;
        float4 a, b, c;
        float gap, size, seed, pace;
    };
    constant float tau = 6.2831853;

    static float3 spinY(float3 p, float t) { float c = cos(t), s = sin(t); return float3(p.x * c + p.z * s, p.y, p.z * c - p.x * s); }
    static float3 spinX(float3 p, float t) { float c = cos(t), s = sin(t); return float3(p.x, p.y * c - p.z * s, p.y * s + p.z * c); }
    static float3 spinZ(float3 p, float t) { float c = cos(t), s = sin(t); return float3(p.x * c - p.y * s, p.x * s + p.y * c, p.z); }
    /// Точка на шаре, без сгущения у полюсов.
    static float3 ball(float2 u) {
        float z = u.y * 2.0 - 1.0, r = sqrt(max(1.0 - z * z, 0.0)), t = u.x * tau;
        return float3(r * cos(t), z, r * sin(t));
    }
    /// Нитка вокруг линии: густая в середине.
    static float3 fuzz(float2 u, float w, float wide) { return ball(u) * wide * w * w; }

    """

    private static let solids = """

    static float superform(float t, float m, float3 n) {
        float x = pow(abs(cos(m * t / 4.0)), n.y) + pow(abs(sin(m * t / 4.0)), n.z);
        return clamp(pow(max(x, 1e-4), -1.0 / n.x), 0.15, 1.7);
    }
    static float3 bloom(constant Figure &f, float4 u) {
        float t = (u.x - 0.5) * tau, p = asin(clamp(u.y * 2.0 - 1.0, -1.0, 1.0));
        float r = superform(t, float(f.folds), 0.35 + f.a.xyz * float3(2.2, 2.4, 2.4));
        float q = superform(p, float(f.turns), 0.6 + f.b.xyz * float3(3.0, 2.0, 2.0));
        float shell = u.z < 0.75 ? 1.0 : 0.35 + 0.4 * f.c.x;
        return float3(r * cos(t) * q * cos(p), r * sin(t) * q * cos(p), q * sin(p)) * 0.72 * shell;
    }
    static float3 urchin(constant Figure &f, float4 u) {
        float3 d = ball(u.xy);
        float t = atan2(d.z, d.x), p = acos(clamp(d.y, -1.0, 1.0));
        float r = 0.62 + (0.12 + 0.26 * f.a.x) * sin(float(f.folds) * t + f.a.y * tau) * sin(float(f.turns) * p)
            + 0.18 * f.a.z * cos(float(f.turns) * t - float(f.folds) * p + f.a.w * tau);
        return d * r * (u.z < 0.8 ? 1.0 : 0.5);
    }
    /// Рёбра куба, октаэдра или икосаэдра, вложенных друг в друга и вращающихся навстречу.
    static float3 crystal(constant Figure &f, float4 u, float time) {
        int pick = int(u.x * 997.0), nest = int(u.z * 3.0), kind = (int(f.a.x * 3.0) + nest * (f.a.y > 0.5 ? 1 : 0)) % 3;
        float along = u.y, x = pick & 1 ? 1.0 : -1.0, y = pick & 2 ? 1.0 : -1.0, z = pick & 4 ? 1.0 : -1.0;
        const float gold = 1.618034;
        float3 p;
        if (kind == 0) { p = float3(along * 2.0 - 1.0, x, y) * 0.60; }
        else if (kind == 1) { p = float3(x * along, y * (1.0 - along), 0.0) * 1.05; }
        else if ((pick >> 3) % 5 == 0) { p = float3(0.0, along * 2.0 - 1.0, x * gold) * 0.52; }
        else { p = mix(float3(0.0, x, y * gold), float3(z * gold, 0.0, y), along) * 0.52; }
        int axis = (pick / 40) % 3;
        p = axis == 0 ? p : axis == 1 ? p.yzx : p.zxy;
        float turn = time * f.pace * (nest & 1 ? -0.8 : 0.5) + f.b.x * tau;
        p = spinX(spinY(p, turn), turn * f.b.y);
        return p * (1.0 - 0.30 * float(nest)) + fuzz(u.zw, u.w, 0.022);
    }
    static float3 starry(constant Figure &f, float4 u) {
        float3 d = ball(u.xy), n = normalize(float3(0.0, 1.0, 1.618034));
        float3 s = abs(d);
        float near = max(dot(s, n), max(dot(s, n.yzx), dot(s, n.zxy)));
        float peak = pow(smoothstep(0.80 + 0.08 * f.a.y, 1.0, near), 1.0 + 2.5 * f.a.x);
        return d * (0.34 + 0.12 * f.a.z + 0.72 * peak);
    }

    """

    private static let curves = """

    static float3 knot(constant Figure &f, float4 u) {
        float p = float(2 + f.folds % 4), q = float(f.turns % 5 + (f.turns % 5 == int(p) ? 3 : 1)), t = u.x * tau;
        float r = 0.70 + (0.16 + 0.14 * f.a.x) * cos(q * t);
        float3 middle = float3(r * cos(p * t), r * sin(p * t), (0.18 + 0.24 * f.a.y) * sin(q * t));
        float around = u.y * tau, wide = 0.035 + 0.09 * f.a.z;
        return middle + (float3(cos(p * t), sin(p * t), 0.0) * cos(around) + float3(0, 0, 1) * sin(around)) * wide * (u.z < 0.6 ? 1.0 : u.w);
    }
    static float3 loops(constant Figure &f, float4 u, float time) {
        float t = u.x * tau, slow = time * 0.12 * f.pace;
        float3 often = float3(1 + f.folds % 5, 2 + f.turns % 4, 1 + (f.folds + f.turns) % 5);
        float3 p = sin(often * t + f.a.xyz * tau + slow * float3(1.0, 1.3, 0.7));
        p += 0.35 * f.b.x * sin(often.zxy * 2.0 * t + f.b.yzw * tau);
        return p * float3(0.80, 0.68, 0.62) + fuzz(u.zw, u.y, 0.05 + 0.05 * f.c.x);
    }
    /// Узор калейдоскопа: в каждом секторе одни и те же линии, соседний сектор отражён, а узор ещё и выгнут в глубину.
    static float3 mandala(constant Figure &f, float4 u, float time) {
        int sectors = f.folds * 2, sector = int(u.x * float(sectors)), line = int(u.z * 5.0);
        float wide = tau / float(sectors), s = u.y, id = float(line);
        float4 k = fract(f.a * (id + 1.7) * 3.1 + f.b);
        float bend = 0.5 + 0.5 * sin((1.0 + floor(k.x * 4.0)) * s * 3.14159 + k.y * tau + time * 0.35 * f.pace);
        float angle = wide * (line == 0 ? 0.0 : bend);
        float r = line == 4 ? 0.35 + 0.6 * k.w + 0.12 * sin(s * 3.14159 * 2.0) : 0.10 + 0.92 * s;
        if (line == 4) { angle = wide * s; }
        if (sector & 1) { angle = -angle; }
        angle += float((sector + 1) / 2) * 2.0 * wide;
        float deep = (f.c.x - 0.5) * 0.9 * (r * r) + 0.22 * f.c.y * sin(s * 3.14159 * (1.0 + floor(k.z * 3.0)) + time * 0.5);
        return float3(r * cos(angle), r * sin(angle), deep) + fuzz(u.wx, u.w, 0.03);
    }
    static float3 flower(constant Figure &f, float4 u, float time) {
        int layer = int(u.z * 3.0);
        float n = float(f.folds), t = u.x * tau, open = 0.55 + 0.35 * f.a.x + 0.12 * sin(time * 0.8);
        float petal = pow(abs(cos(n * t * 0.5)), 0.35 + 0.9 * f.a.y), edge = u.w < 0.45 ? 1.0 : sqrt(u.y);
        float r = petal * edge * (1.0 - 0.24 * float(layer));
        float up = r * r * open * (0.6 + 0.55 * float(layer)) - 0.32 + 0.10 * sin(n * t + f.a.z * tau) * r;
        return spinZ(float3(r * cos(t), r * sin(t), up), float(layer) * 3.14159 / n);
    }

    """

    private static let living = """

    static float3 heart(constant Figure &f, float4 u, float beat) {
        float t = u.x * tau, s = sin(t), b = (u.y - 0.5) * 3.14159, shell = u.z < 0.8 ? 1.0 : 0.55;
        float2 line = float2(16.0 * s * s * s, 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t) + 2.0) / 17.5;
        return float3(line * cos(b), (0.30 + 0.22 * f.a.x) * sin(b)) * shell * (0.92 + 0.22 * beat);
    }
    /// Кривая Фэя, согнутая вдоль тела: крылья машут, громкий звук — чаще и шире.
    static float3 butterfly(constant Figure &f, float4 u, float time, float voice) {
        float t = u.x * tau * 6.0;
        float r = exp(sin(t)) - 2.0 * cos(4.0 * t) + pow(sin((2.0 * t - 3.14159) / 24.0), 5.0);
        float2 p = float2(cos(t), sin(t)) * r * 0.29 * (u.z < 0.55 ? 1.0 : sqrt(u.y));
        float flap = 0.35 + (0.35 + 0.35 * voice) * sin(time * (3.0 + 2.0 * f.a.x));
        return float3(p.x * cos(flap), p.y - 0.12, abs(p.x) * sin(flap)) + fuzz(u.yz, u.w, 0.02);
    }
    static float3 galaxy(constant Figure &f, float4 u, float time) {
        float r = pow(u.x, 0.85), arm = floor(u.y * float(f.folds)) / float(f.folds) * tau;
        float2 blur = (float2(u.z, u.w) - 0.5) * float2(u.z - 0.5, u.w - 0.5) * 4.0 * sign(float2(u.z, u.w) - 0.5);
        float t = arm + r * (2.0 + 4.0 * f.a.x) + blur.x * (0.25 + 0.25 * f.a.z) - time * f.pace * 0.35 / (0.35 + r);
        float3 p = float3(cos(t) * r * 1.55, blur.y * 0.30 * (1.2 - r), sin(t) * r * 1.55);
        return spinX(p, 0.45 + 0.5 * f.a.y);
    }
    static float3 helix(constant Figure &f, float4 u, float time) {
        float x = (u.x - 0.5) * 4.2, strands = float(2 + f.folds % 3), id = floor(u.y * strands) / strands * tau;
        float t = x * (1.6 + 2.2 * f.a.x) + id + time * f.pace * 0.7, r = 0.42 + 0.18 * f.a.y * sin(x * 2.0 + f.a.z * tau + time * 0.5);
        if (u.z < 0.25) {
            // Перекладины, как у лестницы ДНК.
            float step = 0.21;
            x = floor(x / step) * step;
            t = x * (1.6 + 2.2 * f.a.x) + id + time * f.pace * 0.7;
            r *= u.w;
        }
        return float3(x, r * cos(t), r * sin(t)) + fuzz(u.wy, u.z, 0.05);
    }
    static float3 tornado(constant Figure &f, float4 u, float time) {
        float h = u.x, r = 0.08 + (0.45 + 0.4 * f.a.x) * pow(h, 1.4) * (0.8 + 0.2 * u.z);
        float t = u.y * tau * (u.w < 0.6 ? 0.12 : 1.0) + floor(u.z * float(f.folds)) / float(f.folds) * tau + h * (4.0 + 6.0 * f.a.y) - time * f.pace * 2.2 / (0.5 + r);
        float bend = 0.16 * sin(h * 4.0 + time * 1.1);
        return float3(r * cos(t) + bend, h * 1.9 - 0.95, r * sin(t));
    }
    /// Стайки с хвостами: каждая сама крутит петли.
    static float3 comets(constant Figure &f, float4 u, float time) {
        int heads = 2 + f.folds % 5;
        float id = floor(u.x * float(heads)), t = time * (0.55 + 0.25 * abs(f.pace)) + id * 2.399 + f.seed - u.y * u.y * 0.9;
        float4 k = fract(f.a + id * 0.618);
        float3 p = sin(t * (1.0 + k.xyz * 1.4) + k.yzw * tau) + 0.4 * sin(t * (2.3 + k.zxy) + k.wxy * tau);
        return p * float3(1.30, 0.62, 0.70) + ball(u.zw) * (0.02 + 0.10 * u.y);
    }
    /// Гироскоп: кольца крутятся каждое вокруг своей оси, внутри горит ядро.
    static float3 rings(constant Figure &f, float4 u, float time) {
        int count = 2 + f.folds % 5, id = int(u.x * float(count));
        if (u.w < 0.12) { return ball(u.yz) * 0.20; }
        float t = u.y * tau, k = fract(f.a.x + float(id) * 0.618), r = 1.0 - 0.13 * float(id);
        float3 p = float3(cos(t), 0.0, sin(t)) * (r + (u.z - 0.5) * 0.07);
        return spinY(spinX(p, time * f.pace * (0.5 + k) + k * tau), k * tau + time * 0.2);
    }

    """

    private static let choice = """

    static float3 shape(constant Figure &f, float4 u, float time, float voice, float beat) {
        // Копии в ряду отражены через одну.
        int copy = int(fract(u.w * 61.7 + u.x * 13.3) * float(f.copies));
        time += f.seed;
        float3 p;
        switch (f.kind) {
        case 0: p = bloom(f, u); break;
        case 1: p = knot(f, u); break;
        case 2: p = urchin(f, u); break;
        case 3: p = mandala(f, u, time); break;
        case 4: p = galaxy(f, u, time); break;
        case 5: p = helix(f, u, time); break;
        case 6: p = crystal(f, u, time); break;
        case 7: p = loops(f, u, time); break;
        case 8: p = flower(f, u, time); break;
        case 9: p = heart(f, u, beat); break;
        case 10: p = butterfly(f, u, time, voice); break;
        case 11: p = starry(f, u); break;
        case 12: p = comets(f, u, time); break;
        case 13: p = tornado(f, u, time); break;
        case 15: p = tesseract(f, u, time); break;
        case 16: p = lattice(f, u, time); break;
        case 17: p = gyroid(f, u, time); break;
        case 18: p = braid(f, u, time); break;
        case 19: p = globe(f, u, time); break;
        case 20: p = nebula(f, u, time); break;
        case 21: p = mass(f, u, time); break;
        case 22: p = sheets(f, u, time); break;
        case 23: p = streams(f, u, time); break;
        case 24: p = grid(f, u, time); break;
        case 25: p = dust(f, u, time); break;
        case 26: p = tunnel(f, u, time); break;
        default: p = rings(f, u, time); break;
        }
        if (copy & 1) { p.x = -p.x; }
        p *= f.size;
        p.x += (float(copy) - 0.5 * float(f.copies - 1)) * f.gap;
        return p;
    }

    """
}
