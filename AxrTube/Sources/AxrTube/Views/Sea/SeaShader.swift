/// «Море слов»: искры живут в памяти видеочипа, складываются в буквы и осыпаются в воду.
enum SeaShader {
    static let source = FogShader.tools + shared + flight + sparks + water + finish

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

    private static let flight = """

    static float3 swirl(float3 p, float time) {
        float a = noise(p.yz * 0.011 + time * 0.21), b = noise(p.zx * 0.011 - time * 0.17 + 31.0), c = noise(p.xy * 0.011 + time * 0.13 + 57.0);
        return (float3(b - c, c - a, a - b)) * 2.0;
    }

    kernel void seaFly(constant Sea &s [[buffer(0)]], constant Flock &f [[buffer(1)]], constant float *history [[buffer(2)]],
                       constant float *wave [[buffer(3)]], constant float4 *centers [[buffer(4)]],
                       const device float4 *text [[buffer(5)]], device Spark *sparks [[buffer(6)]], uint id [[thread_position_in_grid]]) {
        Spark spark = sparks[id];
        float3 p = spark.place.xyz, v = spark.speed.xyz, luck = chance(id, 3.0);
        float4 home = text[id];
        float passed = f.word - home.w;

        // Фраза собирается вся сразу, а распадается волной слева направо.
        bool isUp = f.age > luck.x * 0.09;
        float loose = f.fallen < 0.0 ? -1.0 : f.fallen - (home.x / s.window.x + 0.5) * 0.16 - luck.x * 0.10;
        if (loose >= 0.0) { isUp = false; }

        float glow = 0.0;
        if (isUp) {
            float now = exp(-passed * passed * 3.0), u = home.x / s.window.x;
            float3 middle = centers[min(int(home.w), int(f.words) - 1)].xyz;
            float3 goal = middle + (home.xyz - middle) * (1.0 + now * (0.03 + 0.05 * s.level + 0.06 * s.hit));
            // Голос проходит по буквам: частоты выдвигают их навстречу, форма звука качает строку.
            goal.z -= heard(s, history, home.x, 0.0) * s.deck * 0.60 + now * s.deck * (0.40 + 0.35 * s.level);
            goal.y += curve(wave, saturate(u + 0.5)) * s.deck * 0.16 + sin(home.x / (s.deck * 2.2) + s.time * 1.1) * s.deck * 0.045;
            // Рой: пока фраза собирается, каждая искра ещё вьётся вокруг своего места, как муха.
            float wild = exp(-max(f.age - 0.12, 0.0) / 0.13);
            goal += sin(s.time * (11.0 + luck.yzx * 15.0) + luck * 44.0) * s.deck * (0.5 + 1.7 * luck.y) * wild;
            float3 gap = goal - p;
            float far = saturate(length(gap) / (s.deck * 2.0)), pull = mix(420.0, 170.0, wild);
            v += (gap * pull - v * sqrt(pull) * 1.75) * s.dt;
            // Удар выбивает из слова искры, и они возвращаются.
            v += normalize(home.xyz - middle + (luck - 0.5) * 9.0) * s.hit * now * (luck.y * luck.y) * 2600.0 * s.dt;
            glow = mix(0.24, 0.46, smoothstep(0.2, 0.9, passed)) + 0.50 * now * (0.8 + 0.4 * s.level) + 0.35 * far;
        } else {
            float level = tide(s, history, p.x, p.z);
            if (p.y > level + 1.0) {
                // Распад: искры разлетаются от своего слова, повисают роем, потом оседают в воду. Часть летит мимо камеры.
                float since = max(loose, 0.0);
                float3 buzz = sin(s.time * (7.0 + luck.zxy * 12.0) + luck * 51.0);
                float3 burst = normalize(luck - 0.5 + float3(0, 0.12, -0.10)) * (0.25 + luck.y * luck.y * 1.6) * smoothstep(0.11, 0.0, since) * 4600.0;
                float3 sink = luck.z > 0.86 ? float3((luck.x - 0.5) * 500.0, 60.0, -1500.0) : float3(0, -900.0, 40.0);
                v += (burst + buzz * 760.0 + swirl(p, s.time) * 420.0 + sink * smoothstep(0.12, 0.75, since) - v * 3.0) * s.dt;
                glow = 0.07 + 0.42 * exp(-since * 2.4);
            } else {
                // На воде искры ждут следующей фразы и расплываются по местам.
                float2 rest = float2((luck.x - 0.5) * s.window.x * 1.25, (luck.y - 0.30) * s.away * 0.9);
                v.xz += ((rest - p.xz) * 2.2 - v.xz * 2.6) * s.dt;
                v.y = 0.0;
                p.y = level;
                glow = 0.10;
            }
            if (p.z < -s.away * 0.93) { p = float3((luck.x - 0.5) * s.window.x, -s.deck, luck.y * s.away * 0.4); v = 0.0; }
        }
        // Палец раздвигает искры.
        if (s.touch.z > 0.01) {
            float2 gap = seen(s, p).xy - s.touch.xy;
            float push = exp(-dot(gap, gap) / 1500.0) * s.touch.z;
            v += float3(gap.x, -gap.y, -30.0) * push * 420.0 * s.dt;
        }
        p += clamp(v, -2600.0, 2600.0) * s.dt;
        float heat = spark.place.w + (glow - spark.place.w) * (1.0 - exp(-s.dt * (glow > spark.place.w ? 26.0 : 6.0)));
        sparks[id] = { float4(p, heat), float4(v, 0) };
    }

    """

    private static let sparks = """

    struct Dot { float4 place [[position]]; float size [[point_size]]; float light; };

    /// Первый проход рисует сами искры, второй — их отражение в воде.
    vertex Dot seaSpark(uint id [[vertex_id]], uint copy [[instance_id]], constant Sea &s [[buffer(0)]],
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
        float3 at = seen(s, p);
        Dot out;
        out.place = onScreen(s, at.xy);
        float size = s.spark * clamp(at.z, 0.2, 7.0) * scale;
        out.size = max(size, 1.0);
        out.light = light * min(size, 1.0) * smoothstep(9.0, 4.0, at.z);
        if (out.light < 0.004) { out.place = float4(-9, -9, 0, 1); }
        return out;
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
