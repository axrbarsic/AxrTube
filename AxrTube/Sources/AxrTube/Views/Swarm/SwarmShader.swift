/// «Рой»: только частицы. Каждую тянет на место пружина, несёт ветер и толкает звук, поэтому фигуры собираются как живые.
enum SwarmShader {
    static let source = FogShader.tools + SwarmShapes.source + physics + drawing

    private static let physics = """

    struct Swarm {
        float4 colors[5];
        float4 turn[3];
        float4 turnWas[3];
        float4 spin;
        float2 size;
        float time, dt, age, energy, flash, voice, presence, sinceShock, shock, distance, keep, contrast;
        float share, spread, order, stiffness, damping, swell, shareBefore;
        int style, isNew;
    };
    struct Mote { float4 at, speed; };

    /// Четыре независимых случайных числа на частицу.
    static float4 fate(uint id) {
        uint4 v = uint4(id, id * 7u + 13u, id * 31u + 101u, id * 113u + 7u) * 1664525u + 1013904223u;
        v += v.yzwx * v.wxyz; v ^= v >> 16u; v += v.yzwx * v.wxyz;
        return float4(v >> 8u) / 16777216.0;
    }
    /// Ветер без стоков: частицы кружит, но не сбивает в кучу.
    static float3 wind(float3 p, float t) {
        float3 q = p * 2.1 + float3(t * 0.31, -t * 0.23, t * 0.27);
        float3 a = float3(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
        q = q.yzx * 2.3 + a * 0.8;
        return a + 0.55 * float3(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
    }
    /// Толчок, с которым частица срывается с прежнего места.
    static float3 leap(int style, float3 p, float4 u) {
        float3 out = p / max(length(p), 0.15), any = ball(u.zw);
        switch (style) {
        case 0: return out * (2.2 + 2.5 * u.x) + any * 0.5;
        case 1: return cross(float3(0.2, 1.0, 0.1), p) * 4.2 + out * 0.8;
        case 2: return float3(any.x * 1.3, 3.4 + 1.6 * u.y, any.z * 1.3);
        case 3: return -p * 5.0 + any * 0.4;
        case 4: return float3(sign(p.y + 0.001) * (2.6 + 1.5 * u.x), any.y * 0.6, any.z);
        default: return any * (1.6 + 2.6 * u.y);
        }
    }
    constant uint dusty = 14;

    kernel void swarmFly(uint id [[thread_position_in_grid]], constant Swarm &w [[buffer(0)]], constant Figure *figures [[buffer(1)]],
                         constant float *bands [[buffer(2)]], device Mote *motes [[buffer(3)]]) {
        float4 u = fate(id), v = fate(id + 7000003u);
        Mote m = motes[id];
        if (w.isNew) { m.at = float4(ball(v.xy) * (0.4 + 2.2 * v.z), 0); m.speed = float4(0); }
        float dt = w.dt;
        float3 p = m.at.xyz, s = m.speed.xyz, blow = wind(p, w.time);

        if (id % dusty == 0) {
            // Редкая пыль вокруг: по ней видно глубину и кувырки.
            s += (blow * (0.05 + 0.22 * w.energy) - s) * min(dt * 1.5, 1.0);
            p += s * dt;
            if (length(p) > 3.4) { p *= -0.97; }
            motes[id] = { float4(p, 0.10 + 0.25 * w.energy), float4(s, 0) };
            return;
        }

        float line = u.x, late = mix(v.x, line, w.order) * w.spread, since = w.age - late;
        bool moved = since >= 0.0;
        bool side = v.y < (moved ? w.share : w.shareBefore);
        constant Figure &f = figures[(moved ? 0 : 2) + (side ? 1 : 0)];
        float beat = w.shock * exp(-w.sinceShock * 7.0);
        float3 goal = shape(f, u, w.time, w.voice, beat);
        // Полосы звука раскладываются по фигуре симметрично, как в калейдоскопе.
        float loud = value(bands, 24, abs(fract(line * float(f.folds) + 0.25) * 2.0 - 1.0));
        goal *= 1.0 + w.swell * (loud * (0.35 + 0.65 * v.z) + 0.25 * w.voice) * (side ? 0.6 : 1.0);

        if (moved && since < dt) { s += leap(w.style, p, v) * (0.55 + 0.6 * w.energy + 0.4 * v.w); }
        // Сначала вольный полёт, потом пружина крепнет и ставит частицу на место.
        float hold = moved ? smoothstep(0.0, 0.8, since) : 1.0, free = 1.0 - hold;
        float k = w.stiffness * (0.55 + 0.9 * v.z) * (0.04 + 0.96 * hold) * (0.10 + 0.90 * w.presence);
        float rub = 2.0 * sqrt(k) * w.damping + 0.5;
        s += (goal - p) * k * dt;
        s += blow * (0.10 + 0.55 * w.energy + 2.2 * free + 1.6 * loud * v.w * v.w + 0.8 * (1.0 - w.presence)) * dt * 2.0;
        // От удара по рою изнутри наружу бежит волна.
        float far = length(p), front = (far - w.sinceShock * 3.6) / 0.22;
        float kick = exp(-front * front) * w.shock * exp(-w.sinceShock * 1.8);
        s += p / max(far, 0.1) * kick * (9.0 + 14.0 * v.w * v.w) * dt * 4.0;
        s *= exp(-rub * dt);
        float fast = length(s);
        if (fast > 9.0) { s *= 9.0 / fast; }
        p += s * dt;
        float heat = 0.42 + 1.25 * loud + 0.35 * min(fast * 0.35, 1.0) + 1.5 * kick + 0.35 * w.flash;
        m.at = float4(p, m.at.w + (heat - m.at.w) * min(dt * 14.0, 1.0));
        m.speed = float4(s, 0);
        motes[id] = m;
    }

    """

    private static let drawing = """

    struct Spark { float4 place [[position]]; float size [[point_size]]; float light; };

    vertex Spark swarmSpark(uint id [[vertex_id]], constant Swarm &w [[buffer(0)]], const device Mote *motes [[buffer(1)]]) {
        float4 u = fate(id + 90001u);
        float3 p = motes[id].at.xyz;
        // Дальние от оси частицы в кувырке чуть отстают: рой закручивается, а не вертится как деревяшка.
        float lag = -w.spin.w * (0.015 + 0.055 * min(length(p), 1.6)) * (0.4 + 0.9 * u.x), c = cos(lag), n = sin(lag);
        float3 axis = w.spin.xyz;
        p = p * c + cross(axis, p) * n + axis * dot(axis, p) * (1.0 - c);
        p = w.turn[0].xyz * p.x + w.turn[1].xyz * p.y + w.turn[2].xyz * p.z;
        float away = w.distance - p.z;
        const float focal = 3.15;
        Spark out;
        out.place = float4(-9, -9, 0, 1);
        out.size = 1.0;
        out.light = 0.0;
        if (away < 0.35) { return out; }
        out.place = float4(p.x * focal * w.size.y / w.size.x, p.y * focal, 0.5 * away, away);
        float size = w.size.y * 0.0046 * (0.55 + 0.9 * u.y * u.y) * 4.2 / away;
        out.size = clamp(size, 1.0, w.size.y * 0.028);
        float deep = clamp(0.55 + 0.62 * p.z, 0.07, 1.9), twinkle = 0.8 + 0.2 * sin(w.time * (2.0 + 5.0 * u.z) + u.w * 40.0);
        out.light = motes[id].at.w * deep * twinkle * min(size * size, 1.0) * smoothstep(0.35, 1.2, away) * (0.10 + 0.90 * w.presence)
            // Свет копится за несколько кадров: неподвижная частица не должна разгораться.
            * (0.25 + 1.6 * (1.0 - w.keep));
        return out;
    }
    fragment float4 swarmDot(Spark in [[stage_in]], float2 at [[point_coord]]) {
        float2 to = at * 2.0 - 1.0;
        return float4(in.light * smoothstep(1.0, 0.15, dot(to, to)), 0, 0, 0);
    }

    struct Corner { float4 place [[position]]; };
    vertex Corner swarmCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }
    /// Прежний кадр гаснет не сразу: быстрые частицы тянут за собой световой след.
    fragment float4 swarmTrail(Corner in [[stage_in]], constant Swarm &w [[buffer(0)]], texture2d<float> old [[texture(0)]]) {
        return float4(max(old.read(uint2(in.place.xy)).x * w.keep - 0.0004, 0.0), 0, 0, 1);
    }
    fragment float4 swarmTone(Corner in [[stage_in]], constant Swarm &w [[buffer(0)]], texture2d<float> scene [[texture(0)]]) {
        constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 uv = in.place.xy / w.size;
        float light = scene.sample(soft, uv, level(0)).x;
        float halo = scene.sample(soft, uv, level(2.5)).x * 0.22 + scene.sample(soft, uv, level(4.5)).x * 0.26;
        // Логарифм, как у глаза: видна и одинокая искра, и отдельные частицы в самой гуще.
        light += halo * (0.10 + 0.25 * w.voice);
        float amount = log(1.0 + light * 7.0) / log(1.0 + 7.0 * 11.0);
        amount = mix(amount, amount * amount * (3.0 - 2.0 * amount), w.contrast);
        amount += (hash(in.place.xy + fract(w.time) * 61.0) - 0.5) * (0.006 + 0.016 * amount);
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return float4(mix(w.colors[low].rgb, w.colors[low + 1].rgb, at - float(low)), 1);
    }
    """
}
