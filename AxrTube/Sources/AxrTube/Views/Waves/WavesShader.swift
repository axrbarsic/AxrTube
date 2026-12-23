/// «Волны 3D»: полёт по ущелью, которое поднимает звук. Рельеф освещён сбоку, на склонах горят искры.
enum WavesShader {
    static let source = FogShader.tools + CanyonGround.source + sky + surface + sparks + finish

    /// Небо редкой сеткой: дымка плавная, чаще её считать незачем.
    private static let sky = """

    struct Air { float4 place [[position]]; float light; };
    /// Свет воздуха: у горизонта ярче всего, голос его раздувает.
    static float air(constant Flight &w, float side, float up) {
        return exp(-abs(up) * 2.6) * (0.13 + 0.46 * w.energy + 0.30 * w.flash) * (0.40 + 0.60 * exp(-side * side * 0.5));
    }
    vertex Air wavesSky(uint id [[vertex_id]], uint row [[instance_id]], constant Flight &w [[buffer(0)]]) {
        float wide = w.size.x / w.size.y;
        float2 p = float2((float(id / 2) / 40.0 * 2.8 - 1.4) * wide, mix(2.6, -1.8, (float(row) + float(id % 2)) / 24.0));
        float up = p.y + tan(w.pitch) * focal, side = p.x + tan(w.yaw) * focal;
        float cloud = puffs(float2(side * 0.9 + w.time * 0.02, up * 2.2), 4);
        float c = cos(w.roll), n = sin(w.roll);
        float2 at = float2(p.x * c - p.y * n, p.x * n + p.y * c);
        Air out;
        out.place = float4(at.x / wide, at.y, 1, 1);
        out.light = air(w, p.x, up) * (0.45 + 1.0 * cloud) + smoothstep(0.46, 0.85, cloud) * (0.05 + 0.14 * w.energy);
        return out;
    }
    fragment float4 wavesSkyColor(Air in [[stage_in]]) { return float4(in.light, 0, 0, 1); }

    """

    private static let surface = """

    struct Rock {
        float4 place [[position]];
        float3 at, normal;
        float tall, loud, away;
    };

    vertex Rock wavesRock(uint id [[vertex_id]], uint row [[instance_id]], constant Flight &w [[buffer(0)]], const device float4 *grid [[buffer(1)]]) {
        int x = int(id / 2), y = int(row) + int(id & 1);
        float4 here = grid[y * columns + x];
        float3 along = grid[y * columns + min(x + 1, columns - 1)].xyz - grid[y * columns + max(x - 1, 0)].xyz;
        float3 deep = grid[min(y + 1, rows - 1) * columns + x].xyz - grid[max(y - 1, 0) * columns + x].xyz;
        float c = cos(w.yaw), n = sin(w.yaw), up = here.y - w.eye.y;
        Rock out;
        out.at = float3(here.x, up, here.z);
        out.normal = normalize(cross(deep, along));
        out.loud = floor(here.w / 16.0 + 0.02) / 255.0 * 1.6;
        out.tall = here.w - floor(here.w / 16.0 + 0.02) * 16.0;
        out.away = length(here.xz);
        out.place = seen(w, here.x * c - here.z * n, up, here.z * c + here.x * n);
        return out;
    }

    fragment float4 wavesRockColor(Rock in [[stage_in]], constant Flight &w [[buffer(0)]]) {
        float2 ground = float2(w.eye.x + in.at.x, w.eye.z + in.at.z);
        // Мелкий камень есть только вблизи: вдали он рябил бы.
        float close = smoothstep(9.0, 2.0, in.away), closer = smoothstep(3.6, 0.8, in.away);
        float2 bump = float2(0.0);
        if (close > 0.0) { bump += rough(ground, 8.0).yz * 0.045 * close; }
        if (closer > 0.0) { bump += rough(ground, 32.0).yz * 0.010 * closer; }
        float3 normal = normalize(normalize(in.normal) - float3(bump.x, 0.0, bump.y));
        float3 view = -normalize(in.at);

        // Низкий свет сбоку: один склон горит, другой уходит в тень.
        float sun = max(dot(normal, normalize(float3(-0.80, 0.42, 0.30))), 0.0);
        float moon = max(dot(normal, normalize(float3(0.85, 0.40, -0.10))), 0.0);
        float rim = pow(1.0 - saturate(dot(normal, view)), 4.0);
        float steep = 1.0 - normal.y, top = smoothstep(0.3, 2.4, in.tall);
        float light = 0.015 + sun * (0.10 + 0.55 * sun) * (0.45 + 0.8 * top) + moon * moon * 0.20 + rim * (0.05 + 0.20 * w.energy);
        light += in.loud * (0.12 + 1.15 * top) * (0.30 + 0.80 * sun + 0.55 * moon + 0.5 * steep);
        // В ложбинах лежит светлая дымка и плывёт.
        float low = exp(-max(in.tall, 0.0) * 3.0);
        light += low * smoothstep(0.40, 0.75, puffs(ground * 0.7 + float2(w.time * 0.10, -w.time * 0.05), 3)) * (0.06 + 0.30 * w.energy);
        // Камень тёмный и зернистый: светятся гребни, звук и искры, а не вся поверхность.
        light = light * (0.22 + 0.95 * smoothstep(0.08, 0.75, light)) * (0.80 + 0.40 * mix(0.5, hash(floor(ground * 90.0)), closer));
        float haze = 1.0 - exp(-in.away * in.away * 0.0042);
        light = mix(light, 0.16 + 0.34 * w.energy + 0.2 * w.flash, haze * 0.80);
        return float4(light, 0, 0, 1) * smoothstep(reach * 0.98, reach * 0.55, in.away);
    }

    """

    private static let sparks = """

    struct Dot { float4 place [[position]]; float size [[point_size]]; float light; };

    /// Три независимых случайных числа на искру: с простым узором они ложились бы пятнами.
    static float3 scatter(uint id) {
        uint3 v = uint3(id, id * 7u + 13u, id * 31u + 101u) * 1664525u + 1013904223u;
        v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
        v ^= v >> 16u;
        v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
        return float3(v >> 8u) / 16777215.0;
    }

    /// Искры лежат на склонах и привязаны к местности. Четыре слоя: чем ближе, тем гуще.
    vertex Dot wavesSpark(uint id [[vertex_id]], constant Flight &w [[buffer(0)]], constant float *history [[buffer(1)]], constant float2 *path [[buffer(2)]]) {
        int layer = int(id & 3u);
        float tile = float(4 << layer);
        float3 luck = scatter(id);
        float2 to = float2((fract((luck.x * tile * 4.0 - w.eye.x) / (tile * 4.0) + 0.5) - 0.5) * tile * 4.0,
                           (fract((luck.y * tile - w.eye.z) / tile + 0.1) - 0.1) * tile);
        float c = cos(w.yaw), n = sin(w.yaw), side = to.x * c - to.y * n, ahead = to.y * c + to.x * n;
        Dot out;
        out.place = float4(-9, -9, 0, 1);
        out.size = 1.0;
        out.light = 0.0;
        if (ahead < 0.1 || abs(side) > ahead * w.size.x / w.size.y / focal * 1.4 + 0.6) { return out; }

        float away = length(to);
        Land at = land(w, history, path, w.eye.x + to.x, to.y, away);
        // Каждая шестая отрывается от склона и плывёт в воздухе, громкий звук бросает её выше.
        bool flies = luck.z < 0.17;
        float age = fract(luck.z * 41.0 + w.time * (0.10 + luck.x * 0.12)), lift = 0.012;
        if (flies) { lift += age * (0.5 + 0.9 * luck.y + 2.2 * at.loud); }
        float4 place = seen(w, side, at.height + lift - w.eye.y, ahead);
        if (place.w < 0.12) { return out; }
        float size = w.size.y * (flies ? 0.0068 : 0.0058) * (0.6 + 0.8 * luck.x) * focal / place.w;
        out.place = place;
        out.place.z -= 0.012 * place.w;
        out.size = clamp(size, 1.0, w.size.y * 0.030);
        float top = smoothstep(0.2, 2.2, at.tall), twinkle = 0.75 + 0.25 * sin(w.time * (1.0 + luck.x * 3.0) + luck.y * 40.0);
        float light = (0.42 + 0.75 * top + at.loud * (0.8 + 1.6 * top)) * twinkle;
        if (flies) { light = (0.16 + 0.5 * w.energy + at.loud) * smoothstep(0.0, 0.12, age) * smoothstep(1.0, 0.45, age); }
        // Слой проступает и гаснет плавно, а у самого глаза искра не слепит.
        out.light = light * min(size, 1.0) * smoothstep(tile * 0.9, tile * 0.6, away) * smoothstep(0.12, 0.5, place.w) * w.sparks;
        return out;
    }
    fragment float4 wavesDot(Dot in [[stage_in]], float2 at [[point_coord]]) {
        float2 to = at * 2.0 - 1.0;
        return float4(in.light * smoothstep(1.0, 0.25, dot(to, to)), 0, 0, 0);
    }

    """

    private static let finish = """

    struct Corner { float4 place [[position]]; };
    vertex Corner wavesCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }
    /// Свет переводится в оттенки темы, вокруг яркого остаётся сияние, зерно убирает полосы на плавных переходах.
    fragment float4 wavesTone(Corner in [[stage_in]], constant Flight &w [[buffer(0)]], texture2d<float> scene [[texture(0)]]) {
        constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 uv = in.place.xy / w.size;
        float light = scene.sample(soft, uv, level(0)).x;
        float halo = scene.sample(soft, uv, level(2.5)).x * 0.20 + scene.sample(soft, uv, level(4.0)).x * 0.20;
        float amount = 1.0 - exp(-(light + halo * (0.35 + 0.65 * w.level)) * 1.75);
        amount += (hash(in.place.xy + fract(w.time) * 61.0) - 0.5) * (0.010 + 0.020 * amount);
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return float4(mix(w.colors[low].rgb, w.colors[low + 1].rgb, at - float(low)), 1);
    }
    """
}
