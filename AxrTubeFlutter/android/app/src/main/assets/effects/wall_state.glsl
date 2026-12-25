// «Монолит»: свет за текстом, плашка звучащего слова и сами буквы.
struct Wall {
    vec4 colors[5];
    // Свет звучащего слова: где он и насколько широк.
    vec4 light;
    vec2 size;
    float time, level, hit, glow;
};
uniform Wall s;

vec4 screen(vec2 at) { return vec4(at.x / s.size.x * 2.0 - 1.0, 1.0 - at.y / s.size.y * 2.0, 0, 1); }
vec2 corner(int id) { return vec2(id & 1, id >> 1); }
