vec3 shape(Figure f, vec4 u, float time, float voice, float beat) {
    // Копии в ряду отражены через одну.
    int copy = int(fract(u.w * 61.7 + u.x * 13.3) * float(f.copies));
    time += f.seed;
    vec3 p;
    switch (f.kind) {
    case 0: p = bloom(f, u); break;
    case 1: p = knot(f, u); break;
    case 2: p = urchin(f, u); break;
    case 3: p = mandala(f, u, time); break;
    case 4: p = galaxy(f, u, time); break;
    case 5: p = helix(f, u, time); break;
    case 6: p = crystal(f, u, time); break;
    case 7: p = loops(f, u, time); break;
    case 8: p = flower(f, u, time); break;
    case 9: p = heart(f, u, beat); break;
    case 10: p = butterfly(f, u, time, voice); break;
    case 11: p = starry(f, u); break;
    case 12: p = comets(f, u, time); break;
    case 13: p = tornado(f, u, time); break;
    case 15: p = tesseract(f, u, time); break;
    case 16: p = lattice(f, u, time); break;
    case 17: p = gyroid(f, u, time); break;
    case 18: p = braid(f, u, time); break;
    case 19: p = globe(f, u, time); break;
    case 20: p = nebula(f, u, time); break;
    case 21: p = mass(f, u, time); break;
    case 22: p = sheets(f, u, time); break;
    case 23: p = streams(f, u, time); break;
    case 24: p = grid(f, u, time); break;
    case 25: p = dust(f, u, time); break;
    case 26: p = tunnel(f, u, time); break;
    default: p = rings(f, u, time); break;
    }
    if ((copy & 1) != 0) { p.x = -p.x; }
    p *= f.size;
    p.x += (float(copy) - 0.5 * float(f.copies - 1)) * f.gap;
    return p;
}
