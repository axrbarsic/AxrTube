#include tools.glsl
#include fog_air.glsl
// Воздух несёт сам себя, закручивается и получает толчок от луча.
uniform sampler2D air;
out vec4 color;

float spin(vec2 uv, vec2 cell) {
    float up = texture(air, uv - vec2(0, cell.y)).x, down = texture(air, uv + vec2(0, cell.y)).x;
    float left = texture(air, uv - vec2(cell.x, 0)).y, right = texture(air, uv + vec2(cell.x, 0)).y;
    return 0.5 * (right - left - down + up);
}

void main() {
    vec2 cell = 1.0 / now.cells, uv = gl_FragCoord.xy * cell;
    vec2 flow = texture(air, uv).xy;
    flow = texture(air, uv - now.step_ * flow * vec2(1.0 / now.aspect, 1)).xy * exp(-now.step_ * 1.5);

    // Мелкие вихри на сетке гаснут сами: возвращаем им силу.
    float here = spin(uv, cell);
    vec2 slope = 0.5 * vec2(abs(spin(uv + vec2(cell.x, 0), cell)) - abs(spin(uv - vec2(cell.x, 0), cell)),
                            abs(spin(uv + vec2(0, cell.y), cell)) - abs(spin(uv - vec2(0, cell.y), cell)));
    slope /= length(slope) + 1e-4;
    flow += now.step_ * 11.0 * vec2(slope.y, -slope.x) * here;

    // Луч работает как весло: куда дёрнулся, туда и гонит дым.
    float wave = curve(waves, 0, points, uv.x), beam = 0.5 - wave * 0.41;
    float gap = uv.y - beam, near = exp(-gap * gap * 22.0);
    flow.y -= near * value(waves, 6, points, uv.x) * 0.55;
    // Изгиб луча выбрасывает дым в свою сторону, удар звука — во все стороны.
    flow.y -= near * wave * (0.3 + now.level) * now.step_ * 70.0;
    vec2 blast = vec2((noise(vec2(uv.x * now.aspect * 3.0, now.time * 2.3)) - 0.5) * 1.6,
                      sign(gap) * min(abs(gap) * 9.0, 1.0) * (0.3 + 1.6 * noise(vec2(uv.x * now.aspect * 2.2 + 40.0, now.time * 3.1))));
    flow += near * blast * (now.hit * 60.0 + now.level * 9.0) * now.step_;
    // В тишине дым лениво тянется вбок и оседает к середине.
    flow += now.step_ * vec2(-0.05, (0.5 - uv.y) * 1.6 * (1.0 - now.level));

    color = vec4(flow * min(1.0, 3.5 / max(length(flow), 1e-4)), 0, 0);
}
