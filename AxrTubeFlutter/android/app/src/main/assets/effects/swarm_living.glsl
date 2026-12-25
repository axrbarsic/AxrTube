vec3 heart(Figure f, vec4 u, float beat) {
    float t = u.x * tau, s = sin(t), b = (u.y - 0.5) * 3.14159, shell = u.z < 0.8 ? 1.0 : 0.55;
    vec2 line = vec2(16.0 * s * s * s, 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t) + 2.0) / 17.5;
    return vec3(line * cos(b), (0.30 + 0.22 * f.a.x) * sin(b)) * shell * (0.92 + 0.22 * beat);
}
// Кривая Фэя, согнутая вдоль тела: крылья машут, громкий звук — чаще и шире.
vec3 butterfly(Figure f, vec4 u, float time, float voice) {
    float t = u.x * tau * 6.0;
    float r = exp(sin(t)) - 2.0 * cos(4.0 * t) + pow(sin((2.0 * t - 3.14159) / 24.0), 5.0);
    vec2 p = vec2(cos(t), sin(t)) * r * 0.29 * (u.z < 0.55 ? 1.0 : sqrt(u.y));
    float flap = 0.35 + (0.35 + 0.35 * voice) * sin(time * (3.0 + 2.0 * f.a.x));
    return vec3(p.x * cos(flap), p.y - 0.12, abs(p.x) * sin(flap)) + fuzz(u.yz, u.w, 0.02);
}
vec3 galaxy(Figure f, vec4 u, float time) {
    float r = pow(u.x, 0.85), arm = floor(u.y * float(f.folds)) / float(f.folds) * tau;
    vec2 blur = (vec2(u.z, u.w) - 0.5) * vec2(u.z - 0.5, u.w - 0.5) * 4.0 * sign(vec2(u.z, u.w) - 0.5);
    float t = arm + r * (2.0 + 4.0 * f.a.x) + blur.x * (0.25 + 0.25 * f.a.z) - time * f.pace * 0.35 / (0.35 + r);
    vec3 p = vec3(cos(t) * r * 1.55, blur.y * 0.30 * (1.2 - r), sin(t) * r * 1.55);
    return spinX(p, 0.45 + 0.5 * f.a.y);
}
vec3 helix(Figure f, vec4 u, float time) {
    float x = (u.x - 0.5) * 4.2, strands = float(2 + f.folds % 3), id = floor(u.y * strands) / strands * tau;
    float t = x * (1.6 + 2.2 * f.a.x) + id + time * f.pace * 0.7, r = 0.42 + 0.18 * f.a.y * sin(x * 2.0 + f.a.z * tau + time * 0.5);
    if (u.z < 0.25) {
        // Перекладины, как у лестницы ДНК.
        float stride = 0.21;
        x = floor(x / stride) * stride;
        t = x * (1.6 + 2.2 * f.a.x) + id + time * f.pace * 0.7;
        r *= u.w;
    }
    return vec3(x, r * cos(t), r * sin(t)) + fuzz(u.wy, u.z, 0.05);
}
vec3 tornado(Figure f, vec4 u, float time) {
    float h = u.x, r = 0.08 + (0.45 + 0.4 * f.a.x) * pow(h, 1.4) * (0.8 + 0.2 * u.z);
    float t = u.y * tau * (u.w < 0.6 ? 0.12 : 1.0) + floor(u.z * float(f.folds)) / float(f.folds) * tau + h * (4.0 + 6.0 * f.a.y) - time * f.pace * 2.2 / (0.5 + r);
    float bend = 0.16 * sin(h * 4.0 + time * 1.1);
    return vec3(r * cos(t) + bend, h * 1.9 - 0.95, r * sin(t));
}
// Стайки с хвостами: каждая сама крутит петли.
vec3 comets(Figure f, vec4 u, float time) {
    int heads = 2 + f.folds % 5;
    float id = floor(u.x * float(heads)), t = time * (0.55 + 0.25 * abs(f.pace)) + id * 2.399 + f.seed - u.y * u.y * 0.9;
    vec4 k = fract(f.a + id * 0.618);
    vec3 p = sin(t * (1.0 + k.xyz * 1.4) + k.yzw * tau) + 0.4 * sin(t * (2.3 + k.zxy) + k.wxy * tau);
    return p * vec3(1.30, 0.62, 0.70) + ball(u.zw) * (0.02 + 0.10 * u.y);
}
// Гироскоп: кольца крутятся каждое вокруг своей оси, внутри горит ядро.
vec3 rings(Figure f, vec4 u, float time) {
    int count = 2 + f.folds % 5, id = int(u.x * float(count));
    if (u.w < 0.12) { return ball(u.yz) * 0.20; }
    float t = u.y * tau, k = fract(f.a.x + float(id) * 0.618), r = 1.0 - 0.13 * float(id);
    vec3 p = vec3(cos(t), 0.0, sin(t)) * (r + (u.z - 0.5) * 0.07);
    return spinY(spinX(p, time * f.pace * (0.5 + k) + k * tau), k * tau + time * 0.2);
}
