/// Местность для видеочипа: одна и та же высота нужна и поверхности, и искрам на ней.
enum CanyonGround {
    static let source = """

    struct Flight {
        float4 colors[5];
        float3 eye;
        float2 size;
        float yaw, pitch, roll, time, level, presence, shift, energy, flash, sparks;
    };
    constant int bands = \(WavesState.bandCount), slots = \(WavesState.slotCount), marks = \(Canyon.markCount);
    constant int rows = \(WavesRenderer.rows), columns = \(WavesRenderer.columns);
    constant float focal = 1.45, nearest = 0.16, reach = 34.0, round_ = \(WavesRenderer.lap);

    /// Неровность и её уклон. Числа целые, поэтому узор замыкается в круг без шва.
    static float grain(int2 cell, int lap) {
        uint h = uint(cell.x) * 374761393u + uint(cell.y & (lap - 1)) * 668265263u;
        h = (h ^ (h >> 13)) * 1274126177u;
        return float((h ^ (h >> 16)) & 0xffffffu) / 16777215.0;
    }
    static float3 rough(float2 p, float often) {
        p *= often;
        int lap = int(round_ * often);
        int2 cell = int2(floor(p));
        float2 f = fract(p), u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0), du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
        float a = grain(cell, lap), b = grain(cell + int2(1, 0), lap), c = grain(cell + int2(0, 1), lap), d = grain(cell + 1, lap);
        float k = a - b - c + d;
        return float3(a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y,
                      du * float2(b - a + k * u.y, c - a + k * u.x) * often);
    }

    /// Полосы соединены плавно: вершины круглые, а не ломаные.
    static float smoothBand(constant float *list, float u) {
        float at = clamp(u, 0.0, 1.0) * float(bands - 1);
        int low = min(int(at), bands - 2);
        float t = at - float(low);
        float a = list[max(low - 1, 0)], b = list[low], c = list[low + 1], d = list[min(low + 2, bands - 1)];
        return max(b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a))), 0.0);
    }
    static float heard(constant Flight &w, constant float *history, float u, float far) {
        float at = clamp(far * float(slots - 2) + 1.0 - w.shift, 0.0, float(slots) - 1.001);
        int slot = int(at);
        return mix(smoothBand(history + slot * bands, u), smoothBand(history + (slot + 1) * bands, u), at - float(slot));
    }

    /// Хребет там, где неровность проходит через середину.
    static float crest(float n, float blunt) {
        n = n * 2.0 - 1.0;
        return 1.0 - sqrt(n * n + blunt) + sqrt(blunt);
    }

    struct Land { float height, tall, loud; };

    /// Высота в точке: `x` в мире, `dz` от камеры вперёд, `away` — дальность. Мелочь вдали не считается.
    static Land land(constant Flight &w, constant float *history, constant float2 *path, float x, float dz, float away) {
        float at = clamp((dz - (\(Canyon.markStart))) / \(Canyon.markStep), 0.0, float(marks) - 1.001);
        float2 mark = mix(path[int(at)], path[int(at) + 1], fract(at));
        float2 p = float2(x, w.eye.z + dz);
        float bend = rough(p, 0.25).x;
        float side = x - mark.x + (bend - 0.5) * 1.2, a = abs(side);
        // Ущелье то сужается, то раскрывается.
        float wide = 0.45 + 1.1 * rough(float2(3.0, p.y), 0.125).x;
        float wall = smoothstep(wide, wide + 3.0, a), high = smoothstep(2.0, 11.0, a);
        float2 q = p + float2(bend, rough(p + 40.0, 0.25).x) * 1.6;
        // Гребни чуть скруглены, вдали сильнее: острые рвались бы на зубцы.
        float blunt = min(0.03 + 0.028 * away, 0.45);
        float r1 = crest(rough(q, 0.5).x, blunt), r2 = crest(rough(q + 9.0, 1.0).x, blunt * 4.0);
        float ridge = r1 * r1 * (0.62 + 0.38 * r2);
        float fine = (rough(p, 2.0).x - 0.5) * smoothstep(16.0, 7.0, away) * 0.5 + (rough(p, 4.0).x - 0.5) * smoothstep(8.0, 3.0, away) * 0.22;

        // Басы на дне ущелья, шипящие на дальних склонах.
        float spread = a / 4.2, turn = fract(spread * 0.5) * 2.0, u = turn > 1.0 ? 2.0 - turn : turn;
        float loud = heard(w, history, u, saturate(away / reach)) * exp(-max(spread - 1.2, 0.0) * 0.5);

        Land out;
        out.loud = loud;
        out.tall = wall * (0.18 + 1.55 * ridge) + high * (0.5 + 1.3 * r1) + fine * (0.22 + 0.9 * wall)
            + loud * (0.20 + wall * (0.35 + 2.3 * ridge)) * smoothstep(0.5, 2.6, away);
        out.height = mark.y + out.tall;
        return out;
    }

    /// Мир глазами камеры: сначала нос вверх или вниз, потом крен. В `w` — дальность вдоль взгляда.
    static float4 seen(constant Flight &w, float side, float up, float ahead) {
        float c = cos(w.pitch), n = sin(w.pitch);
        float depth = ahead * c + up * n, rise = up * c - ahead * n;
        c = cos(w.roll); n = sin(w.roll);
        float2 at = float2(side * c - rise * n, side * n + rise * c) * focal;
        return float4(at.x * w.size.y / w.size.x, at.y, (depth - 0.08) * 1.002, depth);
    }

    /// Высоты считаются один раз за кадр, сетка гуще у ног и реже к горизонту.
    kernel void canyonRise(constant Flight &w [[buffer(0)]], constant float *history [[buffer(1)]], constant float2 *path [[buffer(2)]],
                           device float4 *grid [[buffer(3)]], uint2 id [[thread_position_in_grid]]) {
        float away = nearest * pow(reach / nearest, float(id.y) / float(rows - 1));
        float half_ = away * w.size.x / w.size.y / focal * 1.35 + 0.7;
        float side = (float(id.x) / float(columns - 1) * 2.0 - 1.0) * half_;
        float c = cos(w.yaw), n = sin(w.yaw);
        float2 to = float2(side * c + away * n, away * c - side * n);
        Land at = land(w, history, path, w.eye.x + to.x, to.y, length(to));
        grid[id.y * uint(columns) + id.x] = float4(to.x, at.height, to.y, at.tall + floor(saturate(at.loud / 1.6) * 255.0) * 16.0);
    }

    """
}
