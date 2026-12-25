// Движение дыма: воздух, который толкает луч, и сам дым, который этот воздух несёт.
// Способ известен как «stable fluids»: устойчив при любом шаге времени.
// Скорость считается в высотах экрана за секунду, ось Y направлена вниз.
struct Air {
    vec2 cells;
    float step_, aspect, level, hit, surge, presence, time;
};
uniform Air now;
// Строки: нынешний луч, пять его отпечатков и толчки.
uniform sampler2D waves;
const int points = 128;
