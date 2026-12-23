/// «Сияние»: занавеси света над тёмной водой. Слова поднимают складки от середины к краям, вода дрожит формой звука.
enum AuroraShader {
    static let source = """

    /// Одна занавесь: яркий нижний край, от него вверх тянутся лучи.
    static float curtain(constant Glow &g, constant float *voice, float2 p, float number) {
        float deep = number / 3.0, slow = g.drift * (0.16 - 0.03 * number), salt = number * 13.7;
        float sound = heard(g, voice, min(abs(p.x - 0.5 * (number - 1.0)) / 2.9, 1.0));
        // Складки: край занавеси изогнут, и лучи следуют его изгибу.
        float fold = noise(float2(p.x * 0.75 + slow + salt, slow * 0.7)) - 0.5;
        float ripple = noise(float2(p.x * 2.6 - slow * 1.8 + salt, slow * 1.3 + 4.0)) - 0.5;
        float edge = -0.20 + 0.20 * number + fold * 0.75 + ripple * 0.20 - 0.10 * sound;
        float up = p.y - edge;
        float along = p.x + fold * 1.5 + ripple * 0.5 + up * 0.10 * (fold + 0.2);
        float rays = 0.55 * noise(float2(along * 9.0 + salt, slow * 2.2)) + 0.30 * noise(float2(along * 27.0 - slow * 2.0, salt + slow))
            + 0.15 * noise(float2(along * 70.0, salt + slow * 3.0));
        rays = pow(rays * 1.35, 2.6);
        float tall = 0.16 + 0.34 * g.energy + 0.75 * sound * (0.5 + rays);
        float body = smoothstep(-0.055, 0.03, up) * exp(-max(up, 0.0) / max(tall, 0.05));
        float hem = exp(-abs(up - 0.012) * 30.0) * 0.5;
        float veil = exp(-up * up * 5.0) * 0.10;
        float band = 0.35 + 0.65 * smoothstep(0.25, 0.65, noise(float2(p.x * 0.6 - slow * 0.8 + salt * 3.0, slow * 0.5)));
        return ((body * (0.16 + 1.7 * rays) + hem * (0.25 + rays)) * (0.28 + 0.30 * g.energy + 1.35 * sound) + veil * (0.4 + sound)) * band * (1.0 - 0.22 * deep);
    }
    static float heaven(constant Glow &g, constant float *voice, float2 p) {
        float light = 0.0;
        for (int i = 0; i < 3; i++) { light += curtain(g, voice, p, float(i)); }
        float2 spot = float2(sin(g.strike * 2.4) * 1.7, 0.25);
        return light * (1.0 + 1.1 * g.flash * exp(-length((p - spot) * float2(0.8, 0.5)) * 1.6));
    }

    fragment float4 glowColor(Corner in [[stage_in]], constant Glow &g [[buffer(0)]], constant float *voice [[buffer(1)]],
                              constant float *wave [[buffer(2)]], constant float *ridges [[buffer(3)]]) {
        float2 p = point(g, in.place);
        const float shore = -0.52;
        float light;
        // Дальние холмы между небом и водой.
        float hills = shore + 0.05 + 0.13 * puffs(float2(p.x * 1.1 + 7.0, 2.0), 4) * smoothstep(0.1, 1.6, abs(p.x) + 0.35);
        if (p.y > shore) {
            float sky = heaven(g, voice, p);
            light = sky + stars(g, p, 10.0) * 0.55 * exp(-sky * 5.0) + 0.05 * smoothstep(0.35, 0.8, puffs(p * 1.3 + g.drift * 0.05, 3));
            light = mix(light, 0.03 + 0.10 * exp(-(hills - p.y) * 30.0) * (0.3 + g.energy), smoothstep(0.008, -0.008, p.y - hills));
        } else {
            float down = shore - p.y, far = down / 0.48;
            // Рябь мельче у горизонта и крупнее у берега.
            float chop = noise(float2(p.x * (7.0 - 3.0 * far), 26.0 * log(down + 0.06) + g.time * 0.9)) - 0.5;
            float shape = curve(wave, clamp(p.x / (g.size.x / g.size.y) * 0.5 + 0.5, 0.0, 1.0)) * g.presence;
            float2 mirror = float2(p.x + chop * (0.05 + 0.26 * far), shore + 0.10 + down * 1.9 + chop * 0.24 * far + shape * 0.30 * far);
            float sky = heaven(g, voice, mirror);
            light = sky * (0.62 - 0.30 * far) * (0.70 + 0.9 * chop) + 0.02;
            // Блики по гребням ряби.
            light += pow(clamp(chop * 2.0, 0.0, 1.0), 3.0) * (0.12 + 0.9 * g.level) * exp(-abs(p.x) * 0.7);
            light += exp(-down * 60.0) * (0.10 + 0.25 * g.energy);
        }
        return finish(g, in.place.xy, light);
    }
    """
}
