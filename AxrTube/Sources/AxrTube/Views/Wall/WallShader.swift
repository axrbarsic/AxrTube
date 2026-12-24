/// «Монолит» для видеочипа: свет за текстом, плашка звучащего слова и сами буквы.
enum WallShader {
    static let source = FogShader.tools + """

    struct Wall {
        float4 colors[5];
        /// Свет звучащего слова: где он и насколько широк.
        float4 light;
        float2 size;
        float time, level, hit, glow;
    };
    struct Cell {
        float4 place, ink;
        /// Звучит, сказано, поднято волной голоса.
        float4 look;
    };
    constexpr sampler inkSampler(filter::linear, address::clamp_to_zero);

    static float3 tone(constant Wall &s, float amount) {
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return mix(s.colors[low].rgb, s.colors[low + 1].rgb, at - float(low));
    }
    static float4 screen(constant Wall &s, float2 at) {
        return float4(at.x / s.size.x * 2.0 - 1.0, 1.0 - at.y / s.size.y * 2.0, 0, 1);
    }

    struct Back { float4 place [[position]]; float2 at; };
    vertex Back wallBack(uint id [[vertex_id]], constant Wall &s [[buffer(0)]]) {
        float2 at = float2((id << 1) & 2, id & 2) * s.size;
        return { screen(s, at), at };
    }
    /// За текстом медленно ходит свет: ярче он у звучащего слова и вспыхивает вместе с голосом.
    fragment float4 wallLight(Back in [[stage_in]], constant Wall &s [[buffer(0)]]) {
        float2 gap = (in.at - s.light.xy) / float2(s.light.z * 1.25, s.light.z);
        float mist = puffs(in.at / 95.0 + float2(s.time * 0.10, -s.time * 0.16), 3);
        float near = exp(-dot(gap, gap)) * s.glow * (0.10 + 0.28 * s.level + 0.26 * s.hit);
        float amount = 0.035 + 0.06 * mist + near * (0.55 + 0.75 * mist);
        float grain = (hash(in.place.xy + fract(s.time) * 61.0) - 0.5) * 0.012;
        return float4(tone(s, amount) + grain, 1);
    }

    struct Spot {
        float4 place [[position]];
        float2 at;
        float2 half_ [[flat]];
        float3 look [[flat]];
    };
    static float2 corner(uint id) { return float2(id & 1, id >> 1); }

    /// Плашка чуть шире слова; у соседних слов одна гаснет, пока загорается другая.
    vertex Spot wallPlate(uint id [[vertex_id]], uint number [[instance_id]], constant Wall &s [[buffer(0)]],
                          const device Cell *cells [[buffer(1)]]) {
        Cell cell = cells[number];
        const float soft = 10.0;
        float2 half_ = cell.place.zw * 0.5 + float2(3.5, -0.5) + s.hit * 2.0;
        half_ *= 0.86 + 0.14 * cell.look.x;
        float2 at = (corner(id) * 2.0 - 1.0) * (half_ + soft);
        Spot out;
        out.place = cell.look.x > 0.004 ? screen(s, cell.place.xy + cell.place.zw * 0.5 + at) : float4(2, 2, 0, 1);
        out.at = at;
        out.half_ = half_;
        out.look = cell.look.xyz;
        return out;
    }
    fragment float4 wallGlow(Spot in [[stage_in]], constant Wall &s [[buffer(0)]]) {
        float round = min(in.half_.y * 0.42, 14.0);
        float2 q = abs(in.at) - in.half_ + round;
        float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - round;
        float body = smoothstep(0.7, -0.7, edge), halo = exp(-max(edge, 0.0) / 3.5) * smoothstep(10.0, 4.0, edge) * (0.25 + 0.5 * s.level);
        float alpha = max(body, halo) * in.look.x;
        float3 color = tone(s, 0.72 + 0.10 * s.level - 0.05 * in.at.y / in.half_.y);
        return float4(color * alpha, alpha);
    }

    struct Letter {
        float4 place [[position]];
        float2 ink;
        float3 look [[flat]];
    };
    vertex Letter wallLetter(uint id [[vertex_id]], uint number [[instance_id]], constant Wall &s [[buffer(0)]],
                             const device Cell *cells [[buffer(1)]]) {
        Cell cell = cells[number];
        // Высота строки — от верха прописной до низа хвостика, рамка слова выше и ниже неё.
        float tall = cell.look.w, base = cell.place.y + cell.place.w * 0.5 + tall * 0.25;
        float2 low = float2(cell.place.x, base - tall * \(WallInk.above)), size = float2(cell.place.z, tall * \(WallInk.above + WallInk.below));
        Letter out;
        out.place = screen(s, low + corner(id) * size);
        out.ink = cell.ink.xy + corner(id) * cell.ink.zw;
        out.look = cell.look.xyz;
        return out;
    }
    fragment float4 wallInk(Letter in [[stage_in]], constant Wall &s [[buffer(0)]], texture2d<float> page [[texture(0)]]) {
        float alpha = page.sample(inkSampler, in.ink).x;
        float3 color = tone(s, mix(0.50, 0.90, in.look.y) + max(in.look.z, -0.12) * 0.5);
        color = mix(color, s.colors[0].rgb, smoothstep(0.25, 0.75, in.look.x));
        return float4(color * alpha, alpha);
    }
    """
}
