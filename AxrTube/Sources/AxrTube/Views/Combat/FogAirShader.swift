/// Движение дыма: воздух, который толкает луч, и сам дым, который этот воздух несёт.
/// Способ известен как «stable fluids»: устойчив при любом шаге времени.
///
/// Скорость считается в высотах экрана за секунду, ось Y направлена вниз.
enum FogAirShader {
    static let source = """
    struct Air {
        float2 cells;
        float step, aspect, level, hit, surge, presence, time;
    };
    constexpr sampler soft(filter::linear, address::clamp_to_edge);

    /// Насколько закручен воздух в этой точке.
    static float spin(texture2d<float> air, float2 uv, float2 cell) {
        float up = air.sample(soft, uv - float2(0, cell.y)).x, down = air.sample(soft, uv + float2(0, cell.y)).x;
        float left = air.sample(soft, uv - float2(cell.x, 0)).y, right = air.sample(soft, uv + float2(cell.x, 0)).y;
        return 0.5 * (right - left - down + up);
    }

    /// Воздух несёт сам себя, закручивается и получает толчок от луча.
    kernel void fogPush(texture2d<float> air [[texture(0)]], texture2d<float, access::write> next [[texture(1)]],
                        constant Air &now [[buffer(0)]], constant float *waves [[buffer(1)]],
                        constant float *pushes [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
        float2 cell = 1.0 / now.cells, uv = (float2(id) + 0.5) * cell;
        float2 flow = air.sample(soft, uv).xy;
        flow = air.sample(soft, uv - now.step * flow * float2(1.0 / now.aspect, 1)).xy * exp(-now.step * 1.5);

        // Мелкие вихри на сетке гаснут сами: возвращаем им силу.
        float here = spin(air, uv, cell);
        float2 slope = 0.5 * float2(abs(spin(air, uv + float2(cell.x, 0), cell)) - abs(spin(air, uv - float2(cell.x, 0), cell)),
                                    abs(spin(air, uv + float2(0, cell.y), cell)) - abs(spin(air, uv - float2(0, cell.y), cell)));
        slope /= length(slope) + 1e-4;
        flow += now.step * 11.0 * float2(slope.y, -slope.x) * here;

        // Луч работает как весло: куда дёрнулся, туда и гонит дым.
        float wave = curve(waves, uv.x), beam = 0.5 - wave * 0.41;
        float gap = uv.y - beam, near = exp(-gap * gap * 22.0);
        flow.y -= near * value(pushes, \(FogState.waveCount), uv.x) * 0.55;
        // Изгиб луча выбрасывает дым в свою сторону, удар звука — во все стороны.
        flow.y -= near * wave * (0.3 + now.level) * now.step * 70.0;
        float2 blast = float2((noise(float2(uv.x * now.aspect * 3.0, now.time * 2.3)) - 0.5) * 1.6,
                              sign(gap) * min(abs(gap) * 9.0, 1.0) * (0.3 + 1.6 * noise(float2(uv.x * now.aspect * 2.2 + 40.0, now.time * 3.1))));
        flow += near * blast * (now.hit * 60.0 + now.level * 9.0) * now.step;
        // В тишине дым лениво тянется вбок и оседает к середине.
        flow += now.step * float2(-0.05, (0.5 - uv.y) * 1.6 * (1.0 - now.level));

        float speed = length(flow);
        next.write(float4(flow * min(1.0, 3.5 / max(speed, 1e-4)), 0, 0), id);
    }

    /// Давление: воздух не сжимается, поэтому толчок в одном месте закручивает соседние.
    kernel void fogPress(texture2d<float> pressure [[texture(0)]], texture2d<float, access::write> next [[texture(1)]],
                         texture2d<float> air [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
        int2 at = int2(id), last = int2(air.get_width(), air.get_height()) - 1;
        uint2 l = uint2(max(at - int2(1, 0), 0)), r = uint2(min(at + int2(1, 0), last));
        uint2 t = uint2(max(at - int2(0, 1), 0)), b = uint2(min(at + int2(0, 1), last));
        float spread = 0.5 * (air.read(r).x - air.read(l).x + air.read(b).y - air.read(t).y);
        // Сверху и снизу открыто: дым может уйти за край.
        float top = at.y == 0 ? 0.0 : pressure.read(t).x, bottom = at.y == last.y ? 0.0 : pressure.read(b).x;
        next.write(float4((pressure.read(l).x + pressure.read(r).x + top + bottom - spread) * 0.25, 0, 0, 0), id);
    }

    kernel void fogSettle(texture2d<float> air [[texture(0)]], texture2d<float, access::write> next [[texture(1)]],
                          texture2d<float> pressure [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
        int2 at = int2(id), last = int2(air.get_width(), air.get_height()) - 1;
        float l = pressure.read(uint2(max(at - int2(1, 0), 0))).x, r = pressure.read(uint2(min(at + int2(1, 0), last))).x;
        float t = at.y == 0 ? 0.0 : pressure.read(uint2(at - int2(0, 1))).x;
        float b = at.y == last.y ? 0.0 : pressure.read(uint2(at + int2(0, 1))).x;
        next.write(float4(air.read(id).xy - 0.5 * float2(r - l, b - t), 0, 0), id);
    }

    /// Дым: `x` — густота, `y` — свежесть, то есть как недавно его выбросил луч.
    kernel void fogCarry(texture2d<float> smoke [[texture(0)]], texture2d<float, access::write> next [[texture(1)]],
                         texture2d<float> air [[texture(2)]], constant Air &now [[buffer(0)]],
                         constant float *waves [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
        float2 size = float2(next.get_width(), next.get_height()), uv = (float2(id) + 0.5) / size;
        float2 flow = air.sample(soft, uv).xy;
        // Громче — облако раздувается, тише — сжимается обратно, в ту же долю секунды.
        flow.y += (uv.y - 0.5) * now.surge * 1.3;
        float2 from = uv - now.step * flow * float2(1.0 / now.aspect, 1);
        // За краем дыма нет: иначе крайняя строка тянулась бы внутрь полосами.
        float2 old = smoke.sample(soft, from).xy * smoothstep(-0.01, 0.03, from.y) * smoothstep(-0.01, 0.03, 1.0 - from.y);
        old *= exp(-now.step * float2(mix(1.7, 0.5, now.level), 3.2));

        float wave = curve(waves, uv.x), gap = abs(uv.y - 0.5 + wave * 0.41);
        // Источник неровный, иначе вместо клубов получилась бы ровная лента.
        float2 p = float2(uv.x * now.aspect, uv.y);
        float patch = smoothstep(0.32, 0.72, puffs(p * 4.5 + float2(-now.time * 1.3, now.time * 1.1), 3));
        float fresh = exp(-gap * gap * 130.0) * (0.12 + patch) * (now.level * 6.0 + now.hit * 9.0) * now.presence;
        old += now.step * fresh * float2(1.0, 1.5);
        next.write(float4(min(old, float2(1.6, 1.2)), 0, 0), id);
    }
    """
}
