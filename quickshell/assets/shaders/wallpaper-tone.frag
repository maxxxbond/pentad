#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 shadow;
    vec4 low;
    vec4 mid;
    vec4 high;
    vec4 light;
    vec4 positions;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 texel = texture(source, qt_TexCoord0);
    vec3 rgb = texel.rgb / max(texel.a, 0.000001);
    float y = floor(clamp(dot(rgb, vec3(0.299, 0.587, 0.114)), 0.0, 1.0) * 255.0 + 0.5) / 255.0;
    vec3 tone = mix(shadow.rgb, low.rgb, clamp(y / positions.x, 0.0, 1.0));
    tone = mix(tone, mid.rgb, clamp((y - positions.x) / (positions.y - positions.x), 0.0, 1.0));
    tone = mix(tone, high.rgb, clamp((y - positions.y) / (positions.z - positions.y), 0.0, 1.0));
    tone = mix(tone, light.rgb, clamp((y - positions.z) / (1.0 - positions.z), 0.0, 1.0));
    fragColor = vec4(tone * texel.a, texel.a) * qt_Opacity;
}
