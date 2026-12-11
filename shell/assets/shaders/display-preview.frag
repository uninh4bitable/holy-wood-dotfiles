#version 440

// Colour-profile preview: one landscape photo (assets/textures/profile-preview.jpg, shared by every
// card) put through the maths the display engine uses for that profile, in the same order as on
// screen: the screen-shader stage (vibrance with skin protection, contrast, gamma;
// native/mugen-display/src/color.rs, shader_source) and then the hardware colour matrix the engine
// would commit. `strength` scales every parameter's distance from neutral, so a thumbnail shows each
// profile's direction legibly; at 1.0 it is the engine's exact transform. The panel itself is seen
// through the active transform, so previews compare profiles relative to one another.
//
// The glass finish (vignette, top sheen) comes after the profile maths and is the same on every
// card, so it never changes how two profiles compare. Uniforms change only when the profile's
// parameters do, so the card is drawn once per change.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 areaSize;     // pixels
    float radius;      // corner radius, pixels
    float saturation;  // > 1 boosts through the vibrance stage; <= 1 is already in the matrix
    float contrast;
    float gamma;
    float strength;    // 1 = the engine's transform; > 1 exaggerates it in the same direction
    vec4 row0;         // hardware colour matrix, row-major
    vec4 row1;
    vec4 row2;
};

layout(binding = 1) uniform sampler2D source;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

vec3 boost(vec3 c, float sat) {
    float l = dot(c, LUMA);
    vec3 d = c - l;
    float chroma = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
    float i = dot(c, vec3(0.596, -0.274, -0.322));
    float q = dot(c, vec3(0.211, -0.523, 0.312));
    float skin = step(0.0, i) * smoothstep(0.80, 0.97, i / (length(vec2(i, q)) + 1e-4));
    float k = 1.0 + (sat - 1.0) * (1.0 - chroma) * (1.0 - 0.6 * skin);
    vec3 hi = (1.0 - l) / max(d, vec3(1e-5));
    vec3 lo = l / max(-d, vec3(1e-5));
    float kmax = min(min(min(hi.r, hi.g), hi.b), min(min(lo.r, lo.g), lo.b));
    return l + d * min(k, max(1.0, kmax));
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 px = uv * areaSize;
    vec2 half_ = areaSize * 0.5;
    vec2 q = abs(px - half_) - (half_ - radius);
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    float alpha = clamp(0.5 - edge, 0.0, 1.0);

    float sat = 1.0 + (saturation - 1.0) * strength;
    float con = 1.0 + (contrast - 1.0) * strength;
    float gam = 1.0 + (gamma - 1.0) * strength;
    vec3 r0 = vec3(1.0, 0.0, 0.0) + (row0.xyz - vec3(1.0, 0.0, 0.0)) * strength;
    vec3 r1 = vec3(0.0, 1.0, 0.0) + (row1.xyz - vec3(0.0, 1.0, 0.0)) * strength;
    vec3 r2 = vec3(0.0, 0.0, 1.0) + (row2.xyz - vec3(0.0, 0.0, 1.0)) * strength;

    vec3 c = texture(source, uv).rgb;
    if (sat > 1.001)
        c = boost(c, sat);
    c = c + (con - 1.0) * (c - 0.5) * 4.0 * c * (1.0 - c);
    c = pow(max(c, vec3(0.0)), vec3(gam));
    c = clamp(vec3(dot(r0, c), dot(r1, c), dot(r2, c)), 0.0, 1.0);

    // Glass finish: a soft vignette for depth, and a faint sheen across the top like the panel's own.
    float v = length((uv - vec2(0.5, 0.48)) * vec2(1.15, 1.0));
    c *= 1.0 - 0.30 * pow(clamp((v - 0.30) / 0.45, 0.0, 1.0), 1.6);
    float sheen = 0.07 * pow(max(0.0, 1.0 - uv.y / 0.45), 2.0);
    c += (1.0 - c) * sheen;

    fragColor = vec4(c, 1.0) * alpha * qt_Opacity;
}
