/// Рисунок тумана для видеочипа. Собирается при первом показе: файл `.metal` потребовал бы
/// отдельного пакета инструментов на каждом компьютере, где собирают приложение.
enum FogShader {
    static let source = tools + FogAirShader.source + picture

    /// Общее для движения и рисунка.
    private static let tools = """
    #include <metal_stdlib>
    using namespace metal;

    static float hash(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }
    static float noise(float2 p) {
        float2 cell = floor(p), f = fract(p);
        f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        return mix(mix(hash(cell), hash(cell + float2(1, 0)), f.x),
                   mix(hash(cell + float2(0, 1)), hash(cell + 1.0), f.x), f.y);
    }
    /// Клубы: крупный шум, поверх которого лежит всё более мелкий.
    static float puffs(float2 p, int depth) {
        float sum = 0.0, weight = 0.5;
        const float2x2 turn = float2x2(0.8, 0.6, -0.6, 0.8);
        for (int i = 0; i < depth; i++) {
            sum += weight * noise(p);
            p = turn * p * 2.03 + 11.7;
            weight *= 0.5;
        }
        return sum / (1.0 - weight * 2.0);
    }
    static float value(constant float *list, int count, float x) {
        float at = clamp(x, 0.0, 1.0) * float(count - 1);
        int low = min(int(at), count - 2);
        return mix(list[low], list[low + 1], smoothstep(0.0, 1.0, at - float(low)));
    }
    /// Луч без изломов: кривая проходит через все точки и гладко их соединяет.
    static float curve(constant float *list, float x) {
        const int count = \(FogState.waveCount);
        float at = clamp(x, 0.0, 1.0) * float(count - 1);
        int low = min(int(at), count - 2);
        float t = at - float(low);
        float a = list[max(low - 1, 0)], b = list[low], c = list[low + 1], d = list[min(low + 2, count - 1)];
        return b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)));
    }

    """

    private static let picture = """

    struct Fog {
        float4 colors[5];
        float2 size;
        float time, level, hit, presence, sparks;
    };
    struct Corner { float4 place [[position]]; };

    vertex Corner fogCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }

    /// Расстояние до луча с учётом его соседних точек, поэтому крутые места светят ровно.
    static float away(constant float *list, float2 uv, float y, float aspect) {
        float nearest = 1e3;
        float2 before = float2(-0.05 * aspect * 2.0, curve(list, uv.x - 0.05) * 0.82 - y);
        for (int i = -4; i <= 5; i++) {
            float shift = float(i) * 0.01;
            float2 after = float2(shift * aspect * 2.0, curve(list, uv.x + shift) * 0.82 - y);
            float2 along = after - before;
            float t = clamp(-dot(before, along) / max(dot(along, along), 1e-6), 0.0, 1.0);
            nearest = min(nearest, length(before + along * t));
            before = after;
        }
        return nearest;
    }
    static float3 shade(constant Fog &fog, float amount) {
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return mix(fog.colors[low].rgb, fog.colors[low + 1].rgb, at - float(low));
    }

    fragment float4 fogColor(Corner in [[stage_in]], constant Fog &fog [[buffer(0)]], constant float *waves [[buffer(1)]],
                             texture2d<float> smoke [[texture(0)]], texture2d<float> air [[texture(1)]]) {
        float2 uv = in.place.xy / fog.size;
        float aspect = fog.size.x / fog.size.y, y = uv.y * 2.0 - 1.0, time = fog.time;
        float2 p = float2(uv.x * aspect, uv.y);

        // Мелкие волокна мельче сетки: их рисует шум, сдвинутый тем же воздухом.
        float2 flow = air.sample(soft, uv).xy;
        float threads = puffs(p * 6.0 - flow * 0.55 + float2(time * 0.12, 0), 4);
        float2 bend = (float2(noise(p * 9.0 + time * 0.2), noise(p * 9.0 + 31.0 - time * 0.2)) - 0.5) * 0.03;
        float2 cloud = smoke.sample(soft, uv + bend).xy;
        // Дальний слой: тот же дым, но размытый и темнее. Он даёт глубину.
        float back = 0.0;
        for (int i = 0; i < 6; i++) {
            float turn = float(i) * 1.047;
            back += smoke.sample(soft, uv + float2(cos(turn) / aspect, sin(turn)) * 0.11).x;
        }
        float density = cloud.x * (0.35 + 1.15 * threads) + back / 6.0 * 0.35;
        // Едва заметная дымка есть везде, даже в тишине.
        density += 0.09 * smoothstep(0.3, 0.8, puffs(p * 1.1 + float2(time * 0.03, -time * 0.02), 3));

        // Луч и его тающий след.
        float light = 0.0, core = 0.0;
        for (int i = 0; i < \(FogState.trailCount); i++) {
            float gap = away(waves + i * \(FogState.waveCount), uv, -y, aspect);
            float age = float(i) / float(\(FogState.trailCount));
            light += exp(-gap * (10.0 - age * 4.5)) * (1.0 - age) * (1.0 - age) * (i == 0 ? 0.34 : 0.10);
            if (i == 0) core = exp(-gap * gap * 1800.0);
        }
        light *= 1.0 + fog.hit * 0.8;

        // Чем ярче, тем медленнее прибавляется свет: вместо белых пятен остаются полутона.
        float amount = 1.0 - exp(-(density * 0.75 + cloud.y * 0.22 + light * (0.26 + 0.6 * density) * fog.presence) * 1.05);
        amount += core * (0.34 + 0.55 * (1.0 - amount)) * fog.presence;

        // Редкие искры летят вместе с дымом и вспыхивают на ударах.
        float2 grid = p * 13.0 - flow * 0.9 + float2(-time * 0.5, time * 0.22), cell = floor(grid);
        float seed = hash(cell);
        float2 spot = float2(hash(cell + 3.1), hash(cell + 7.7)) * 0.6 + 0.2;
        float blink = pow(max(0.0, sin(time * (1.5 + seed * 2.5) + seed * 40.0)), 8.0);
        amount += step(0.86, seed) * blink * exp(-length(fract(grid) - spot) * 26.0)
            * smoothstep(0.1, 0.5, cloud.x) * min(1.0, fog.level * 0.6 + fog.hit) * fog.sparks * fog.presence;

        // Зерно заодно убирает полосы на плавных переходах.
        amount += (hash(in.place.xy + fract(time) * 61.0) - 0.5) * (0.012 + 0.04 * min(density, 1.0));
        amount *= mix(0.62, 1.0, smoothstep(0.0, 0.1, uv.x) * smoothstep(0.0, 0.1, 1.0 - uv.x));
        return float4(shade(fog, amount), 1);
    }
    """
}
