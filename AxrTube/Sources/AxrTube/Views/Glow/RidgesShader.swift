/// «Хребты»: ближний хребет растёт вместе со словом, затем уходит в туман, а на его месте встаёт следующий.
enum RidgesShader {
    static let source = """

    fragment float4 glowColor(Corner in [[stage_in]], constant Glow &g [[buffer(0)]], constant float *voice [[buffer(1)]],
                              constant float *wave [[buffer(2)]], constant float *ridges [[buffer(3)]]) {
        float2 p = point(g, in.place);
        const int count = \(GlowState.ridgeCount);
        const float horizon = 0.10;
        float part = fract(g.born), number = floor(g.born), seen = 1.0, light = 0.0;
        for (int i = 0; i < count; i++) {
            float age = float(i) + part, far = age / float(count);
            float near = 1.0 / (1.0 + age * 0.42);
            // Новый хребет поднимается из-за нижнего края, а не возникает сразу.
            float base = horizon - 1.12 * near - 0.45 * (1.0 - smoothstep(0.0, 0.9, age)), x = p.x / (0.30 + 0.70 * near);
            float salt = fmod(number - float(i), 997.0) * 7.31;
            // Силуэт у каждого хребта свой, середина выше: там звучит голос.
            float rock = 0.62 * noise(float2(x * 1.9 + salt, salt)) + 0.26 * noise(float2(x * 5.1 - salt, 3.0)) + 0.12 * noise(float2(x * 13.0 + salt, 9.0));
            float middle = 0.42 + 0.58 * exp(-x * x * 0.45);
            float tall = 0.16 + ridges[i] * middle;
            // Только что родившийся ещё дрожит формой звука.
            float fresh = exp(-age * 0.9);
            float shape = curve(wave, clamp(p.x / (g.size.x / g.size.y) * 0.5 + 0.5, 0.0, 1.0)) * fresh * g.presence;
            float top = base + near * (tall * (rock * 2.7 - 0.25) + shape * 0.34 * middle);
            float under = top - p.y, sharp = mix(1.0, 0.35, far);
            float loud = 0.22 + 1.1 * ridges[i];
            // Последние хребты тают, первый проявляется плавно.
            float here = smoothstep(1.0, 0.70, far);
            float line = exp(-abs(under) * 130.0 * sharp) * 0.75 + exp(-abs(under) * 13.0) * 0.24;
            light += seen * line * loud * here * (0.45 + 0.55 * fresh + 0.3 * middle);
            // Склон: у гребня светлее, к подножию его затягивает туман.
            float body = smoothstep(-0.004, 0.004, under) * here;
            float mist = puffs(float2(p.x * 1.5 + g.drift * (0.25 + 0.3 * near) + salt * 0.1, p.y * 3.2 + salt), 3);
            float slope = 0.17 * exp(-under * 6.0 / max(near, 0.2)) * loud
                + smoothstep(0.30, 0.80, mist) * (0.13 + 0.42 * g.energy + 0.25 * ridges[i]) * smoothstep(0.02, 0.34 * near + 0.06, under);
            // Воздух над гребнем подсвечен: дальние хребты тонут в нём.
            light += seen * (1.0 - body) * here * 0.05 * loud * exp(under * 5.0 / max(near, 0.15));
            light += seen * body * slope;
            seen *= 1.0 - body * 0.90;
            if (seen < 0.01) { break; }
        }
        // Светило за горами: громкость раздувает его, удар вспыхивает.
        float2 to = p - float2(0.35 * sin(g.drift * 0.05), horizon + 0.22);
        float gap = length(to), orb = 0.42 + 0.05 * g.level;
        float cloud = puffs(p * 1.6 + float2(g.drift * 0.12, 0), 4);
        float sun = smoothstep(orb + 0.012, orb - 0.012, gap) * (0.42 + 0.55 * g.level + 0.4 * g.flash) * (0.40 + 0.85 * smoothstep(-0.30, 0.40, to.y));
        sun += exp(-max(gap - orb, 0.0) * 3.4) * (0.13 + 0.50 * heard(g, voice, max(gap - orb, 0.0) / 2.2) + 0.45 * g.flash);
        sun *= 0.55 + 0.75 * cloud;
        light += seen * (sun + smoothstep(0.5, 0.85, cloud) * (0.05 + 0.18 * g.energy) + stars(g, p, 9.0) * 0.4 * exp(-sun * 6.0));
        return finish(g, in.place.xy, light);
    }
    """
}
