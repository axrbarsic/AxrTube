/// Кучевое облако из десятков тысяч букв. Место, свет и тень каждой буквы считаются один раз при запуске,
/// дальше буквы только плывут, вздуваются от голоса и вспыхивают от ударов.
enum CloudShader {
    static let source = FogShader.tools + shared + grow + sky + letters

    private static let shared = """

    struct Cloud {
        float4 colors[5];
        float4 bolt;
        float2 size;
        float time, drift, shift, level, energy, flash, presence;
    };
    struct Letter {
        float4 place;   // место и размер
        float4 face;    // куда смотрит поверхность и сколько на ней света
        float4 nature;  // случайное число, прозрачность, отрыв от облака, глубина тени
    };
    constant float3 sun = float3(-0.56, 0.70, -0.44);

    static float3 tone(constant Cloud &c, float amount) {
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return mix(c.colors[low].rgb, c.colors[low + 1].rgb, at - float(low));
    }
    /// Голос в этой точке облака: свежий в середине, прежний ближе к краям.
    static float heard(constant Cloud &c, constant float *voice, float2 at) {
        float away = length(at * float2(0.78, 1.0)) / 1.05;
        return value(voice, \(CloudState.slotCount), min(away, 0.98) + (1.0 - c.shift) / \(CloudState.slotCount).0);
    }
    struct Spot { float2 at; float depth; };
    /// Камера слегка ходит вокруг облака и подплывает, когда говорят.
    static Spot look(constant Cloud &c, float3 p) {
        float turn = 0.40 * sin(c.drift * 0.17), nod = 0.07 * sin(c.drift * 0.11 + 1.0);
        float3 q = float3(p.x * cos(turn) + p.z * sin(turn), p.y, p.z * cos(turn) - p.x * sin(turn));
        q.yz = float2(q.y * cos(nod) - q.z * sin(nod), q.z * cos(nod) + q.y * sin(nod));
        q.x += 0.07 * sin(c.drift * 0.13);
        float depth = q.z + 3.1 - 0.42 * c.energy;
        return { float2(q.x, q.y - 0.02) * 4.45 / depth, depth };
    }

    """

    private static let grow = """

    static float unit(thread uint &seed) {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5;
        return float(seed >> 8) / 16777216.0;
    }
    static float3 around(thread uint &seed) {
        float up = unit(seed) * 2.0 - 1.0, turn = unit(seed) * 6.2831853, flat = sqrt(max(0.0, 1.0 - up * up));
        return float3(cos(turn) * flat, up, sin(turn) * flat);
    }
    /// Сажает букву на поверхность облака и считает, сколько до неё доходит солнца.
    kernel void cloudGrow(device Letter *letters [[buffer(0)]], constant float4 *puffs [[buffer(1)]],
                          constant uint &count [[buffer(2)]], uint id [[thread_position_in_grid]]) {
        uint seed = (id + 1u) * 2654435761u ^ 0x9E3779B9u;
        for (int i = 0; i < 4; i++) { unit(seed); }
        float3 p = 0, face = float3(0, 1, 0);
        for (int attempt = 0; attempt < 40; attempt++) {
            float4 puff = puffs[min(uint(unit(seed) * float(count)), count - 1u)];
            // Большим шарам нужно больше букв, мелким меньше.
            if (unit(seed) > puff.w * puff.w * 14.0 + 0.06) { continue; }
            face = around(seed);
            p = puff.xyz + face * puff.w * (0.90 + 0.16 * unit(seed));
            bool isBuried = false;
            for (uint i = 0; i < count && !isBuried; i++) { isBuried = distance(p, puffs[i].xyz) < puffs[i].w * 0.88; }
            if (!isBuried) { break; }
        }
        // Снизу облако ровное.
        float bottom = -0.40 + 0.05 * sin(p.x * 7.0) + 0.05 * unit(seed) * unit(seed);
        if (p.y < bottom) { p.y = bottom + (p.y - bottom) * 0.22; face = normalize(face + float3(0, -0.8, 0)); }

        float shade = 0.0, near = 0.0;
        float3 outside = p + face * 0.05;
        for (uint i = 0; i < count; i++) {
            float4 puff = puffs[i];
            float3 to = puff.xyz - outside;
            float along = dot(to, sun), aside = dot(to, to) - along * along, wide = puff.w * puff.w;
            if (along > 0.0) { shade += exp(-aside / wide * 1.5) * puff.w * smoothstep(0.0, puff.w, along); }
            near += exp(-dot(to, to) / wide * 1.2);
        }
        float facing = clamp(dot(face, sun) * 0.62 + 0.38, 0.0, 1.0);
        float light = facing * exp(-shade * 0.95) + 0.15 * clamp(face.y * 0.5 + 0.5, 0.0, 1.0) * exp(-near * 0.12);

        float loose = 0.0, kind = unit(seed);
        if (kind > 0.80) { p += face * 0.07 * unit(seed) * unit(seed); }
        if (kind > 0.962) { p += face * (0.04 + 0.34 * unit(seed) * unit(seed)); loose = 1.0; light = max(light, 0.35); }
        float size = 0.021 + 0.019 * unit(seed) * unit(seed) + (unit(seed) > 0.985 ? 0.024 : 0.0);
        letters[id].place = float4(p, size * mix(1.0, 0.85, loose));
        letters[id].face = float4(face, light);
        letters[id].nature = float4(unit(seed), 0.55 + 0.45 * unit(seed), loose, exp(-near * 0.10));
    }

    """

    private static let sky = """

    struct Corner { float4 place [[position]]; float2 uv; };
    vertex Corner cloudCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1), float2(at.x, 1.0 - at.y) };
    }
    /// Тёмное небо с редкими звёздами и слабым заревом за облаком.
    fragment float4 cloudSky(Corner in [[stage_in]], constant Cloud &c [[buffer(0)]]) {
        float2 at = (in.uv - 0.5) * float2(c.size.x / c.size.y, 1.0);
        float glow = exp(-dot(at * float2(0.75, 1.7), at * float2(0.75, 1.7)) * 3.2);
        float3 color = tone(c, 0.015 + glow * (0.05 + 0.09 * c.energy + 0.05 * c.flash) + 0.03 * puffs(at * 2.0 + c.drift * 0.03, 3));
        float2 grid = at * 15.0 + float2(c.drift * 0.05, 0.0), cell = floor(grid);
        float star = hash(cell + 41.0);
        float2 to = fract(grid) - 0.5 - 0.7 * (float2(hash(cell + 5.0), hash(cell + 9.0)) - 0.5);
        float shine = step(0.80, star) * exp(-dot(to, to) * 420.0) * (0.35 + 0.35 * sin(c.time * (0.7 + star) + star * 90.0));
        color = mix(color, tone(c, 0.8), max(shine, 0.0) * 0.8);
        return float4(color + (hash(in.place.xy) - 0.5) * 0.008, 1);
    }

    /// Мягкое тело облака под буквами: без него сквозь них просвечивало бы небо.
    struct Haze { float4 place [[position]]; float size [[point_size]]; float light; float power; };
    vertex Haze cloudHaze(uint id [[vertex_id]], constant Cloud &c [[buffer(0)]], constant float *voice [[buffer(1)]],
                          constant float4 *balls [[buffer(2)]]) {
        float4 puff = balls[id];
        float sound = heard(c, voice, puff.xy);
        Spot spot = look(c, puff.xyz);
        Haze out;
        out.place = float4(spot.at.x * c.size.y / c.size.x, spot.at.y, 0, 1);
        out.size = min(puff.w * (2.9 + 0.7 * sound) * 4.45 / spot.depth * c.size.y * 0.5, 500.0);
        float3 bolt = puff.xyz - c.bolt.xyz;
        out.light = 0.17 + 0.17 * dot(normalize(puff.xyz + float3(0, 0.12, 0)), sun) + 0.20 * sound
            + 0.75 * c.flash * exp(-dot(bolt, bolt) * 9.0);
        out.power = 0.10 + 0.05 * c.energy;
        return out;
    }
    fragment float4 cloudHazeColor(Haze in [[stage_in]], float2 at [[point_coord]], constant Cloud &c [[buffer(0)]]) {
        float away = length(at - 0.5) * 2.0, soft = max(0.0, 1.0 - away * away);
        float power = soft * soft * in.power;
        return float4(tone(c, in.light) * power, power);
    }
    /// Сияние поверх букв: освещённые клубы светятся, в тени его нет.
    fragment float4 cloudGlow(Haze in [[stage_in]], float2 at [[point_coord]], constant Cloud &c [[buffer(0)]]) {
        float away = length(at - 0.5) * 2.0, soft = max(0.0, 1.0 - away * away);
        float power = soft * soft * soft * smoothstep(0.22, 0.75, in.light) * 0.085;
        return float4(tone(c, 0.45 + 0.5 * in.light) * power, power);
    }

    """

    private static let letters = """

    struct Mark {
        float4 place [[position]];
        float size [[point_size]];
        float4 ink [[flat]];
        float2 turn [[flat]];
        float2 cell [[flat]];
        float blur [[flat]];
    };
    vertex Mark cloudLetter(uint id [[vertex_id]], constant Cloud &c [[buffer(0)]], constant float *voice [[buffer(1)]],
                            constant Letter *letters [[buffer(2)]]) {
        Letter letter = letters[id];
        float3 p = letter.place.xyz, face = letter.face.xyz;
        float chance = letter.nature.x, loose = letter.nature.z;
        float sound = heard(c, voice, p.xy);
        // Клубы медленно перекатываются, соседние буквы движутся вместе.
        float3 roll = float3(sin(p.y * 6.0 + p.z * 4.0 + c.drift * 0.9), sin(p.x * 5.0 - p.z * 6.0 + c.drift * 0.7),
                             sin(p.x * 6.0 + p.y * 5.0 - c.drift * 0.8));
        float swell = 0.5 + 0.5 * sin(dot(p, float3(4.1, 5.3, 3.7)) - c.drift * 1.3);
        p += roll * 0.013 + face * (0.012 * swell + sound * (0.035 + 0.085 * swell));
        // Оторвавшиеся буквы улетают дальше, когда голос громче.
        float wander = chance * 61.0 + c.drift * (0.25 + 0.3 * fract(chance * 17.0));
        p += loose * (face * (0.05 + 0.20 * sound + 0.10 * c.flash) + 0.05 * float3(sin(wander), cos(wander * 0.8), sin(wander * 0.6)));

        Spot spot = look(c, p);
        float size = letter.place.w * (1.0 + 0.18 * sound) * 4.45 / spot.depth * c.size.y * 0.5;
        float3 bolt = p - c.bolt.xyz;
        float inner = c.flash * exp(-dot(bolt, bolt) * 11.0);
        float light = letter.face.w * (0.52 + 0.20 * c.energy + 0.75 * sound) + inner * (0.55 + 0.5 * letter.nature.w);
        light *= 0.86 + 0.28 * fract(chance * 37.0);
        Mark out;
        out.place = float4(spot.at.x * c.size.y / c.size.x, spot.at.y, 0, 1);
        out.size = max(size, 2.0);
        float power = letter.nature.y * mix(0.62, 0.9, clamp(light, 0.0, 1.0)) * mix(1.0, 0.45 + 0.55 * c.energy, loose);
        out.ink = float4(tone(c, 0.13 + 0.92 * light), power);
        float angle = (chance - 0.5) * 0.9 + 0.25 * sin(c.drift * 0.6 + chance * 40.0) + loose * sin(wander) * 0.5;
        out.turn = float2(cos(angle), sin(angle));
        float index = min(floor(fract(chance * 91.7) * 94.0), 93.0);
        out.cell = float2(fmod(index, 16.0), floor(index / 16.0));
        out.blur = max(0.0, log2(80.0 / out.size));
        return out;
    }
    fragment float4 cloudInk(Mark in [[stage_in]], float2 at [[point_coord]], texture2d<float> atlas [[texture(0)]]) {
        constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 q = (at - 0.5) * 1.25;
        q = float2(q.x * in.turn.x - q.y * in.turn.y, q.x * in.turn.y + q.y * in.turn.x);
        if (max(abs(q.x), abs(q.y)) > 0.48) { discard_fragment(); }
        float mark = atlas.sample(smooth, (in.cell + q + 0.5) / float2(16.0, 6.0), level(max(in.blur - 0.5, 0.0))).x;
        float power = min(mark * 1.25, 1.0) * in.ink.a;
        return float4(in.ink.rgb * power, power);
    }
    """
}
