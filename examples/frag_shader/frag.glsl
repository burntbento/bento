#version 460 core

in vec4 outColor;
in vec2 outUv;
out vec4 fColor;

uniform sampler2D t;
uniform float uTime;

void main() {

	vec2 delta = outUv - 0.5;
	float dist = length(delta);
	float wave = sin(dist * 60.0 - uTime * 8.0);
	vec2 offset = delta / max(dist, 0.0001) * wave * 0.002;

  fColor = texture(t, outUv + offset);
}
