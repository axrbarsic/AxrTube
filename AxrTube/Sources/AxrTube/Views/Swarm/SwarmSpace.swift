/// Формы «Импульса» во весь экран: бесформенные массы, волны, потоки и просто россыпь точек.
/// Вытянуты вдоль экрана и одинаково толсты в остальных направлениях, поэтому кувырок не оставляет пустых углов.
extension SwarmShapes {
    static let space = """

    constant float3 room = float3(3.5, 1.7, 1.7);

    /// Туманность: облако, которое само себя перемешивает, пока не распадётся на жгуты и пустоты.
    static float3 nebula(constant Figure &f, float4 u, float time) {
        float3 p = (float3(u.xyz) * 2.0 - 1.0) * 1.15, k = 1.3 + 2.2 * f.a.xyz;
        float t = time * 0.35 * f.pace;
        for (int i = 0; i < 4; i++) {
            float step = 1.0 + 0.8 * float(i);
            p += (0.34 / step) * sin(p.yzx * k * step + f.b.xyz * tau + t * float3(1.0, 1.4, 0.8) + float(i) * 1.7);
        }
        return p * room * 0.88;
    }
    /// Капля без формы: шар, который бугрится во все стороны и рвётся на куски.
    static float3 mass(constant Figure &f, float4 u, float time) {
        float3 d = ball(u.xy);
        float t = time * 0.8 * f.pace;
        float r = 0.62 + 0.42 * sin(dot(d, f.a.xyz * 7.0) + t) * sin(dot(d.zxy, f.b.xyz * 9.0) - t * 1.3 + f.c.x * tau)
            + 0.24 * sin(dot(d.yzx, f.c.xyz * 14.0) + t * 1.9);
        return d * r * (0.55 + 0.45 * pow(u.z, 0.3)) * room * float3(1.0, 0.95, 0.95);
    }
    /// Полотнища волн от края до края, одно над другим.
    static float3 sheets(constant Figure &f, float4 u, float time) {
        float layers = float(2 + f.folds % 4), id = floor(u.z * layers), t = time * f.pace;
        float2 at = float2(u.x, u.y) * 2.0 - 1.0;
        float wave = sin(at.x * (3.0 + 5.0 * f.a.x) + t * 1.6 + id * 2.1) * cos(at.y * (2.0 + 4.0 * f.a.y) - t + id);
        wave += 0.45 * sin(at.x * 11.0 * (0.5 + f.a.z) - at.y * 7.0 + t * 2.3);
        float up = (id + 0.5) / layers * 2.0 - 1.0;
        return float3(at.x * room.x, up * 1.35 + wave * (0.20 + 0.22 * f.b.x), at.y * room.z);
    }
    /// Струи, которые вьются через весь экран.
    static float3 streams(constant Figure &f, float4 u, float time) {
        float count = float(6 + f.folds * 3), id = floor(u.y * count), t = time * f.pace, x = u.x * 2.0 - 1.0;
        float4 k = fract(f.a + id * float4(0.618, 0.755, 0.570, 0.819));
        float2 at = (k.xy * 2.0 - 1.0) * 1.1;
        at += (0.25 + 0.45 * k.z) * float2(sin(x * (2.0 + 5.0 * k.w) + t * 1.7 + k.x * tau), cos(x * (2.0 + 4.0 * k.z) - t * 1.3 + k.y * tau));
        return float3(x * room.x, at.x, at.y) + ball(u.zw) * (0.015 + 0.11 * k.w * u.z);
    }
    /// Просто точки: ровная сетка в глубину, которую сминает звук.
    static float3 grid(constant Figure &f, float4 u, float time) {
        float3 n = float3(26.0, 13.0, 9.0) + floor(f.a.xyz * 8.0), p = (floor(float3(u.xyz) * n) + 0.5) / n * 2.0 - 1.0;
        float t = time * f.pace, far = length(p.xy * float2(1.8, 1.0));
        p.z += 0.30 * sin(far * (4.0 + 6.0 * f.b.x) - t * 2.4);
        p.y += 0.16 * sin(p.x * (3.0 + 5.0 * f.b.y) + t * 1.7);
        return p * room + ball(u.wx) * 0.008;
    }
    /// Россыпь: звёздное небо со сгустками.
    static float3 dust(constant Figure &f, float4 u, float time) {
        float3 p = float3(u.xyz) * 2.0 - 1.0;
        float id = floor(u.w * float(9 + f.turns * 4));
        float3 heart = fract(f.a.xyz + id * float3(0.618, 0.755, 0.570)) * 2.0 - 1.0;
        heart += 0.2 * sin(time * f.pace * float3(1.0, 1.3, 0.9) + id);
        return mix(p, heart + p * 0.16 * length(p), u.w * 7.0 - floor(u.w * 7.0) < 0.45 ? 1.0 : 0.0) * room;
    }
    /// Воронка, внутри которой летит камера.
    static float3 tunnel(constant Figure &f, float4 u, float time) {
        float deep = fract(u.x + time * 0.12 * abs(f.pace)), rings = float(10 + f.folds * 2);
        deep = mix(deep, (floor(deep * rings) + 0.5) / rings, f.a.x > 0.5 ? 0.85 : 0.0);
        float t = u.y * tau + deep * (2.0 + 6.0 * f.a.y) + time * 0.5 * f.pace;
        float r = 1.15 + (0.12 + 0.25 * f.a.z) * sin(float(f.folds) * t + deep * 9.0);
        return float3(r * cos(t) * 2.1, r * sin(t) * 1.1, 2.4 - deep * 7.0) + fuzz(u.zw, u.w, 0.03);
    }

    """
}
