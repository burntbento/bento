#version 460 core

in vec4 outColor;
in vec2 outUv;
out vec4 fColor;

uniform sampler2D t;

void main() {
    vec2 size = vec2(textureSize(t, 0));

    vec2 c = outUv * 2.0 - 1.0;
    c *= 1.0 + vec2(c.y * c.y, c.x * c.x) * vec2(0.03, 0.04);
    vec2 p = c * 0.5 + 0.5;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0) {
        fColor = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }

    vec2 shift = vec2(1.5 / size.x, 0.0);
    vec3 rgb = vec3(texture(t, p + shift).r,
                    texture(t, p).g,
                    texture(t, p - shift).b);

    rgb *= 0.8 + 0.2 * sin(p.y * size.y * 6.2831853 / 3.0);

    vec2 v = p * (1.0 - p);
    rgb *= pow(clamp(v.x * v.y * 16.0, 0.0, 1.0), 0.25);

    fColor = vec4(rgb * 1.15, 1.0) * outColor;
}
