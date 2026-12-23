/// Общее для живых картинок на основе тумана. Каждая картинка — одна функция, остальное у них одинаковое.
enum GlowShader {
    static func source(_ picture: GlowPicture) -> String {
        let own = switch picture {
        case .eclipse: EclipseShader.source
        case .aurora: AuroraShader.source
        case .ridges: RidgesShader.source
        }
        return FogShader.tools + shared + own
    }

    private static let shared = """

    struct Glow {
        float4 colors[5];
        float2 size;
        float time, level, presence, shift, energy, flash, strike, drift, born;
    };
    struct Corner { float4 place [[position]]; };
    vertex Corner glowCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }
    static float3 tone(constant Glow &g, float amount) {
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return mix(g.colors[low].rgb, g.colors[low + 1].rgb, at - float(low));
    }
    /// Точка экрана: по высоте от -1 до 1, середина в нуле, верх положительный.
    static float2 point(constant Glow &g, float4 place) {
        return (place.xy / g.size * 2.0 - 1.0) * float2(g.size.x / g.size.y, -1.0);
    }
    /// Громкость `age` назад, где 1 — самое давнее, что помнит картинка.
    static float heard(constant Glow &g, constant float *voice, float age) {
        return value(voice, \(GlowState.slotCount), min(age, 0.985) + (1.0 - g.shift) / \(GlowState.slotCount).0);
    }
    /// Свет складывается мягко, поэтому вместо белых пятен остаются полутона. Зерно убирает полосы.
    static float4 finish(constant Glow &g, float2 place, float light) {
        float amount = 1.0 - exp(-max(light, 0.0) * 1.15);
        amount += (hash(place + fract(g.time) * 61.0) - 0.5) * (0.010 + 0.022 * amount);
        return float4(tone(g, amount), 1);
    }
    static float stars(constant Glow &g, float2 p, float density) {
        float2 grid = p * density, cell = floor(grid);
        float seed = hash(cell + 41.0);
        float2 to = fract(grid) - 0.5 - 0.7 * (float2(hash(cell + 5.0), hash(cell + 9.0)) - 0.5);
        return step(0.82, seed) * exp(-dot(to, to) * 520.0) * (0.55 + 0.45 * sin(g.time * (0.6 + seed) + seed * 90.0));
    }

    """
}
