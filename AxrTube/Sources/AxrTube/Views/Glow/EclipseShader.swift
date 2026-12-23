/// «Затмение»: чёрный диск, вокруг него корона. Голос расходится от диска кольцами света, форма звука дрожит на его краю.
enum EclipseShader {
    static let source = """

    fragment float4 glowColor(Corner in [[stage_in]], constant Glow &g [[buffer(0)]], constant float *voice [[buffer(1)]],
                              constant float *wave [[buffer(2)]], constant float *ridges [[buffer(3)]]) {
        float2 p = point(g, in.place);
        float disc = 0.50 + 0.035 * g.level, r = length(p), out = r - disc;
        // Обе половины круга одинаковы: шва на стыке нет, а корона похожа на крылья.
        float turn = abs(atan2(p.x, p.y)) / 3.14159265;
        float shape = curve(wave, turn) * g.presence;
        float rim = out - shape * 0.13;

        // Лучи короны: шум, вытянутый от диска наружу. По бокам они длиннее, как у настоящей.
        float2 way = p / max(r, 0.001);
        float side = 0.45 + 0.55 * way.x * way.x;
        float wisp = puffs(p * 1.7 - way * g.drift * 0.55, 4) - 0.5;
        float2 bent = normalize(way + float2(-way.y, way.x) * wisp * (0.25 + 0.45 * min(max(out, 0.0), 0.9)));
        float rays = puffs(bent * 5.0 + r * 0.35 - g.drift * 0.16, 4);
        // Тонкие волокна видны только у диска: дальше они сливаются в дымку.
        float fine = mix(noise(bent * 34.0 + r * 1.1 - g.drift * 0.4), 0.5, smoothstep(0.35, 1.3, out));
        float streak = pow(clamp(rays * 1.25, 0.0, 1.0), 2.4) * (0.65 + 0.7 * fine);

        float sound = heard(g, voice, max(out + wisp * 0.9 * smoothstep(0.0, 0.8, out), 0.0) / 2.1);
        float reach = (0.20 + 0.42 * g.energy + 0.55 * sound) * side;
        float corona = exp(-max(out, 0.0) / max(reach, 0.05)) * smoothstep(2.1, 0.5, out) * (0.30 + 2.5 * streak) * (0.32 + 1.1 * sound + 0.35 * g.energy);
        float smoke = puffs(p * 1.5 - way * g.drift * 0.35 + wisp * 0.8, 4);
        corona += smoothstep(0.42, 0.85, smoke) * exp(-max(out, 0.0) * 0.9) * (0.10 + 0.55 * sound);

        // Край диска: тонкая нить с формой звука и мягкий ореол вокруг неё.
        float edge = exp(-abs(rim) * 95.0) * (0.7 + 1.0 * g.level) + exp(-abs(rim) * 16.0) * (0.22 + 0.7 * g.level);
        float open = smoothstep(-0.012, 0.012, out);
        float light = corona * open + edge * mix(0.55, 1.0, open);
        // Внутри диска почти темно: только слабая дымка у края.
        light += (1.0 - open) * 0.10 * exp(out * 7.0) * (0.5 + g.level);

        // «Бриллиантовое кольцо»: удар прорывается из-за края в новом месте.
        float at = g.strike * 2.4;
        float2 bead = float2(sin(at), cos(at)) * disc, to = p - bead;
        float gap = length(to);
        light += g.flash * (1.5 * exp(-gap * gap * 260.0) + 0.75 * exp(-gap * 6.5) + 0.5 * exp(-abs(to.y) * 55.0) * exp(-abs(to.x) * 1.7));

        light += stars(g, p + g.drift * 0.01, 9.0) * smoothstep(0.25, 0.9, out) * 0.5 * exp(-corona * 5.0);
        return finish(g, in.place.xy, light);
    }
    """
}
