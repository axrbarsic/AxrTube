// Место частицы и её свет, затем скорость. Прежние приходят, новые уходят в другую память.
layout(location = 0) in vec4 at;
layout(location = 1) in vec4 speed;
out vec4 at_now, speed_now;
uniform sampler2D history;
uniform Figure figures[4];

// Ветер без стоков: частицы кружит, но не сбивает в кучу.
vec3 wind(vec3 p, float t) {
    vec3 q = p * 2.1 + vec3(t * 0.31, -t * 0.23, t * 0.27);
    vec3 a = vec3(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
    q = q.yzx * 2.3 + a * 0.8;
    return a + 0.55 * vec3(sin(q.z) + cos(q.y), sin(q.x) + cos(q.z), sin(q.y) + cos(q.x));
}
