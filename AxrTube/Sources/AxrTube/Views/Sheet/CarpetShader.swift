/// Рисунок полотна, которое летит навстречу ковром. Резина у него та же, что у «Желе».
enum CarpetShader {
    static let picture = shared + sky + surface + color

    private static let shared = """

    constexpr sampler farSampler(filter::linear, mip_filter::linear, address::clamp_to_zero, max_anisotropy(4));
    constant int bands = \(WavesState.bandCount), slots = \(WavesState.slotCount);

    static float3 tone(constant Sheet &s, float amount) {
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return mix(s.colors[low].rgb, s.colors[low + 1].rgb, at - float(low));
    }
    /// Крен поворачивает всё вокруг середины экрана.
    static float4 onScreen(constant Sheet &s, float2 p, float w) {
        float c = cos(s.pose.x), n = sin(s.pose.x);
        p -= s.window * 0.5;
        p = float2(p.x * c + p.y * n, p.y * c - p.x * n) + s.window * 0.5;
        return float4((p.x / s.window.x * 2.0 - 1.0) * w, (1.0 - p.y / s.window.y * 2.0) * w, 0, w);
    }

    """

    private static let sky = """

    struct Air { float4 place [[position]]; float light; };
    vertex Air carpetSky(uint id [[vertex_id]], uint row [[instance_id]], constant Sheet &s [[buffer(0)]]) {
        float2 uv = float2(float(id / 2) / 20.0, (float(row) + float(id % 2)) / 24.0), p = (uv * 1.6 - 0.3) * s.window;
        float gap = abs(p.y - s.camera.x) / s.window.y, side = uv.x - 0.5;
        float cloud = puffs(p / (90.0 * s.plume) + float2(s.time * 0.10, s.time * 0.05), 4);
        Air out;
        out.place = onScreen(s, p, 1.0);
        out.light = exp(-gap * 5.0) * (0.12 + 0.34 * s.energy) * (0.5 + 0.8 * cloud) * (0.5 + 0.5 * exp(-side * side * 5.0))
            + smoothstep(0.45, 0.85, cloud) * (0.05 + 0.14 * s.energy);
        return out;
    }
    fragment float4 carpetSkyColor(Air in [[stage_in]], constant Sheet &s [[buffer(0)]]) {
        return float4(tone(s, in.light) + (hash(in.place.xy + fract(s.time) * 61.0) - 0.5) * 0.012, 1);
    }

    """

    private static let surface = """

    struct Point {
        float4 place [[position]];
        float2 at, slope;
        float loud, near, squeeze, mist;
    };

    /// Прогиб резины между узлами без изломов.
    static float3 bent(constant Sheet &s, const device Node *nodes, float2 at) {
        float2 grid = (at + \(SheetRenderer.overscan).0) / (s.size + \(SheetRenderer.overscan).0 * 2.0) * float2(columns - 1, rows - 1);
        int2 low = int2(floor(grid));
        float2 t = grid - float2(low), k = 1.0 - t;
        float4 x = float4(k.x * k.x * k.x, 3 * t.x * t.x * t.x - 6 * t.x * t.x + 4, 3 * k.x * k.x * k.x - 6 * k.x * k.x + 4, t.x * t.x * t.x) / 6.0;
        float4 y = float4(k.y * k.y * k.y, 3 * t.y * t.y * t.y - 6 * t.y * t.y + 4, 3 * k.y * k.y * k.y - 6 * k.y * k.y + 4, t.y * t.y * t.y) / 6.0;
        float3 sum = 0.0;
        for (int j = 0; j < 4; j++) {
            int row = clamp(low.y + j - 1, 0, rows - 1);
            for (int i = 0; i < 4; i++) {
                sum += nodes[row * columns + clamp(low.x + i - 1, 0, columns - 1)].shift.xyz * x[i] * y[j];
            }
        }
        return sum;
    }

    /// Громкость частоты в тот миг, что дошёл до этого места: басы в середине ковра, шипящие по краям.
    static float heard(constant Sheet &s, constant float *history, float2 at) {
        float u = abs(at.x / s.size.x - 0.5) * 1.9, away = abs(at.y - s.camera.w) / s.camera.w;
        float slot = clamp(away * float(slots - 2) + 1.0 - s.shift, 0.0, float(slots) - 1.001);
        int low = int(slot);
        return mix(value(history + low * bands, bands, u), value(history + (low + 1) * bands, bands, u), slot - float(low));
    }

    /// Высота ковра: частоты поднимают его, складки закреплены на ткани и летят вместе с буквами.
    static float2 lifted(constant Sheet &s, constant float *history, float2 at) {
        float loud = heard(s, history, at), away = abs(at.y - s.camera.w) / s.camera.z;
        float fold = noise(float2(at.x / (64.0 * s.plume), (at.y + s.scroll) / (52.0 * s.plume)));
        // Звучащая строка качается слабее, чтобы её можно было прочесть.
        float free = mix(0.34, 1.0, smoothstep(0.0, 0.75, away));
        // Под ногами ковёр ложится, иначе под ним открылась бы пустота.
        free *= 1.0 - smoothstep(0.10, 0.50, (at.y - s.camera.w) / s.camera.z);
        float swell = 0.10 * sin((at.y + s.scroll) / (58.0 * s.plume) + s.time * 1.6) + 0.07 * sin(at.x / (70.0 * s.plume) - s.time * 1.1);
        return float2((loud * (0.35 + 1.25 * fold) + swell * (0.4 + s.energy)) * free * 62.0 * s.plume, loud);
    }

    vertex Point sheetPoint(uint id [[vertex_id]], uint strip [[instance_id]], constant Sheet &s [[buffer(0)]],
                            const device Node *nodes [[buffer(1)]], constant float *history [[buffer(2)]]) {
        // Полосы ложатся от горизонта к ногам и на экране одинаковой ширины.
        float scale = mix(\(CarpetView.farthest), \(CarpetView.closest), (float(strip) + float(id & 1)) / \(SheetRenderer.carpetStrips).0);
        float2 at = float2(mix(-16.0, s.size.x + 16.0, float(id / 2) / \(SheetRenderer.carpetColumns).0), s.camera.w - s.camera.z * (1.0 / scale - 1.0));
        float3 u = bent(s, nodes, at), side = bent(s, nodes, at + float2(12, 0)), next = bent(s, nodes, at + float2(0, 12));
        float2 lift = lifted(s, history, at);
        float up = lift.x + u.z * 0.8 * (1.0 - 0.8 * smoothstep(0.10, 0.50, (at.y - s.camera.w) / s.camera.z));
        float2 rise = float2(lifted(s, history, at + float2(6, 0)).x - lift.x, lifted(s, history, at + float2(0, 6)).x - lift.x) / 6.0;
        float2 flat = at + u.xy;
        float near = s.camera.z / max(s.camera.z + s.camera.w - flat.y, s.camera.z * 0.2);
        float2 seen = float2(s.size.x * 0.5 + (flat.x - s.size.x * 0.5) * near + s.pose.y * (1.0 - near),
                             s.camera.x + (s.camera.y - s.camera.x - up) * near);
        Point out;
        out.place = onScreen(s, seen, 1.0 / near);
        out.at = at;
        out.slope = rise + float2(side.z - u.z, next.z - u.z) * 0.8 / 12.0;
        out.squeeze = (side.x - u.x + next.y - u.y) / 12.0;
        out.loud = lift.y;
        out.near = near;
        out.mist = puffs(float2(at.x, at.y + s.scroll) / (70.0 * s.plume) + float2(s.time * 0.16, 0), 3);
        return out;
    }

    """

    private static let color = """

    static float farInk(texture2d<float> page, constant Sheet &s, float2 at) {
        return page.sample(farSampler, (at + float2(0, s.scroll)) / s.page).x;
    }

    fragment float4 sheetColor(Point in [[stage_in]], constant Sheet &s [[buffer(0)]], texture2d<float> page [[texture(0)]]) {
        float2 at = in.at;
        float clearness = smoothstep(\(CarpetView.farthest), \(CarpetView.farthest * 2.1), in.near);
        // Свет падает от горизонта: гребни складок светятся, спины темнеют.
        float light = -in.slope.y * 1.0 + in.slope.x * 0.35 - in.squeeze * 0.5;
        float shine = pow(clamp(light, 0.0, 1.0), 1.3), shade = clamp(-light, 0.0, 1.0);
        float body = 0.07 + 0.34 * shine + 0.24 * in.loud + smoothstep(0.35, 0.8, in.mist) * (0.06 + 0.22 * s.energy);
        // Нити ткани бегут навстречу вместе с буквами, по ним видна скорость.
        float yarn = (at.y + s.scroll) / s.pitch, wide = fwidth(yarn);
        float gap = abs(fract(yarn) - 0.5) / max(wide * 1.2, 0.02);
        body += exp(-gap * gap) * (0.05 + 0.42 * in.loud) * smoothstep(0.7, 0.2, wide);
        float3 color = tone(s, body);
        color = mix(color, color * s.colors[1].rgb, 0.45 * shade);

        // Буквы стоят на ковре: виден верх и освещённый бок, голос вытягивает их выше.
        float tall = (2.2 + 5.0 * s.level + 5.0 * in.loud) * s.plume * clearness;
        float lean = min(s.camera.z / ((s.camera.y - s.camera.x) * in.near), 2.2) * tall;
        float top = farInk(page, s, at + float2(0, lean));
        float flank = max(farInk(page, s, at), max(farInk(page, s, at + float2(0, lean * 0.34)), farInk(page, s, at + float2(0, lean * 0.67))));

        float swell = 3.0 * s.level + 4.0 * s.hit;
        float2 half_ = s.plate.zw * 0.5 + float2(4.0, -2.0) + swell * float2(0.45, 0.5);
        float2 q = abs(at + float2(0, lean * 0.5) - middle(s)) - half_ + 10.0;
        float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 10.0;
        float plate = smoothstep(0.8, -0.8, edge) * s.glow;
        float halo = s.glow * exp(-max(edge, 0.0) / ((10.0 + 30.0 * s.level) * s.plume)) * (0.12 + 0.42 * s.level + 0.3 * s.hit);
        color = mix(color, tone(s, 0.62), halo * (1.0 - plate));

        // Сказанное ниже звучащего слова и ярче, будущее проступает из дымки.
        bool said = at.y > s.plate.y + s.plate.w || (at.y > s.plate.y && at.x < s.plate.x);
        float face = (said ? 0.86 : 0.60) + 0.22 * shine + 0.25 * in.loud;
        color = mix(color, tone(s, face * 0.52), flank * (1.0 - plate) * 0.9);
        color = mix(color, tone(s, face), top * (1.0 - plate));
        color = mix(color, mix(tone(s, 0.78 + 0.2 * shine), s.colors[0].rgb, max(top, flank * 0.55)), plate);

        // Светящаяся кромка ковра.
        float rim = min(at.x + 9.0, s.size.x + 9.0 - at.x), soft = max(fwidth(at.x), 0.6);
        color = mix(color, tone(s, 0.70 + 0.3 * in.loud), exp(-abs(rim - 1.5) / (soft * 1.3)) * 0.8 + exp(-max(rim, 0.0) / 9.0) * (0.10 + 0.3 * s.energy));
        color = mix(tone(s, 0.10 + 0.24 * s.energy), color, 0.25 + 0.75 * clearness);
        color += (hash(in.place.xy + fract(s.time) * 61.0) - 0.5) * 0.012;
        float alpha = smoothstep(-soft, soft, rim) * smoothstep(\(CarpetView.farthest), \(CarpetView.farthest * 1.45), in.near);
        return float4(color * alpha, alpha);
    }
    """
}
