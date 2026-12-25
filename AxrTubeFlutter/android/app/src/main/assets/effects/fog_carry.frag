#include tools.glsl
#include fog_air.glsl
// Дым: `x` — густота, `y` — свежесть, то есть как недавно его выбросил луч.
uniform sampler2D smoke, air;
out vec4 color;

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(textureSize(smoke, 0));
    vec2 flow = texture(air, uv).xy;
    // Громче — облако раздувается, тише — сжимается обратно, в ту же долю секунды.
    flow.y += (uv.y - 0.5) * now.surge * 1.3;
    vec2 from = uv - now.step_ * flow * vec2(1.0 / now.aspect, 1);
    // За краем дыма нет: иначе крайняя строка тянулась бы внутрь полосами.
    vec2 old = texture(smoke, from).xy * ramp(-0.01, 0.03, from.y) * ramp(-0.01, 0.03, 1.0 - from.y);
    old *= exp(-now.step_ * vec2(mix(1.7, 0.5, now.level), 3.2));

    float wave = curve(waves, 0, points, uv.x), gap = abs(uv.y - 0.5 + wave * 0.41);
    // Источник неровный, иначе вместо клубов получилась бы ровная лента.
    vec2 p = vec2(uv.x * now.aspect, uv.y);
    float clump = ramp(0.32, 0.72, puffs(p * 4.5 + vec2(-now.time * 1.3, now.time * 1.1), 3));
    float fresh = exp(-gap * gap * 130.0) * (0.12 + clump) * (now.level * 6.0 + now.hit * 9.0) * now.presence;
    old += now.step_ * fresh * vec2(1.0, 1.5);
    color = vec4(min(old, vec2(1.6, 1.2)), 0, 0);
}
