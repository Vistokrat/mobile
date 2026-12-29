#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uProgress;
out vec4 fragColor;

void main() {
    vec2 uv = FlutterFragCoord().xy / uSize;
    float x = uv.x + 0.54 * uv.y - mix(-0.3, 1.84, uProgress);
    float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
    float rim = 1.0 - smoothstep(0.01, 0.055, edge);
    float broad = 1.0 - smoothstep(0.0, 0.29, abs(x));
    float line = 1.0 - smoothstep(0.0, 0.055, abs(x + 0.07));
    // Keep indices and pips readable. Only the very edge catches the full light.
    float alpha = (0.072 * broad + 0.048 * line) + rim * (0.32 * broad + 0.42 * line);
    vec3 light = mix(vec3(1.0, 0.98, 0.9), vec3(1.0, 0.78, 0.37), rim);
    fragColor = vec4(light * alpha, alpha);
}
