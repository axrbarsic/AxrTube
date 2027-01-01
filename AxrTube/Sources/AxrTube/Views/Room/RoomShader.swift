/// Комната из знаков: каждый знак стоит на своей глубине, по поверхностям стекает дождь, звук пускает по ним волны.
enum RoomShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Room {
        float4 colors[5];
        float2 size;
        float2 turn;
        float cameraAspect;
        float time, level, hit, sweep;
        float ready;
        float fresh;
        uint columns, rows;
    };

    struct Glyph {
        float4 position [[position]];
        float2 ink;
        float3 color;
    };

    static float noise(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

    /// Какую точку камеры видно в этом месте экрана. Края чуть обрезаны: при повороте за ними ничего нет.
    static float2 look(float2 place, float screen, float camera) {
        float2 p = (place - 0.5) * 0.9;
        if (screen < camera) p.x *= screen / camera; else p.y *= camera / screen;
        return p + 0.5;
    }

    static float3 ramp(constant Room &s, float v) {
        float at = clamp(v, 0.0, 1.0) * 4.0;
        int i = min(int(at), 3);
        return mix(s.colors[i].rgb, s.colors[i + 1].rgb, at - float(i));
    }

    vertex Glyph roomGlyph(uint corner [[vertex_id]], uint number [[instance_id]], constant Room &s [[buffer(0)]],
                           texture2d<float> picture [[texture(0)]], texture2d<float> before [[texture(1)]],
                           texture2d<float> after [[texture(2)]]) {
        constexpr sampler soft(filter::linear, address::clamp_to_edge);
        float2 cell = float2(number % s.columns, number / s.columns);
        // Знаков чуть больше, чем помещается: поворот не открывает пустых краёв.
        float2 place = ((cell + 0.5) / float2(s.columns, s.rows) - 0.5) * 1.1 + 0.5;
        float screen = s.size.x / s.size.y;
        float2 eye = look(place, screen, s.cameraAspect);
        float3 gray = float3(0.3, 0.59, 0.11);
        float2 gap = float2(0.8 / float(s.columns), 0.8 / float(s.rows));
        float light = dot(picture.sample(soft, eye, level(0)).rgb, gray);
        float right = dot(picture.sample(soft, eye + float2(gap.x, 0), level(0)).rgb, gray);
        float below = dot(picture.sample(soft, eye + float2(0, gap.y), level(0)).rgb, gray);
        float line = smoothstep(0.03, 0.25, abs(light - right) + abs(light - below));
        // Пока глубины нет, рельеф даёт сама яркость.
        float deep = mix(before.sample(soft, eye, level(0)).r, after.sample(soft, eye, level(0)).r, s.fresh);
        float near = mix(light * 0.35 + 0.3, deep, s.ready);

        float ring = exp(-pow((near - (1.15 - s.sweep * 1.4)) * 11.0, 2.0)) * step(0.001, s.sweep) * (1.0 - s.sweep * 0.5);
        float breath = sin(near * 20.0 + s.time * 5.0 + place.y * 4.0) * s.level * 0.05;
        float lift = clamp(near, 0.0, 1.0) + breath + ring * 0.10 + s.hit * near * 0.06;

        float away = mix(3.3, 1.15, lift);
        float3 p = float3((place - 0.5) * 2.0 * float2(screen, -1.0) * away, away);
        p.z -= 2.0;
        float2 c = cos(s.turn), n = sin(s.turn);
        p = float3(p.x * c.x + p.z * n.x, p.y, -p.x * n.x + p.z * c.x);
        p = float3(p.x, p.y * c.y - p.z * n.y, p.y * n.y + p.z * c.y);
        p.z = max(p.z + 2.0, 0.2);
        float2 at = float2(p.x / (p.z * screen), p.y / p.z);

        // Дождь: у каждого столбца свои капли.
        float seed = noise(float2(cell.x, 3.0));
        float fall = s.time * (0.10 + 0.16 * seed + 0.06 * s.level);
        float head = fract(fall + seed * 7.0 - place.y * 0.8);
        float second = fract(fall * 0.7 + noise(float2(cell.x, 9.0)) * 5.0 - place.y * 1.3);
        float trail = exp(-head * 7.0) + 0.6 * exp(-second * 9.0);
        float tip = smoothstep(0.018, 0.0, head);

        float shine = smoothstep(0.02, 0.85, light) * 0.72 + line * 0.5 + 0.09;
        shine *= 0.72 + 0.8 * trail + 0.35 * s.level;
        shine = shine * mix(0.5, 1.25, clamp(near, 0.0, 1.0)) + ring * 0.6;

        float change = floor(s.time * (1.5 + 5.0 * noise(cell)) + noise(cell.yx) * 9.0);
        float sign = floor(noise(cell + change * 0.37) * 64.0);
        float2 q = float2(corner & 1, corner >> 1);
        float2 half_ = float2(1.25 / float(s.columns), 1.25 / float(s.rows)) * mix(0.85, 1.35, clamp(near, 0.0, 1.0)) * (away / p.z);

        Glyph out;
        out.position = float4(at + (q * 2.0 - 1.0) * half_ * float2(1, -1), 0, 1);
        out.ink = (float2(fmod(sign, 8.0), floor(sign / 8.0)) + q) / 8.0;
        out.color = max(ramp(s, 0.12 + 0.72 * (1.0 - exp(-shine * 1.25)) + tip * (0.15 + 0.5 * near)) - s.colors[0].rgb, 0.0) * smoothstep(0.03, 0.16, shine);
        return out;
    }

    fragment float4 roomInk(Glyph in [[stage_in]], texture2d<float> glyphs [[texture(0)]]) {
        constexpr sampler soft(filter::linear, mip_filter::linear);
        float ink = glyphs.sample(soft, in.ink).r;
        return float4(in.color * min(ink * 1.25, 1.0), 0);
    }
    """
}
