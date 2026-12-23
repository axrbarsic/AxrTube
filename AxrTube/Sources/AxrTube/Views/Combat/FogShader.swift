/// Рисунок тумана для видеочипа. Собирается при первом показе: файл `.metal` потребовал бы
/// отдельного пакета инструментов на каждом компьютере, где собирают приложение.
enum FogShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Fog {
        float4 colors[5];
        float2 size;
        float time, energy, presence, sparks;
    };
    struct Corner { float4 place [[position]]; };

    vertex Corner fogCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }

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

    fragment float4 fogColor(Corner in [[stage_in]], constant Fog &fog [[buffer(0)]],
                             constant float *bars [[buffer(1)]], constant float *waves [[buffer(2)]]) {
        float2 uv = in.place.xy / fog.size;
        float aspect = fog.size.x / fog.size.y, y = uv.y * 2.0 - 1.0, time = fog.time;
        float2 p = float2(uv.x * aspect, uv.y);

        // Громкость вокруг этой точки, без ступенек.
        float loud = 0.0;
        for (int i = -2; i <= 2; i++) loud += value(bars, \(FogState.barCount), uv.x + float(i) * 0.022);
        loud /= 5.0;

        // Три слоя: дальний медленный и размытый, ближний быстрый и мелкий.
        float density = 0.0;
        for (int i = 0; i < 3; i++) {
            float layer = float(i);
            float2 q = p * (1.5 + layer * 1.25);
            q += float2(-time * (0.09 + layer * 0.11), sin(time * 0.17 + layer * 2.1) * 0.35);
            float2 swirl = float2(puffs(q + time * 0.06, 3), puffs(q + 5.2 - time * 0.05, 3));
            float cloud = puffs(q + swirl * (1.5 + fog.energy) + layer * 17.0, 3 + i);
            float reach = (0.20 + loud * (1.75 - layer * 0.25)) * (0.40 + 1.35 * cloud);
            float body = 1.0 - smoothstep(reach * 0.15, reach + 0.18, abs(y));
            density += body * smoothstep(0.28, 0.78, cloud) * (0.56 - layer * 0.08);
        }
        density *= (0.55 + 0.65 * fog.energy) * fog.presence;
        // Едва заметная дымка есть везде, даже в тишине.
        float haze = puffs(p * 1.1 + float2(time * 0.03, -time * 0.02), 4);
        density += 0.10 * smoothstep(0.3, 0.8, haze);

        // Луч и его тающий след.
        float light = 0.0, core = 0.0;
        for (int i = \(FogState.trailCount) - 1; i >= 0; i--) {
            float gap = away(waves + i * \(FogState.waveCount), uv, -y, aspect);
            float age = float(i) / float(\(FogState.trailCount));
            float strength = (1.0 - age) * (1.0 - age);
            light += exp(-gap * (10.0 - age * 4.5)) * strength * (i == 0 ? 0.34 : 0.10);
            if (i == 0) core = exp(-gap * gap * 1800.0);
        }
        // Неровная плотность: внутри тумана остаются прогалины и волокна.
        density *= 0.55 + 0.9 * puffs(p * 5.5 + float2(-time * 0.3, density * 1.6), 4);
        // Чем ярче, тем медленнее прибавляется свет: вместо белых пятен остаются полутона.
        float amount = 1.0 - exp(-(density * 0.72 + light * (0.30 + 0.75 * density) * fog.presence) * 1.05);
        amount += core * (0.34 + 0.55 * (1.0 - amount)) * fog.presence;

        // Редкие искры, только на громком звуке.
        float2 grid = p * 13.0 + float2(-time * 0.5, time * 0.22), cell = floor(grid);
        float seed = hash(cell);
        float2 spot = float2(hash(cell + 3.1), hash(cell + 7.7)) * 0.6 + 0.2;
        float blink = pow(max(0.0, sin(time * (1.5 + seed * 2.5) + seed * 40.0)), 8.0);
        amount += step(0.86, seed) * blink * exp(-length(fract(grid) - spot) * 26.0)
            * smoothstep(0.35, 0.8, loud) * smoothstep(0.12, 0.4, density) * fog.sparks * fog.presence;

        // Зерно заодно убирает полосы на плавных переходах.
        amount += (hash(in.place.xy + fract(time) * 61.0) - 0.5) * (0.012 + 0.05 * density);
        amount *= mix(0.62, 1.0, smoothstep(0.0, 0.1, uv.x) * smoothstep(0.0, 0.1, 1.0 - uv.x));
        return float4(shade(fog, amount), 1);
    }
    """
}
