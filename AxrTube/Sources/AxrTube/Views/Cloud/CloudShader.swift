/// Облако символов для видеочипа. Символы заполняют объём, облаком их делает объёмный шум:
/// где он слаб, символ не рисуется. Полёт бесконечный, прошедшие символы возвращаются вдали уже другими.
enum CloudShader {
    static let source = FogShader.tools + shared + sky + glyphs

    private static let shared = """

    struct Cloud {
        float4 colors[5];
        /// Удары: место от камеры и радиус волны; во втором списке сила.
        float4 blasts[\(CloudState.blastCount)];
        float4 powers;
        float2 size;
        float time, phase, lap, level, hit, hiss, flicker, presence, energy;
        int count;
    };
    constant float depth = \(CloudState.depth);
    /// Во сколько раз символ у зрителя крупнее, чем вдали.
    constant float lens = 1.25;

    static float3 tone(constant Cloud &c, float amount) {
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return mix(c.colors[low].rgb, c.colors[low + 1].rgb, at - float(low));
    }
    static float noise3(float3 p) {
        float layer = floor(p.z), f = p.z - layer;
        f = f * f * (3.0 - 2.0 * f);
        // Слои сдвинуты друг от друга на нецелое, иначе в глубину тянулись бы столбы.
        return mix(noise(p.xy + layer * float2(17.31, 9.17)), noise(p.xy + (layer + 1.0) * float2(17.31, 9.17)), f);
    }

    """

    private static let sky = """

    struct Corner { float4 place [[position]]; };
    vertex Corner cloudCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }
    fragment float4 cloudSky(Corner in [[stage_in]], constant Cloud &c [[buffer(0)]]) {
        float2 p = (in.place.xy * 2.0 - c.size) / c.size.y;
        // Дымка летит навстречу: три слоя растут и сменяют друг друга.
        float haze = 0.0;
        for (int i = 0; i < 3; i++) {
            float life = fract((c.lap + c.phase) * 2.0 + float(i) / 3.0);
            float2 at = p / (0.35 + 2.2 * life) + float2(float(i) * 7.3, c.time * 0.02);
            haze += puffs(at * 1.7, 4) * sin(life * 3.14159) * 0.66;
        }
        haze = smoothstep(0.32, 0.95, haze);
        float amount = 0.01 + haze * (0.06 + 0.13 * c.energy + 0.10 * c.level + 0.08 * c.hit) * c.presence;
        for (int i = 0; i < \(CloudState.blastCount); i++) {
            float z = max(c.blasts[i].z, 0.35);
            float2 gap = p - c.blasts[i].xy * lens / z;
            // Молния внутри облака: светится сам дым.
            amount += c.powers[i] * exp(-dot(gap, gap) * z * z * 0.9) * (0.05 + 0.30 * haze);
        }
        amount += (hash(in.place.xy + fract(c.time) * 61.0) - 0.5) * 0.012;
        return float4(tone(c, min(amount, 0.42)), 1);
    }

    """

    private static let glyphs = """

    struct Glyph {
        float4 place [[position]];
        float2 at;
        float2 cell [[flat]];
        float3 color [[flat]];
        float opacity [[flat]], blur [[flat]];
    };
    vertex Glyph cloudGlyph(uint corner [[vertex_id]], uint order [[instance_id]], constant Cloud &c [[buffer(0)]],
                            constant float *heard [[buffer(1)]], constant float *waves [[buffer(2)]]) {
        Glyph out;
        out.place = float4(2, 2, 0, 1);
        out.at = 0.0; out.cell = 0.0; out.color = 0.0; out.opacity = 0.0; out.blur = 0.0;

        // Дальние идут первыми, ближние ложатся поверх: порядок по кругу, сортировать нечего.
        int first = int(c.phase * float(c.count));
        int id = (first + c.count - int(order)) % c.count;
        float own = float(id) / float(c.count), ahead = own - c.phase;
        float lap = c.lap + (ahead < 0.0 ? 1.0 : 0.0);
        float z = (ahead < 0.0 ? ahead + 1.0 : ahead) * depth;
        float2 key = float2(float(id % 251) + lap * 3.7, float(id / 251) + lap * 1.3);
        float a = hash(key + 0.17), b = hash(key + 5.31), seed = hash(key + 9.73), grade = hash(key + 14.9);
        float aspect = c.size.x / c.size.y;
        float2 room = float2(1.25 * clamp(aspect, 0.6, 2.4), 1.25);
        float3 p = float3((float2(a, b) * 2.0 - 1.0) * room, z);

        // Каждое место помнит громкость, при которой родилось.
        int slot = int(own * \(CloudState.slotCount).0) % \(CloudState.slotCount);
        float sound = heard[slot] * (0.25 + 0.75 * min(1.0, c.energy * 1.8));
        float3 world = float3(p.xy, (lap + own) * depth);
        float mass = noise3(world * 1.15 + float3(0, 0, c.time * 0.03)) * 0.62 + noise3(world * 2.9 + 4.0) * 0.38;
        float rim = dot(p.xy / room, p.xy / room);
        float need = 0.70 - 0.30 * sound - 0.07 * c.level + 0.06 * rim;
        float cover = smoothstep(need - 0.04, need + 0.16, mass);
        // Одиночные символы висят и в тишине.
        cover = max(cover, step(0.965, grade) * 0.6);
        if (cover < 0.02 || z < 0.12) { return out; }

        // Волна звука колышет облако: у зрителя нынешняя, в глубине прежняя.
        int past = min(int(z * 1.1), \(FogState.trailCount - 1));
        float sway = curve(waves + past * \(FogState.waveCount), p.x / room.x * 0.5 + 0.5);
        p.y += sway * (0.42 - 0.05 * z);
        // Собственное течение, чтобы символы не висели решёткой.
        p.xy += 0.07 * float2(sin(world.z * 1.7 + p.y * 3.0 + c.time * 0.4), cos(world.z * 1.3 + p.x * 2.0 - c.time * 0.35));

        float glow = 0.0;
        for (int i = 0; i < \(CloudState.blastCount); i++) {
            float3 away = p - c.blasts[i].xyz;
            float far = length(away) + 1e-3, gap = (far - c.blasts[i].w) / 0.38;
            float ring = exp(-gap * gap) * c.powers[i];
            p += away / far * ring * 0.34;
            glow += ring + exp(-far * far * 1.6) * c.powers[i] * 0.6;
        }
        // Шипящие рассыпают символы мелкой дрожью.
        float beat = c.flicker * 7.0 + seed * 60.0;
        p += float3(sin(beat), cos(beat * 1.3), sin(beat * 0.7)) * c.hiss * 0.055;
        z = p.z;
        if (z < 0.12) { return out; }

        float body = (0.034 + 0.030 * seed + 0.12 * grade * grade * grade * grade * grade) * (0.85 + 0.45 * sound + 0.30 * glow);
        float span = body * lens / z;
        float2 seen = p.xy * lens / z;
        if (abs(seen.x) > aspect + span || abs(seen.y) > 1.0 + span) { return out; }

        float tilt = (seed - 0.5) * 0.9 + 0.35 * sin(c.time * 0.5 + seed * 40.0) + sway * 0.5;
        float2 turn = float2(cos(tilt), sin(tilt));
        const float2 corners[6] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, -1), float2(1, 1), float2(-1, 1) };
        float2 q = corners[corner];
        float2 spot = seen + float2(q.x * turn.x - q.y * turn.y, q.x * turn.y + q.y * turn.x) * span;
        out.place = float4(spot.x / aspect, -spot.y, 0, 1);
        out.at = q * 0.5 + 0.5;

        float pick = fract(seed * 7.13 + floor(c.flicker * (0.5 + seed) + seed * 9.0) * 0.61803);
        int glyph = min(int(pick * \(GlyphAtlas.count).0), \(GlyphAtlas.count - 1));
        out.cell = float2(glyph % \(GlyphAtlas.columns), glyph / \(GlyphAtlas.columns));

        // Резкость держится на середине: у самых глаз символы тают.
        float close = 1.0 - smoothstep(0.25, 1.1, z), far = smoothstep(2.2, depth, z);
        out.blur = close * 3.2 + far * 0.4;
        float sky = 0.5 - 0.5 * p.y;
        float light = 0.15 + 0.17 * sky * (0.4 + sound) + 0.26 * sound * mass * 1.6 + 0.22 * c.level * grade + 0.34 * glow - 0.17 * far + 0.10 * (1.0 - smoothstep(0.8, 2.6, z));
        light += step(0.93, seed) * (0.10 + 0.25 * c.level + 0.4 * c.hiss);
        out.color = tone(c, clamp(light, 0.10, 0.94));
        out.opacity = cover * (0.42 + 0.38 * sound + 0.25 * glow) * smoothstep(0.12, 0.55, z)
            * (1.0 - smoothstep(depth * 0.80, depth * 0.99, z)) * (1.0 - 0.62 * close) * (0.35 + 0.65 * c.presence);
        return out;
    }

    fragment float4 cloudInk(Glyph in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
        constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 grid = float2(\(GlyphAtlas.columns), \(GlyphAtlas.rows));
        float2 inside = clamp(in.at, 0.04, 0.96);
        float ink = atlas.sample(smooth, (in.cell + inside) / grid, bias(in.blur)).x;
        float2 q = in.at * 2.0 - 1.0;
        // Слабое сияние вокруг буквы связывает символы в облако.
        float mist = pow(max(0.0, 1.0 - dot(q, q)), 2.0) * 0.10;
        float alpha = min(1.0, (ink + mist) * in.opacity);
        return float4(in.color * alpha, alpha);
    }
    """
}
