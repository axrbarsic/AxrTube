/// Резиновое полотно для видеочипа: пружины, дым и рисунок. Собирается при первом показе.
enum SheetShader {
    static func source(_ style: SheetStyle) -> String { FogShader.tools + shared(style) + rubber + smoke + picture }

    private static func shared(_ style: SheetStyle) -> String { """

    struct Sheet {
        float4 colors[5];
        /// Плашка слова в координатах окна: место и размер.
        float4 plate;
        float2 size, page, grabHome, grabNow, grabSpeed;
        float time, dt, scroll, drag, level, hit, glow, knock, grab, flow, plume;
    };
    struct Node { float4 shift, speed; };
    constexpr sampler inkSampler(filter::linear, address::clamp_to_zero);
    constexpr sampler airSampler(filter::linear, address::clamp_to_edge);
    constant bool isCode = \(style.isCode);
    constexpr sampler dyeSampler(filter::nearest, address::clamp_to_edge);
    constant int columns = \(style.columns), rows = \(style.rows);

    /// Полотно шире окна: когда его тянут, голых краёв не видно.
    static float2 home(constant Sheet &s, int2 at) {
        return float2(at) / float2(columns - 1, rows - 1) * (s.size + \(SheetRenderer.overscan) * 2.0) - \(SheetRenderer.overscan);
    }
    static float2 middle(constant Sheet &s) { return s.plate.xy + s.plate.zw * 0.5; }

    """ }

    private static let rubber = """

    kernel void sheetPull(constant Sheet &s [[buffer(0)]], constant float *voice [[buffer(1)]],
                          const device Node *old [[buffer(2)]], device Node *fresh [[buffer(3)]],
                          uint2 id [[thread_position_in_grid]]) {
        int2 at = int2(id);
        Node node = old[at.y * columns + at.x];
        float3 u = node.shift.xyz, v = node.speed.xyz, near = 0.0;
        float count = 0.0;
        const int2 sides[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
        for (int i = 0; i < 4; i++) {
            int2 to = at + sides[i];
            if (any(to < 0) || to.x >= columns || to.y >= rows) { continue; }
            near += old[to.y * columns + to.x].shift.xyz;
            count += 1.0;
        }
        float2 place = home(s, at), away = place - middle(s);
        float far = length(away) + 6.0;

        // Каждый узел тянет к своему месту и к соседям, поэтому толчок бежит волной.
        float3 force = -u * float3(52, 52, 150) + (near / count - u) * 950.0 - v * float3(2.7, 2.7, 4.2);

        // Голос: громкость расходится кругами от звучащего слова.
        float sound = value(voice, \(SheetState.voiceCount), far / 560.0) * exp(-far / 420.0);
        sound *= sqrt(s.plume);
        force.z += sound * 9000.0;
        force.xy += away / far * sound * 3400.0;

        // Слово бьёт изнутри.
        float blow = s.knock * exp(-far * far / 5200.0);
        v += float3(away / far * blow * 0.55, blow);

        // Прокрутка увлекает полотно неровно: середина и края догоняют по-разному.
        force.y += s.drag * 0.55 * (0.7 + 0.3 * sin(place.x * 0.021 + s.time));

        v += force * s.dt;
        u += v * s.dt;

        if (s.grab > 0.0) {
            float2 gap = place - s.grabHome;
            // Чем дальше тянут, тем туже идёт и тем шире захвачено: иначе полотно заломилось бы.
            float2 pull = s.grabNow - s.grabHome;
            pull /= 1.0 + length(pull) / 260.0;
            float reach = 40.0 + length(pull) * 0.5;
            float hold = exp(-dot(gap, gap) / (reach * reach)) * (1.0 - exp(-s.dt * 100.0));
            u = mix(u, float3(pull, 46.0), hold);
            v *= 1.0 - hold;
        }
        fresh[at.y * columns + at.x] = { float4(clamp(u, -240.0, 240.0), 0), float4(clamp(v, -4000.0, 4000.0), 0) };
    }

    """

    private static let smoke = """

    struct Corner { float4 place [[position]]; };
    vertex Corner sheetCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }
    static float ink(texture2d<float> page, constant Sheet &s, float2 at) {
        return page.sample(inkSampler, (at + float2(0, s.scroll)) / s.page).x;
    }
    /// Сказанное тает у верхнего края.
    static float melting(constant Sheet &s, float y) { return smoothstep(0.46, 0.04, y / s.size.y); }

    /// Завихрения без источников: дым закручивается, а не расползается пятном.
    static float2 swirl(float2 p, float time) {
        const float e = 0.08;
        float2 q = p + float2(time * 0.05, time * 0.22);
        float a = puffs(q + float2(0, e), 3) - puffs(q - float2(0, e), 3);
        float b = puffs(q + float2(e, 0), 3) - puffs(q - float2(e, 0), 3);
        return float2(a, -b) / (2.0 * e);
    }
    fragment float4 sheetSmoke(Corner in [[stage_in]], constant Sheet &s [[buffer(0)]],
                               texture2d<float> before [[texture(0)]], texture2d<float> page [[texture(1)]]) {
        float2 uv = in.place.xy / float2(before.get_width(), before.get_height()), at = uv * s.size;
        float2 wind = swirl(at / (62.0 * s.plume), s.time / sqrt(s.plume)) * s.plume * (30.0 + 80.0 * s.level + 170.0 * s.hit) + float2(0, -13.0 - 26.0 * s.level) * s.plume;
        float2 gap = at - s.grabNow;
        wind += s.grabSpeed * exp(-dot(gap, gap) / 5000.0) * 0.8 * s.grab;
        float2 from = (at - wind * s.flow) / s.size;
        float2 old = before.sample(inkSampler, from).xy;
        float t = melting(s, at.y);
        float2 tear = (float2(noise(at / 15.0 + s.time), noise(at / 15.0 + 40.0 - s.time)) - 0.5) * 16.0 * t;
        float fresh = ink(page, s, at + tear) * t * (1.0 - t * 0.35);
        float2 smoke = old * exp(-s.flow * float2(0.95, 2.4) / sqrt(s.plume)) + fresh * s.flow * float2(3.6, 6.5) / sqrt(s.plume) * (1.0 + 1.6 * s.hit);
        return float4(min(smoke, 1.6), 0, 1);
    }

    """

    private static let picture = """

    struct Point {
        float4 place [[position]];
        float2 at, seen;
        float2 slope;
        float squeeze;
    };
    vertex Point sheetPoint(uint id [[vertex_id]], constant Sheet &s [[buffer(0)]], const device Node *nodes [[buffer(1)]]) {
        const int2 corners[6] = { int2(0, 0), int2(1, 0), int2(0, 1), int2(1, 0), int2(1, 1), int2(0, 1) };
        int cell = int(id) / 6;
        int2 at = int2(cell % (columns - 1), cell / (columns - 1)) + corners[id % 6];
        float3 u = nodes[at.y * columns + at.x].shift.xyz;
        int2 low = max(at - 1, 0), high = min(at + 1, int2(columns - 1, rows - 1));
        float3 l = nodes[at.y * columns + low.x].shift.xyz, r = nodes[at.y * columns + high.x].shift.xyz;
        float3 a = nodes[low.y * columns + at.x].shift.xyz, b = nodes[high.y * columns + at.x].shift.xyz;
        float2 span = home(s, high) - home(s, low), base = home(s, at);
        float2 seen = (base + u.xy - s.size * 0.5) * (1.0 + u.z * 0.0028) + s.size * 0.5;
        Point out;
        out.place = float4(seen.x / s.size.x * 2.0 - 1.0, 1.0 - seen.y / s.size.y * 2.0, 0, 1);
        out.at = base;
        out.seen = seen;
        out.slope = float2((r.z - l.z) / span.x, (b.z - a.z) / span.y);
        out.squeeze = (r.x - l.x) / span.x + (b.y - a.y) / span.y;
        return out;
    }

    static float3 tone(constant Sheet &s, float amount) {
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return mix(s.colors[low].rgb, s.colors[low + 1].rgb, at - float(low));
    }

    /// Краска слова: оттенок и насколько оно светлее или темнее соседей. Порядок тот же, что у `CodeInk`.
    static float4 dye(texture2d<float> page, constant Sheet &s, float2 at) {
        const float4 dyes[9] = {
            float4(1, 1, 1, 0), float4(1, 1, 1, 0), float4(1.25, 1.0, 1.05, 0.14), float4(0.55, 0.96, 1.5, 0.03), float4(1.05, 1.0, 0.62, 0.03),
            float4(1.35, 1.0, 0.3, -0.04), float4(1.3, 0.96, 0.5, 0.02), float4(0.9, 0.85, 1.0, -0.2), float4(1, 1, 1, -0.12)
        };
        return dyes[clamp(int(page.sample(dyeSampler, (at + float2(0, s.scroll)) / s.page).y * 8.0 + 0.5), 0, 8)];
    }

    fragment float4 sheetColor(Point in [[stage_in]], constant Sheet &s [[buffer(0)]],
                               texture2d<float> page [[texture(0)]], texture2d<float> air [[texture(1)]]) {
        float2 at = in.at;
        // Свет сверху слева. Складки и сжатие ловят его, как на настоящей резине.
        float light = dot(in.slope, float2(-0.55, -0.83)) * 1.5 - in.squeeze * 0.55;
        float shine = pow(clamp(light, 0.0, 1.0), 1.6), shade = clamp(-light, 0.0, 1.0);
        float body = 0.055 + 0.30 * shine + 0.05 * s.level;
        float3 color = tone(s, body);
        color = mix(color, color * s.colors[1].rgb, 0.55 * shade);

        // Буквы сверху теряют форму: рвутся, размываются и уходят в дым.
        float t = melting(s, at.y);
        float clear = ink(page, s, at), letters = clear;
        if (t > 0.01) {
            float2 bend = (float2(puffs(at / (42.0 * s.plume) + float2(s.time * 0.10, s.time * 0.35), 3),
                                  puffs(at / (42.0 * s.plume) + float2(17.0 - s.time * 0.1, s.time * 0.3), 3)) - 0.5) * 58.0 * s.plume * t * t;
            letters = 0.0;
            for (int i = 0; i < 10; i++) {
                float turn = float(i) * 2.4, reach = sqrt(float(i) / 10.0) * t * t * 9.0;
                letters += ink(page, s, at + bend + float2(cos(turn), sin(turn)) * reach) * 0.1;
            }
            letters *= mix(1.0, smoothstep(t * 0.8 - 0.12, t * 0.8 + 0.30, puffs(at / (24.0 * s.plume) + s.time * 0.25, 3) + 0.12), t);
        }

        // Плашка слова: край мягкий, раздувается вместе с голосом.
        float swell = 3.0 * s.level + 4.0 * s.hit;
        float2 half_ = s.plate.zw * 0.5 + float2(4.0, -2.0) + swell * float2(0.45, 0.5);
        float2 q = abs(at - middle(s)) - half_ + 10.0;
        float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 10.0;
        float plate = smoothstep(0.8, -0.8, edge) * s.glow;
        float halo = s.glow * exp(-max(edge, 0.0) / (9.0 + 26.0 * s.level)) * (0.10 + 0.42 * s.level + 0.3 * s.hit);
        color = mix(color, tone(s, 0.62), halo * (1.0 - plate));

        bool said = at.y < s.plate.y || (at.y < s.plate.y + s.plate.w && at.x < s.plate.x);
        float4 paint = isCode ? dye(page, s, at) : float4(1, 1, 1, 0);
        float3 word = min(tone(s, (said ? 0.86 : isCode ? 0.62 : 0.50) + paint.a + 0.35 * shine) * paint.rgb, 1.0);
        color = mix(color, mix(word, word * s.colors[1].rgb, 0.3 * shade), letters * (1.0 - plate) * mix(1.0, 0.8, t));
        float3 lit = mix(tone(s, 0.75 + 0.2 * shine), s.colors[0].rgb, clear);
        color = mix(color, lit, plate);
        // Курсор стоит за читаемым словом и вспыхивает на громком звуке.
        if (isCode) {
            float2 caret = abs(at - float2(s.plate.x + s.plate.z + 7.0, middle(s).y)) - float2(1.1, s.plate.w * 0.5 + 1.0);
            float reach = max(caret.x, caret.y);
            color = mix(color, tone(s, 1.0), smoothstep(0.6, -0.4, reach) * s.glow);
            color += tone(s, 0.75) * exp(-max(reach, 0.0) / 5.0) * (0.12 + 0.3 * s.hit) * s.glow * (1.0 - plate);
        }

        // Дым от сказанных слов: плотные клубы светлее, края прозрачны.
        float2 drift = (float2(noise(at / 11.0 + s.time * 0.3), noise(at / 11.0 + 9.0 - s.time * 0.3)) - 0.5) * 5.0;
        float2 cloud = air.sample(airSampler, (at + drift) / s.size).xy * smoothstep(0.0, 22.0, at.y);
        float threads = puffs(at / (17.0 * s.plume) + float2(0, s.time * 0.5), 4);
        float dense = 1.0 - exp(-(cloud.x * (0.45 + 1.2 * threads) + cloud.y * 0.25) * 1.5);
        color = mix(color, tone(s, 0.30 + 0.62 * dense), dense * 0.88);

        // Края окна тонут в фоне, зерно убирает полосы на плавных переходах.
        float2 rim = smoothstep(0.0, 16.0, in.seen) * smoothstep(0.0, 16.0, s.size - in.seen);
        color = mix(s.colors[0].rgb, color, 0.35 + 0.65 * rim.x * rim.y);
        color += (hash(in.place.xy + fract(s.time) * 61.0) - 0.5) * 0.012;
        return float4(color, 1);
    }
    """
}
