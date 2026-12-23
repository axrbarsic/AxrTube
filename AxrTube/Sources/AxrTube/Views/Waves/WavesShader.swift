/// «Волны 3D»: настоящая поверхность, над которой летит камера. Высоту и дымку считают вершины,
/// поэтому каждая точка экрана почти ничего не стоит.
enum WavesShader {
    static let source = FogShader.tools + shared + sky + surface + finish

    private static let shared = """

    struct Waves {
        float4 colors[5];
        float2 size;
        float time, level, presence, shift, energy, flash, flight, drift, roll, yaw, side, height, pitch;
    };
    constant int bands = \(WavesState.bandCount), slots = \(WavesState.slotCount);
    constant int hills = \(WavesRenderer.hills), columns = \(WavesRenderer.columns);
    /// Горизонт на экране, высота глаз и ближайшая видимая волна.
    constant float horizon = 0.12, eye = 1.0, nearest = 0.48, stretch = 0.40;

    /// Крен поворачивает весь мир вокруг середины экрана.
    static float4 onScreen(constant Waves &w, float2 p) {
        float c = cos(w.roll), n = sin(w.roll);
        p = float2(p.x * c - p.y * n, p.x * n + p.y * c);
        return float4(p.x * w.size.y / w.size.x, p.y, 0, 1);
    }

    """

    /// Небо редкой сеткой: дымка плавная, чаще её считать незачем.
    private static let sky = """

    struct Air { float4 place [[position]]; float light; };
    vertex Air wavesSky(uint id [[vertex_id]], uint row [[instance_id]], constant Waves &w [[buffer(0)]]) {
        float wide = w.size.x / w.size.y;
        float2 p = float2((float(id / 2) / 40.0 * 2.6 - 1.3) * wide, mix(2.0, -0.5, (float(row) + float(id % 2)) / 16.0));
        float up = max(p.y - horizon - w.pitch, 0.0), side = p.x / wide;
        float cloud = puffs(float2((p.x + w.yaw * 3.0) * 1.1 + w.drift * 0.10, (p.y - w.pitch) * 2.6), 4);
        // Воздух над горизонтом светится, когда звучит голос.
        float glow = exp(-up * 3.2) * (0.16 + 0.42 * w.energy + 0.30 * w.flash) * (0.45 + 0.55 * exp(-side * side * 2.2));
        Air out;
        out.place = onScreen(w, p);
        out.light = glow * (0.55 + 0.9 * cloud) + smoothstep(0.45, 0.85, cloud) * (0.05 + 0.16 * w.energy);
        return out;
    }
    fragment float4 wavesSkyColor(Air in [[stage_in]]) { return float4(in.light, 0, 0, 1); }

    """

    private static let surface = """

    /// Полосы соединены плавно: вершины круглые, а не ломаные.
    static float smoothBand(constant float *list, float u) {
        float at = clamp(u, 0.0, 1.0) * float(bands - 1);
        int low = min(int(at), bands - 2);
        float t = at - float(low);
        float a = list[max(low - 1, 0)], b = list[low], c = list[low + 1], d = list[min(low + 2, bands - 1)];
        return max(b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a))), 0.0);
    }
    /// Громкость частоты `u` (0 — басы, 1 — шипящие) в тот миг, что дошёл сейчас до этой дали.
    static float heard(constant Waves &w, constant float *history, float u, float far) {
        float at = clamp(far * float(slots - 2) + 1.0 - w.shift, 0.0, float(slots) - 1.001);
        int slot = int(at);
        return mix(smoothBand(history + slot * bands, u), smoothBand(history + (slot + 1) * bands, u), at - float(slot));
    }

    struct Hill {
        float4 place [[position]];
        float across, tall, loud, mist, far, fade, rise;
    };

    /// Полоса поверхности. Восемь полос складывают одну волну, девятая — сияние воздуха над её гребнем.
    vertex Hill wavesHill(uint id [[vertex_id]], uint strip [[instance_id]], constant Waves &w [[buffer(0)]],
                          constant float *history [[buffer(1)]], constant float *wave [[buffer(2)]]) {
        int hill = hills - 1 - int(strip / 9), part = int(strip % 9);
        bool air = part == 4;
        int edge = air ? 4 : (part > 4 ? part - 1 : part) + int(id & 1);
        // От дальнего подножия к гребню и вниз к ближнему, у гребня чаще.
        float side = float(4 - edge) / 4.0, across = 0.5 * sign(side) * pow(abs(side), 1.5);
        float number = floor(w.flight) + float(hill);
        float z = nearest + (float(hill) - fract(w.flight) + across) * stretch;
        z = max(z, 0.12);
        float reach = float(hills) * stretch, far = saturate((z - nearest) / reach);

        float wide = w.size.x / w.size.y;
        float screen = (float(id / 2) / float(columns) * 2.0 - 1.0) * (wide * 1.18 + 0.1);
        float x = w.side + (screen + w.yaw) * z;
        // Басы в середине, шипящие по краям, дальше узор повторяется всё ниже.
        float spread = abs(x) / (1.5 + 0.55 * z), lap = fract(spread * 0.5) * 2.0;
        float u = lap > 1.0 ? 2.0 - lap : lap;
        float loud = heard(w, history, u, far) * exp(-max(spread - 0.9, 0.0) * 0.8);

        // Рельеф закреплён на местности, поэтому летит навстречу вместе с волной.
        float salt = fmod(number, 997.0) * 5.17;
        float rock = 0.60 * noise(float2(x * 1.5 + salt, salt)) + 0.36 * exp(-z * 0.10) * noise(float2(x * 3.9 - salt, 3.0 + salt)) + 0.12 * exp(-z * 0.5) * noise(float2(x * 9.0 + salt, 7.0));
        float crest = pow(1.0 - 2.0 * abs(across), 1.5);
        float tall = (0.03 + 0.30 * rock) + loud * (0.70 + 2.3 * rock);
        // Ближний гребень дрожит формой самого звука.
        float shape = curve(wave, saturate(screen / wide * 0.5 + 0.5)) * exp(-far * 9.0) * w.presence;
        tall += shape * 0.10;
        float room = smoothstep(0.45, 2.4, z);
        float height = max(tall, 0.0) * crest * mix(0.28, 1.0, room);

        float2 p = float2(screen, horizon + w.pitch + (height - eye * w.height) / z);
        Hill out;
        out.rise = air ? float(id & 1) : -1.0;
        if (air) { p.y += out.rise * (0.16 + 0.42 / z) * (0.5 + 0.9 * loud); }
        out.place = onScreen(w, p);
        out.across = across;
        out.tall = height;
        out.loud = loud;
        out.mist = puffs(float2(x * 1.0 + w.drift * 0.22, (number + across) * 0.75 + w.drift * 0.10), 3);
        out.far = far;
        // Дальние волны проступают из дымки, ближние растворяются под ногами.
        out.fade = smoothstep(1.0, 0.72, far) * smoothstep(0.24, 0.50, z);
        return out;
    }

    fragment float4 wavesHillColor(Hill in [[stage_in]], constant Waves &w [[buffer(0)]]) {
        float power = 0.20 + 0.95 * in.loud, haze = in.far * in.far;
        if (in.rise >= 0.0) {
            // Сияние над гребнем: тонкая яркая кромка и широкий ореол.
            float v = in.rise, soft = (1.0 - v) * (1.0 - v);
            float glow = (0.55 * exp(-v * 26.0) + 0.30 * exp(-v * 3.6) * (0.35 + 1.3 * in.mist)) * soft;
            return float4(glow * power * in.fade * (1.0 - 0.55 * haze), 0, 0, 0);
        }
        float away = abs(in.across), thin = max(0.010, 1.3 * fwidth(in.across));
        float line = exp(-away / thin) * 0.80 + exp(-away * 9.0) * 0.16;
        // Склон светлее к гребню, в ложбинах лежит дымка.
        float slope = (0.06 + 0.32 * in.loud) * smoothstep(0.0, 1.5, in.tall) * (in.across < 0.0 ? 1.0 : 0.6);
        float low = 1.0 - smoothstep(0.02, 0.6, in.tall);
        float mist = smoothstep(0.28, 0.72, in.mist) * (0.25 + 0.75 * low) * (0.12 + 0.46 * w.energy + 0.16 * in.loud);
        float light = line * power + slope + mist;
        light = mix(light, 0.10 + 0.30 * w.energy + 0.2 * w.flash + 0.35 * line * power, 0.75 * haze);
        return float4(light * in.fade, 0, 0, in.fade * 0.96);
    }

    """

    private static let finish = """

    struct Corner { float4 place [[position]]; };
    vertex Corner wavesCorner(uint id [[vertex_id]]) {
        float2 at = float2((id << 1) & 2, id & 2);
        return { float4(at * 2.0 - 1.0, 0, 1) };
    }
    /// Свет переводится в оттенки темы, зерно убирает полосы на плавных переходах.
    fragment float4 wavesTone(Corner in [[stage_in]], constant Waves &w [[buffer(0)]], texture2d<float> scene [[texture(0)]]) {
        float light = scene.read(uint2(in.place.xy)).x;
        float amount = 1.0 - exp(-max(light, 0.0) * 1.3);
        amount += (hash(in.place.xy + fract(w.time) * 61.0) - 0.5) * (0.010 + 0.020 * amount);
        float at = clamp(amount, 0.0, 1.0) * 4.0;
        int low = min(int(at), 3);
        return float4(mix(w.colors[low].rgb, w.colors[low + 1].rgb, at - float(low)), 1);
    }
    """
}
