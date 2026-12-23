/// «Море слов»: искры живут в памяти видеочипа, складываются в буквы и осыпаются в воду.
enum SeaShader {
    static let source = FogShader.tools + shared + SeaDust.source + sparks + water + finish

    private static let shared = """

    struct Sea {
        float4 colors[5];
        float3 touch;
        float2 window;
        float time, dt, level, hit, energy, shift, yaw, roll, bob, horizon, deck, away, spark, flight, thick;
    };
    struct Flock { float age, fallen, word, words; };
    struct Spark { float4 place, speed; };
    constant int bands = \(WavesState.bandCount), slots = \(WavesState.slotCount);

    static float3 chance(uint id, float salt) {
        float2 seed = float2(float(id & 1023u), float(id >> 10)) + salt;
        return float3(hash(seed + 0.17), hash(seed + 7.31), hash(seed + 13.7));
    }
    /// Громкость частоты: басы в середине, шипящие по краям, вдаль уходит то, что звучало раньше.
    static float heard(constant Sea &s, constant float *history, float x, float z) {
        float u = min(abs(x) / (s.window.x * 0.5 + max(z, 0.0) * 0.55), 1.0);
        float slot = clamp(max(z, 0.0) / (s.away * 3.2) * float(slots - 2) + 1.0 - s.shift, 0.0, float(slots) - 1.001);
        int low = int(slot);
        return mix(value(history + low * bands, bands, u), value(history + (low + 1) * bands, bands, u), slot - float(low));
    }
    /// Уровень воды: частоты поднимают её, зыбь бежит навстречу.
    static float tide(constant Sea &s, constant float *history, float x, float z) {
        float loud = heard(s, history, x, z), far = z + s.flight, unit = s.deck;
        float swell = sin(x / (unit * 1.5) + s.time * 0.8) * sin(far / (unit * 1.1) - s.time * 0.5) * 0.12
            + sin((x * 0.7 + far) / (unit * 0.62) + s.time * 1.3) * 0.06;
        float rock = noise(float2(x / (unit * 1.15), far / (unit * 1.15)));
        return -unit + unit * (swell + loud * (0.35 + 1.5 * rock) * smoothstep(-0.35, 0.5, z / s.away));
    }
    /// Камера обходит слова дугой: x и y на экране, z — во сколько раз ближе обычного.
    static float3 seen(constant Sea &s, float3 p) {
        float c = cos(s.yaw), n = sin(s.yaw);
        p = float3(p.x * c - p.z * n, p.y + s.bob, p.x * n + p.z * c);
        float near = s.away / max(s.away + p.z, s.away * 0.06);
        float2 at = float2(p.x, -p.y) * near;
        c = cos(s.roll); n = sin(s.roll);
        at = float2(at.x * c + at.y * n, at.y * c - at.x * n);
        return float3(at + float2(s.window.x * 0.5, s.horizon), near);
    }
    static float4 onScreen(constant Sea &s, float2 at) {
        return float4(at.x / s.window.x * 2.0 - 1.0, 1.0 - at.y / s.window.y * 2.0, 0, 1);
    }

    """

    private static let sparks = """

    struct Dot { float4 place [[position]]; float size [[point_size]]; float light; };
    /// Быстрая искра смазывается в чёрточку, как на снимке с выдержкой.
    struct Streak { float4 place [[position]]; float size [[point_size]]; float light [[flat]]; float3 trail [[flat]]; };

    /// Первый проход рисует сами искры, второй — их отражение в воде.
    vertex Streak seaSpark(uint id [[vertex_id]], uint copy [[instance_id]], constant Sea &s [[buffer(0)]],
                        const device Spark *sparks [[buffer(1)]], constant float *history [[buffer(2)]], constant float &scale [[buffer(3)]]) {
        float4 spark = sparks[id].place;
        float3 p = spark.xyz;
        float light = spark.w;
        // Дальняя сторона буквы темнее ближней: так виден объём.
        light *= 0.55 + 0.45 * smoothstep(s.thick * 0.6, -s.thick * 0.6, p.z + s.deck * 0.2);
        if (copy == 1) {
            float level = tide(s, history, p.x, p.z), up = p.y - level;
            if (up < 1.5) { light = 0.0; }
            float ripple = noise(float2(p.x / (s.deck * 0.5), up / (s.deck * 0.10) + s.time * 2.6)) - 0.5;
            p.x += ripple * (2.0 + up * 0.16);
            p.y = level - up * 0.92;
            light *= 0.40 * exp(-up / (s.deck * 2.6));
        }
        float3 at = seen(s, p), v = sparks[id].speed.xyz;
        if (copy == 1) { v.y = -v.y; }
        float2 trail = (at.xy - seen(s, p - v * 0.011).xy) * scale;
        float grit = chance(id, 3.0).z, size = s.spark * (0.78 + 0.62 * grit * grit) * clamp(at.z, 0.2, 7.0) * scale;
        float run = min(length(trail), 13.0 * scale), body = max(size, 1.0);
        run = run > body * 0.5 ? run : 0.0;
        Streak out;
        out.place = onScreen(s, at.xy - (run > 0.0 ? normalize(trail) * run * 0.5 / scale : 0.0));
        out.size = body + run;
        out.trail = float3(run > 0.0 ? normalize(trail) : float2(1, 0), body / out.size);
        // Тот же свет ложится на большую длину, поэтому след бледнее.
        out.light = light * min(size, 1.0) * smoothstep(9.0, 4.0, at.z) * mix(1.0, body / out.size, 0.75);
        if (out.light < 0.004) { out.place = float4(-9, -9, 0, 1); }
        return out;
    }
    fragment float4 seaStreak(Streak in [[stage_in]], float2 at [[point_coord]]) {
        float2 to = at * 2.0 - 1.0;
        float along = dot(to, in.trail.xy), aside = dot(to, float2(-in.trail.y, in.trail.x)), body = in.trail.z;
        float past = max(abs(along) - (1.0 - body), 0.0);
        float light = smoothstep(1.0, 0.35, (past * past + aside * aside) / (body * body));
        return float4(in.light * light * (body < 0.99 ? 0.35 + 0.65 * smoothstep(-1.0, 0.8, along) : 1.0), 0, 0, 0);
    }
    fragment float4 seaDot(Dot in [[stage_in]], float2 at [[point_coord]]) {
        float2 to = at * 2.0 - 1.0;
        return float4(in.light * smoothstep(1.0, 0.35, dot(to, to)), 0, 0, 0);
    }

    """

    private static let water = """

    /// Вода: ряды точек летят навстречу, гребни горят.
    vertex Dot seaWater(uint id [[vertex_id]], constant Sea &s [[buffer(0)]], constant float *history [[buffer(1)]], constant float &scale [[buffer(2)]]) {
        const int across = \(SeaRenderer.waterColumns), deep = \(SeaRenderer.waterRows);
        float row = float(id / across), column = float(id % across);
        // Ряды гуще у ног и реже вдали.
        float gap = s.deck * 0.20, near = -s.away * 0.62;
        float k = row - fract(s.flight / gap), z = near + gap * k * (1.0 + k * 0.012);
        float span = s.window.x * 0.62 * (1.0 + max(z, 0.0) / s.away) + 40.0;
        float x = ((column + 0.5) / float(across) * 2.0 - 1.0) * span;
        float level = tide(s, history, x, z), loud = heard(s, history, x, z), tall = (level + s.deck) / s.deck;
        float3 at = seen(s, float3(x, level, z));
        Dot out;
        out.place = onScreen(s, at.xy);
        float size = s.spark * 1.25 * clamp(at.z, 0.35, 2.4) * scale;
        out.size = max(size, 1.0);
        float shade = smoothstep(float(deep), float(deep) * 0.55, k) * smoothstep(0.0, 6.0, k);
        // Слова светят на воду под собой.
        float lamp = exp(-abs(z) / (s.away * 0.30)) * exp(-x * x / (s.window.x * s.window.x * 0.12)) * (0.10 + 0.35 * s.level);
        out.light = (0.10 + 0.55 * max(tall, 0.0) + 0.55 * loud + lamp) * shade * min(size, 1.0);
        return out;
    }

    struct Air { float4 place [[position]]; float light; };
    vertex Air seaSky(uint id [[vertex_id]], uint row [[instance_id]], constant Sea &s [[buffer(0)]]) {
        float2 uv = float2(float(id / 2) / 24.0, (float(row) + float(id % 2)) / 20.0) * 1.5 - 0.25;
        float2 from = (uv * s.window - float2(s.window.x * 0.5, s.horizon)) / s.deck;
        float c = cos(s.roll), n = sin(s.roll);
        float2 at = float2(from.x * c + from.y * n, from.y * c - from.x * n) * s.deck + float2(s.window.x * 0.5, s.horizon - s.bob);
        float cloud = puffs(from * float2(0.34, 0.62) + float2(s.yaw * 5.0 + s.time * 0.06, s.time * 0.03), 4);
        float glow = exp(-abs(from.y) * (from.y > 0.0 ? 2.2 : 0.75)) * exp(-from.x * from.x * 0.035);
        Air out;
        out.place = onScreen(s, at);
        out.light = glow * (0.10 + 0.30 * s.energy + 0.16 * s.hit) * (0.35 + 1.1 * cloud)
            + smoothstep(0.48, 0.85, cloud) * (0.03 + 0.10 * s.energy) * step(from.y, 0.0);
        return out;
    }
    fragment float4 seaAir(Air in [[stage_in]]) { return float4(in.light, 0, 0, 0); }

    """

    private static let finish = """

    struct Corner { float4 place [[position]]; };
    vertex Corner seaCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }
    /// Сияние вокруг ярких искр берётся из уменьшенных копий картинки, цвета — из темы.
    fragment float4 seaTone(Corner in [[stage_in]], constant Sea &s [[buffer(0)]], texture2d<float> scene [[texture(0)]]) {
        constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 uv = in.place.xy / float2(scene.get_width(), scene.get_height());
        float light = scene.sample(soft, uv, level(0)).x;
        float halo = scene.sample(soft, uv, level(2.5)).x * 0.28 + scene.sample(soft, uv, level(4.0)).x * 0.30 + scene.sample(soft, uv, level(5.5)).x * 0.34;
        float amount = 1.0 - exp(-(light + halo * (0.60 + 0.35 * s.level)) * 1.25);
        amount += (hash(in.place.xy + fract(s.time) * 61.0) - 0.5) * (0.008 + 0.016 * amount);
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return float4(mix(s.colors[low].rgb, s.colors[low + 1].rgb, at - float(low)), 1);
    }
    """
}
