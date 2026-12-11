#version 440

// Symbiote liquid for the power-profile and Night Light selectors.
//
// The liquid is a signed distance field in item pixels: a body that travels to the chosen
// option, a mass that swells at each option as tendril tips arrive there, and four tendrils.
// Each tendril is a quadratic Bézier from the body to its tip, swept as tapered capsules, thick
// at the body and thin at the tip. Pieces join with a smooth minimum, so they merge and pinch
// like a viscous fluid. The depth inside the field becomes a dome whose normal lights the
// surface: specular highlights, a wet rim and a glow outside the edge, in the manner of the
// workspace orbs. The label texture is composited last; its pixels turn black wherever the
// liquid covers them.
//
// All motion comes from springs in QML; this shader only runs when a uniform changes.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 areaSize;      // item size in pixels
    float midY;         // vertical centre of the options
    float radius;       // half height of a resting mass
    float halfLength;   // half the straight run of a resting mass
    float grow;         // 0 while emerging or retracting, 1 at rest
    float bodyX;        // the travelling body
    vec4 tipX;          // tendril tips
    vec4 ctrlX;         // tendril control points, lagging behind the tips
    vec4 centers;       // xyz: option centres
    float spacing;      // distance between option centres
    float selX;         // underline of the system-confirmed profile
    vec2 underline;     // underline half width, half height
    float underlineY;
    float squeeze;      // click: negative contracts, positive expands
    float pulse;        // click light, 0..1 amplitude
    float pulsePhase;   // 0..1 radius of the light ring
    float pulseX;
    float aa;
    float glowGain;     // halo and lit rim strength, 1 = full
    // Tone ramp from SymbioteSelector.qml: the crimson design turned to the theme's hue, so a
    // theme change recolours the liquid instead of leaving it crimson. rgb only, alpha is 1.
    vec4 toneCore;
    vec4 toneDeep;
    vec4 toneBody;
    vec4 toneIntense;
    vec4 toneHighlight;
    vec4 toneShadow;
    vec4 toneInk;
    vec4 toneSpec;
};

layout(binding = 1) uniform sampler2D labels;

// Tones of the liquid (crimson reference in SymbioteSelector.qml).
#define CORE      toneCore.rgb
#define DEEP      toneDeep.rgb
#define CRIMSON   toneBody.rgb
#define INTENSE   toneIntense.rgb
#define HIGHLIGHT toneHighlight.rgb
#define SHADOW    toneShadow.rgb
#define INK       toneInk.rgb

// Per tendril: vertical reach of the tip, bow of the curve, base thickness.
const vec4 TIP_Y  = vec4(-0.62, 0.50, -0.18, 0.78);
const vec4 BOW    = vec4(-1.25, 1.05, 0.50, -0.85);
const vec4 THICK  = vec4(0.62, 0.48, 0.56, 0.40);

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float capsule(vec2 p, float cx, float len, float r) {
    vec2 q = p - vec2(cx, midY);
    q.x -= clamp(q.x, -len, len);
    return length(q) - r;
}

// Segment from a (radius ra) to b (radius rb), with straight tangent sides.
float taper(vec2 p, vec2 a, vec2 b, float ra, float rb) {
    vec2 ba = b - a;
    float l2 = dot(ba, ba);
    float dr = ra - rb;
    if (l2 <= dr * dr + 1e-3)
        return min(length(p - a) - ra, length(p - b) - rb);
    vec2 pa = p - a;
    float l = sqrt(l2);
    vec2 q = vec2(abs(dot(pa, vec2(ba.y, -ba.x))) / l, dot(pa, ba) / l);
    vec2 c = vec2(sqrt(l2 - dr * dr), dr) / l;
    float k = c.x * q.y - c.y * q.x;
    float m = dot(c, q);
    if (k < 0.0) return length(q) - ra;
    if (k > c.x * l) return length(q - vec2(0.0, l)) - rb;
    return m - ra;
}

vec2 bezier(vec2 a, vec2 c, vec2 b, float t) {
    float u = 1.0 - t;
    return u * u * a + 2.0 * u * t * c + t * t * b;
}

float tendril(vec2 p, float body, float tip, float ctrl, float tipY, float bow, float thick) {
    float len = abs(tip - body);
    // Out of reach of this pixel: skip the sweep.
    float reach = max(radius * 1.6, len * 0.5 + radius * 1.6);
    if (abs(p.x - 0.5 * (body + tip)) > reach) return 1e4;

    float stretch = clamp(len / spacing, 0.0, 1.0);
    vec2 a = vec2(body, midY);
    vec2 b = vec2(tip, midY + tipY * radius * stretch);
    float lift = clamp(bow * len * 0.5, -radius * 1.15, radius * 1.15);
    vec2 c = vec2(ctrl, midY + lift);

    // A stretched tendril thins like a strand of syrup.
    float base = radius * thick * mix(1.0, 0.62, stretch) * grow;
    float point = radius * mix(thick * 0.9, 0.11, stretch) * grow;

    float d = 1e4;
    vec2 prev = a;
    float rPrev = base;
    for (int i = 1; i <= 4; i++) {
        float t = float(i) / 4.0;
        vec2 cur = bezier(a, c, b, t);
        float r = mix(base, point, t * t * (3.0 - 2.0 * t));
        d = min(d, taper(p, prev, cur, rPrev, r));
        prev = cur;
        rPrev = r;
    }
    return d;
}

float scene(vec2 p) {
    float k = radius * 0.55;
    float meanTip = 0.25 * (tipX.x + tipX.y + tipX.z + tipX.w);
    float spread = abs(meanTip - bodyX) / spacing;
    float squash = 1.0 + 0.10 * squeeze;

    // The body drains as it stretches toward its tips.
    float bodyFill = clamp(1.0 - 0.65 * spread, 0.32, 1.0);
    float d = capsule(p, bodyX, halfLength * bodyFill * grow * (1.0 - 0.08 * squeeze),
                      radius * mix(0.62, 1.0, bodyFill) * grow * squash);

    // Masses swell where the tips gather.
    for (int i = 0; i < 3; i++) {
        float c = centers[i];
        vec4 q = (tipX - vec4(c)) / (0.30 * spacing);
        vec4 w = exp(-q * q);
        float arrive = 0.25 * (w.x + w.y + w.z + w.w);
        arrive *= arrive;
        if (arrive > 0.004)
            d = smin(d, capsule(p, c, halfLength * arrive * grow, radius * mix(0.35, 0.96, arrive) * arrive * grow * squash), k);
    }

    // Tendrils fuse with a tighter blend than the masses, so each strand stays legible.
    float kt = radius * 0.28;
    d = smin(d, tendril(p, bodyX, tipX.x, ctrlX.x, TIP_Y.x, BOW.x, THICK.x), kt);
    d = smin(d, tendril(p, bodyX, tipX.y, ctrlX.y, TIP_Y.y, BOW.y, THICK.y), kt);
    d = smin(d, tendril(p, bodyX, tipX.z, ctrlX.z, TIP_Y.z, BOW.z, THICK.z), kt);
    d = smin(d, tendril(p, bodyX, tipX.w, ctrlX.w, TIP_Y.w, BOW.w, THICK.w), kt);
    return d;
}

void main() {
    vec2 p = qt_TexCoord0 * areaSize;
    float e = 0.75;
    float d = scene(p);
    vec2 g = vec2(scene(p + vec2(e, 0.0)) - d, scene(p + vec2(0.0, e)) - d) / e;
    float gl = max(length(g), 1e-4);
    vec2 outward = g / gl;

    float R = max(radius * grow, 1.0);
    float s = clamp(-d / R, 0.0, 1.0);                // depth into the liquid
    float cover = clamp(0.5 - d / max(aa, 0.5), 0.0, 1.0);

    // A rounded dome: steep at the wet edge, flat over the thick middle.
    float slope = 1.0 - s;
    slope *= slope;
    vec3 n = normalize(vec3(outward * slope, sqrt(max(1.0 - slope * slope, 0.0)) + 0.15));
    vec3 L = normalize(vec3(-0.42, -0.78, 0.62));
    vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
    float spec = pow(max(dot(n, H), 0.0), 70.0);
    float sheen = pow(max(dot(n, H), 0.0), 9.0);
    float fres = pow(1.0 - n.z, 2.5);
    float under = max(0.0, n.y) * slope;           // edges facing down sit in shadow

    // Thicker liquid holds more light.
    vec3 col = mix(DEEP, CRIMSON, smoothstep(0.0, 0.55, s));
    col = mix(col, INTENSE, 0.45 * smoothstep(0.35, 1.0, s));
    col = mix(col, CORE, 0.35 * fres * (1.0 - s));
    col = mix(col, SHADOW, 0.55 * under);
    col += HIGHLIGHT * (0.42 * mix(0.55, 1.0, glowGain) * fres * max(0.0, -n.y + 0.35));
    col += mix(HIGHLIGHT, toneSpec.rgb, 0.55) * (0.85 * spec) + HIGHLIGHT * (0.10 * sheen);

    // Click: a ring of light runs out from the pressed option through the liquid.
    float ring = length(vec2((p.x - pulseX) / max(halfLength + radius, 1.0), (p.y - midY) / max(radius, 1.0)));
    float wave = exp(-pow((ring - pulsePhase * 1.35) * 4.5, 2.0));
    col += mix(INTENSE, HIGHLIGHT, 0.6) * (pulse * (0.55 * wave + 0.18 * s));

    float alpha = mix(0.78, 0.93, smoothstep(0.0, 0.5, s)) + 0.07 * fres;
    vec4 liquid = vec4(col * alpha, alpha) * cover;

    // Glow outside the edge, like the soft halo of the workspace orbs.
    float glow = 0.30 * glowGain * exp(-max(d, 0.0) / (R * 0.42)) * grow * (1.0 - cover);
    liquid += vec4(CRIMSON * glow, glow);

    // Underline of the confirmed profile: the intense tone on the panel, ink under the liquid.
    vec2 u = abs(p - vec2(selX, underlineY)) - vec2(underline.x - underline.y, 0.0);
    float ud = length(max(u, 0.0)) + min(max(u.x, u.y), 0.0) - underline.y;
    float ua = clamp(0.5 - ud / max(aa, 0.5), 0.0, 1.0);
    vec3 ucol = mix(INTENSE, INK, cover);
    vec4 below = vec4(ucol * ua, ua) + liquid * (1.0 - ua);

    vec4 t = texture(labels, qt_TexCoord0);
    vec3 trgb = t.a > 0.0 ? t.rgb / t.a : vec3(0.0);
    // The ink follows the liquid pixel by pixel, a little ahead of its faint edge.
    float ink = smoothstep(0.15, 0.85, cover);
    vec3 tcol = mix(trgb, INK, ink);
    vec4 outc = vec4(tcol * t.a, t.a) + below * (1.0 - t.a);

    fragColor = outc * qt_Opacity;
}
