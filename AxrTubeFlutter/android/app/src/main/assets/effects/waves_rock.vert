#include tools.glsl
#include waves_ground.glsl
// Высоты, посчитанные в `waves_rise`.
uniform sampler2D grid;
out vec3 rock_at, rock_normal;
out float rock_tall, rock_loud, rock_away;

vec4 cell(int x, int y) { return texelFetch(grid, ivec2(x, y), 0); }

void main() {
    int x = gl_VertexID / 2, y = gl_InstanceID + (gl_VertexID & 1);
    vec4 here = cell(x, y);
    vec3 along = cell(min(x + 1, columns - 1), y).xyz - cell(max(x - 1, 0), y).xyz;
    vec3 deep = cell(x, min(y + 1, rows - 1)).xyz - cell(x, max(y - 1, 0)).xyz;
    float c = cos(w.yaw), n = sin(w.yaw), up = here.y - w.eye.y;
    rock_at = vec3(here.x, up, here.z);
    rock_normal = normalize(cross(deep, along));
    rock_loud = floor(here.w / 16.0 + 0.02) / 255.0 * 1.6;
    rock_tall = here.w - floor(here.w / 16.0 + 0.02) * 16.0;
    rock_away = length(here.xz);
    gl_Position = seen(here.x * c - here.z * n, up, here.z * c + here.x * n);
}
