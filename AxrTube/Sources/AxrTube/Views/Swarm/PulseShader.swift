/// «Импульс»: частицы долетают до места за доли секунды и никогда не проскакивают мимо, а быстрая тянется
/// чертой вдоль своего пути. Так глаз видит настоящее движение, а не прыжки точек.
enum PulseShader {
    static let source = SwarmShader.source + """

    kernel void pulseFly(uint id [[thread_position_in_grid]], constant Swarm &w [[buffer(0)]], constant Figure *figures [[buffer(1)]],
                         constant float *bands [[buffer(2)]], device Mote *motes [[buffer(3)]],
                         device float4 *places [[buffer(4)]]) {
        float4 u = fate(id), v = fate(id + 7000003u);
        Mote m = motes[id];
        if (w.isNew) { m.at = float4(ball(v.xy) * (0.3 + 1.6 * v.z), 0); m.speed = float4(0); }
        places[id] = m.at;
        float dt = w.dt;
        float3 p = m.at.xyz, s = m.speed.xyz, blow = wind(p, w.time);

        float since = w.age - mix(v.x, u.x, w.order) * w.spread;
        bool moved = since >= 0.0, side = v.y < (moved ? w.share : w.shareBefore);
        constant Figure &f = figures[(moved ? 0 : 2) + (side ? 1 : 0)];
        float beat = w.shock * exp(-w.sinceShock * 7.0);
        float3 goal = shape(f, u, w.time, w.voice, beat);
        float loud = value(bands, 24, abs(fract(u.x * float(f.folds) + 0.25) * 2.0 - 1.0));
        float far = length(goal);
        float3 out = goal / max(far, 0.12);
        goal *= 1.0 + w.swell * (loud * (0.25 + 0.75 * v.z) + 0.3 * w.voice) * (side ? 0.6 : 1.0) - 0.08 * w.swell;
        // Удар проходит по фигуре изнутри наружу гребнем.
        float front = (far - w.sinceShock * 5.0) / 0.20, crest = exp(-front * front) * w.shock * exp(-w.sinceShock * 2.2);
        goal += out * crest * (0.16 + 0.30 * v.w * v.w);
        // Редкие искры вылетают на громких полосах звука.
        goal += out * loud * smoothstep(0.90, 1.0, v.w) * 0.55 + blow * (0.004 + 0.022 * w.energy * v.w * v.w);

        // Летит по дуге: вокруг чего, решает выступление, у каждой частицы изгиб чуть свой.
        float3 axis = normalize(float3(sin(float(w.style) * 2.4), cos(float(w.style) * 1.7), 0.6) + 0.35 * (v.xyz - 0.5));
        goal += cross(axis, goal - p) * w.damping * (0.6 + 0.8 * v.z) * (w.style & 1 ? 1.0 : -1.0);
        // Разгон тоже плавный: быстрота нарастает за первые сотые секунды.
        float haste = w.stiffness * (0.75 + 0.5 * v.z) * (moved ? 0.35 + 0.65 * smoothstep(0.0, 0.03, since) : 1.0) * (0.12 + 0.88 * w.presence);
        // Точное решение для пружины без отскока: одинаково плавно при любой частоте кадров.
        float3 gap = p - goal, n = s + haste * gap;
        float fade = exp(-haste * dt);
        p = goal + (gap + n * dt) * fade;
        s = (s - haste * n * dt) * fade;

        float fast = length(s);
        float heat = 0.34 + 1.35 * loud + min(fast * 0.012, 0.35) + 1.6 * crest + 0.2 * w.flash;
        m.at = float4(p, m.at.w + (heat - m.at.w) * min(dt * 24.0, 1.0));
        m.speed = float4(s, 0);
        motes[id] = m;
    }

    struct Dash { float4 place [[position]]; float2 at; float along, wide, light; };

    static float4 pulseCast(float3 p, constant float4 *turn, constant Swarm &w) {
        p = turn[0].xyz * p.x + turn[1].xyz * p.y + turn[2].xyz * p.z;
        float away = w.distance - p.z;
        return float4(p.x * 3.15 * w.size.y / w.size.x, p.y * 3.15, p.z, away);
    }
    vertex Dash pulseDash(uint corner [[vertex_id]], uint id [[instance_id]], constant Swarm &w [[buffer(0)]], const device Mote *motes [[buffer(1)]],
                          const device float4 *places [[buffer(2)]]) {
        float4 u = fate(id + 90001u);
        // Черта идёт ровно от места в прошлом кадре: соседние кадры смыкаются в непрерывный путь.
        float4 now = pulseCast(motes[id].at.xyz, w.turn, w), was = pulseCast(places[id].xyz, w.turnWas, w);
        Dash out = { float4(-9, -9, 0, 1), float2(0), 0, 1, 0 };
        if (min(now.w, was.w) < 0.35) { return out; }
        float2 a = now.xy / now.w * w.size * 0.5, b = was.xy / was.w * w.size * 0.5, way = a - b;
        float run = length(way), size = w.size.y * 0.0040 * (0.5 + 0.9 * u.y * u.y) * 4.2 / now.w;
        float r = clamp(size * 0.5, 0.8, w.size.y * 0.014), half_ = min(run * 0.5, w.size.y * 0.5);
        way = run > 0.01 ? way / run : float2(1, 0);
        float2 at = float2(corner & 1 ? half_ + r : -half_ - r, corner & 2 ? r : -r);
        float2 place = (a + b) * 0.5 + way * at.x + float2(-way.y, way.x) * at.y;
        out.place = float4(place / (w.size * 0.5), 0.5, 1);
        out.at = at;
        out.along = half_;
        out.wide = r;
        float deep = clamp(0.55 + 0.72 * now.z, 0.05, 2.0);
        // Черта несёт почти тот же свет, что и точка: он размазан вдоль пути, как на снимке с выдержкой.
        out.light = motes[id].at.w * deep * min(size * size, 1.0) * smoothstep(0.35, 1.2, now.w) * (0.10 + 0.90 * w.presence)
            * pow(r / (r + half_), 0.98) * (0.75 + 0.9 * step(0.86, u.x)) * (0.25 + 1.6 * (1.0 - w.keep));
        return out;
    }
    fragment float4 pulseDot(Dash in [[stage_in]]) {
        float2 to = float2(max(abs(in.at.x) - in.along, 0.0), in.at.y) / in.wide;
        return float4(in.light * smoothstep(1.0, 0.15, dot(to, to)), 0, 0, 0);
    }
    """
}
