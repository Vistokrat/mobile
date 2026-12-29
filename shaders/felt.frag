#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
out vec4 fragColor;

float fibre(vec2 cell) {
    vec3 p = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

void main() {
    vec2 p = FlutterFragCoord().xy;
    vec2 uv = p / uSize;
    vec2 d = uv - vec2(0.40, 0.37);
    float beam = max(0.0, 1.0 - dot(d * vec2(1.40, 1.72), d * vec2(1.40, 1.72)));
    vec3 felt = mix(vec3(0.018, 0.126, 0.116), vec3(0.056, 0.277, 0.229), beam);
    felt += vec3(0.062, 0.104, 0.079) * beam * beam * beam;

    // Two crossing bundles of short fibres. No time uniform or per-frame noise.
    vec2 bias = vec2(p.x + p.y, p.x - p.y);
    float nap = fibre(floor(bias * vec2(0.67, 1.65))) - 0.5;
    float weft = fibre(floor(bias.yx * vec2(0.48, 1.42))) - 0.5;
    felt += (nap + weft) * vec3(0.027, 0.036, 0.029) * (0.66 + 0.34 * beam);
    fragColor = vec4(felt, 1.0);
}
