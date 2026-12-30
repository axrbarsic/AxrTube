#include tools.glsl
#include waves_ground.glsl
in vec3 rock_at, rock_normal;
in float rock_tall, rock_loud, rock_away;
out vec4 color;

void main() {
    vec2 ground = vec2(w.eye.x + rock_at.x, w.eye.z + rock_at.z);
    // Мелкий камень есть только вблизи: вдали он рябил бы.
    float close = ramp(9.0, 2.0, rock_away), closer = ramp(3.6, 0.8, rock_away);
    vec2 bump = vec2(0);
#ifdef LIGHT
    closer = 0.0;
#endif
    if (close > 0.0) { bump += rough(ground, 8.0).yz * 0.045 * close; }
    if (closer > 0.0) { bump += rough(ground, 32.0).yz * 0.010 * closer; }
    vec3 normal = normalize(normalize(rock_normal) - vec3(bump.x, 0.0, bump.y));
    vec3 view = -normalize(rock_at);

    // Низкий свет сбоку: один склон горит, другой уходит в тень.
    float sun = max(dot(normal, normalize(vec3(-0.80, 0.42, 0.30))), 0.0);
    float moon = max(dot(normal, normalize(vec3(0.85, 0.40, -0.10))), 0.0);
    float graze = 1.0 - unit(dot(normal, view)), rim = graze * graze * graze * graze;
    float steep = 1.0 - normal.y, top = ramp(0.3, 2.4, rock_tall);
    float light = 0.015 + sun * (0.10 + 0.55 * sun) * (0.45 + 0.8 * top) + moon * moon * 0.20 + rim * (0.05 + 0.20 * w.energy);
    light += rock_loud * (0.12 + 1.15 * top) * (0.30 + 0.80 * sun + 0.55 * moon + 0.5 * steep);
    // В ложбинах лежит светлая дымка и плывёт.
    float low = exp(-max(rock_tall, 0.0) * 3.0);
#ifdef LIGHT
    float mist = noise(ground * 1.4 + vec2(w.time * 0.20, -w.time * 0.10));
#else
    float mist = puffs(ground * 0.7 + vec2(w.time * 0.10, -w.time * 0.05), 3);
#endif
    light += low * ramp(0.40, 0.75, mist) * (0.06 + 0.30 * w.energy);
    // Камень тёмный и зернистый: светятся гребни, звук и искры, а не вся поверхность.
    light = light * (0.22 + 0.95 * ramp(0.08, 0.75, light)) * (0.80 + 0.40 * mix(0.5, hash(floor(ground * 90.0)), closer));
    float haze = 1.0 - exp(-rock_away * rock_away * 0.0042);
    light = mix(light, 0.16 + 0.34 * w.energy + 0.2 * w.flash, haze * 0.80);
    color = vec4(light, 0, 0, 1) * ramp(reach * 0.98, reach * 0.55, rock_away);
}
