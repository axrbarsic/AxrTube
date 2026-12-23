/// Как движется пыль: ветер с завихрениями один на всех, а крупинки разного веса слушаются его по-разному.
enum SeaDust {
    static let source = wind + fly

    private static let wind = """

    /// Завихрения без сжатия, как в настоящем воздухе: соседние крупинки летят вместе и тянутся шлейфами.
    static float3 gust(float3 p, float t) {
        float3 a = float3(sin(p.z + t) + cos(p.y - t * 0.7), sin(p.x + t * 0.8) + cos(p.z + t * 0.5), sin(p.y - t * 0.6) + cos(p.x + t * 0.9));
        float3 q = p.yzx * 2.3 + a * 0.7 + 4.0;
        float3 b = float3(sin(q.z - t * 1.3) + cos(q.y + t), sin(q.x + t * 1.1) + cos(q.z), sin(q.y + t * 0.9) + cos(q.x - t));
        q = p.zxy * 5.1 + b * 0.8;
        float3 c = float3(sin(q.z + t * 2.0) + cos(q.y), sin(q.x) + cos(q.z - t * 1.7), sin(q.y + t * 1.5) + cos(q.x));
        return a * 0.55 + b * 0.36 + c * 0.20;
    }
    /// Рваная кромка: буква крошится и растёт кусками, а не вся разом.
    static float ragged(constant Sea &s, float2 p) {
        return noise(p / (s.deck * 0.55) + 3.0) * 0.62 + noise(p / (s.deck * 0.17) + 17.0) * 0.38;
    }

    """

    private static let fly = """

    kernel void seaFly(constant Sea &s [[buffer(0)]], constant Flock &f [[buffer(1)]], constant float *history [[buffer(2)]],
                       constant float *wave [[buffer(3)]], constant float4 *centers [[buffer(4)]],
                       const device float4 *text [[buffer(5)]], device Spark *sparks [[buffer(6)]], uint id [[thread_position_in_grid]]) {
        Spark spark = sparks[id];
        float3 p = spark.place.xyz, v = spark.speed.xyz, luck = chance(id, 3.0);
        float4 home = text[id];
        float passed = f.word - home.w, along = home.x / s.window.x + 0.5, edge = ragged(s, home.xy);
        // Мелкой пыли много, тяжёлых крупинок мало.
        float weight = luck.z * luck.z * luck.z;

        float loose = f.fallen < 0.0 ? -1.0 : f.fallen - along * 0.30 - edge * 0.34 - luck.x * 0.03;
        float landed = (f.age - along * 0.12 - edge * 0.20 - luck.x * 0.05) / (0.36 + 0.18 * luck.y);
        float glow = 0.0, calm = 6.0;

        if (loose < 0.0 && landed > 0.0) {
            float now = exp(-passed * passed * 3.0);
            float3 middle = centers[min(int(home.w), int(f.words) - 1)].xyz;
            float3 goal = middle + (home.xyz - middle) * (1.0 + now * (0.03 + 0.05 * s.level + 0.06 * s.hit));
            // Голос проходит по буквам: частоты выдвигают их навстречу, форма звука качает строку.
            goal.z -= heard(s, history, home.x, 0.0) * s.deck * 0.60 + now * s.deck * (0.40 + 0.35 * s.level);
            goal.y += curve(wave, saturate(along)) * s.deck * 0.16 + sin(home.x / (s.deck * 2.2) + s.time * 1.1) * s.deck * 0.045;
            glow = mix(0.24, 0.46, smoothstep(0.2, 0.9, passed)) + 0.50 * now * (0.8 + 0.4 * s.level);
            if (landed < 1.0) {
                // Сборка: путь прочитан задом наперёд, от буквы вдоль ветра к воде. Струи сходятся и мягко ложатся на место.
                float left = pow(1.0 - landed, 2.4);
                float3 q = goal;
                for (int i = 0; i < 3; i++) { q -= gust(q / (s.deck * 2.1), s.time * 0.5) * s.deck * left * (0.75 + 0.35 * luck.y); }
                q.x -= left * s.deck * 1.6;
                q.x += left * (luck.y - 0.5) * s.deck * 2.6;
                q.z += left * (luck.x - 0.35) * s.deck * 5.0;
                float level = tide(s, history, q.x, q.z), sunk = 1.0 - pow(1.0 - left, 1.6);
                q.y = max(mix(q.y, level, sunk), level + 0.5);
                float3 next = mix(p, q, 1.0 - exp(-s.dt / mix(0.07, 0.012, smoothstep(0.0, 0.5, landed))));
                v = (next - p) / s.dt;
                // У воды пыли много, поэтому каждая крупинка там тусклая и разгорается в полёте.
                float high = saturate((q.y - level) / (s.deck * 2.2));
                glow = mix(0.035 + 0.24 * high, glow + 0.16, smoothstep(0.35, 1.0, landed));
                calm = 14.0;
            } else {
                v += ((goal - p) * 420.0 - v * 34.0) * s.dt;
                // Удар выбивает из слова искры, и они возвращаются.
                v += normalize(home.xyz - middle + (luck - 0.5) * 9.0) * s.hit * now * (luck.y * luck.y) * 2600.0 * s.dt;
            }
        } else {
            float level = tide(s, history, p.x, p.z);
            if (p.y > level + 1.0) {
                // Распад: крупинка отрывается почти без скорости, потом её подхватывает ветер. Лёгкие тянутся за ним, тяжёлые сыплются.
                float since = max(loose, 0.0), caught = smoothstep(0.0, 0.55, since);
                float3 air = gust(p / (s.deck * 2.1), s.time * 0.5) * s.deck * (1.2 + 3.6 * caught) + float3(2.3, 0.9, -0.5) * s.deck * caught;
                if (luck.x > 0.94) { air.z -= s.deck * 9.0 * caught; }
                v += ((air - v) / mix(0.07, 0.42, weight) + float3(0, -1.0, 0) * s.deck * mix(1.5, 17.0, weight)) * s.dt;
                // Пыль остывает быстро, редкие угольки тлеют и мерцают.
                bool ember = luck.y > 0.90;
                glow = (ember ? 0.75 : 0.40) * exp(-since * (ember ? 1.1 : 2.2 + 2.6 * luck.x));
                if (ember) { glow *= 0.75 + 0.25 * sin(s.time * (9.0 + luck.x * 14.0) + luck.z * 40.0); }
                if (glow < 0.012) { p.y = level; }
            } else {
                // На воде искры ждут следующей фразы и расплываются по местам.
                float2 rest = float2((luck.x - 0.5) * s.window.x * 1.25, (luck.y - 0.30) * s.away * 0.9);
                v.xz += ((rest - p.xz) * 2.2 - v.xz * 2.6) * s.dt;
                v.y = 0.0;
                p.y = level;
                glow = 0.07;
            }
            if (p.z < -s.away * 0.93) { p = float3((luck.x - 0.5) * s.window.x, -s.deck, luck.y * s.away * 0.4); v = 0.0; }
        }
        // Палец раздвигает искры.
        if (s.touch.z > 0.01) {
            float2 gap = seen(s, p).xy - s.touch.xy;
            float push = exp(-dot(gap, gap) / 1500.0) * s.touch.z;
            v += float3(gap.x, -gap.y, -30.0) * push * 420.0 * s.dt;
        }
        p += clamp(v, -2600.0, 2600.0) * s.dt;
        float heat = spark.place.w + (glow - spark.place.w) * (1.0 - exp(-s.dt * (glow > spark.place.w ? 26.0 : calm)));
        sparks[id] = { float4(p, heat), float4(v, 0) };
    }

    """
}
