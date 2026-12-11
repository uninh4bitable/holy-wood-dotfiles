#version 440

// Symbiote for the system tray: the motion of the power-profile liquid (symbiote.frag) drawn like
// the bar's dim workspace lights: the theme colour, faint and blurred, over the surface's glass.
//
// The liquid is one implicit surface: every part adds to a single scalar field and the outline is
// the field's iso-contour (blurred a few pixels), so parts never show their own edges. Where two
// contributions approach, their sum rises between them and grows a neck; as they part, the neck
// thins. The outline, the density and the ink mask all come from that one field.
//
// Work happens in track space: u runs along the direction of travel (x for the tray icons, y for
// menu rows), v across it. Contributions:
//  - the trailing body, a lens spread over the slot, pooled a little toward the pointer;
//  - the leading mass, drawn out toward the new slot; volume moves from the body into it as they
//    part, and back as the body catches up, so the total stays roughly constant;
//  - a bridge along the path between them, which keeps them joined as it thins;
//  - filaments rooted inside the body that reach ahead, strong at the root and weak at the tip,
//    so they taper and blend into the surface instead of sitting on it.
// The same shader runs as two passes around natively drawn content: the liquid beneath it, and an
// ink pass above it that turns the content's pixels black inside the same outline.
//
// All motion comes from springs in QML; this shader only runs when a uniform changes.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 areaSize;      // item size in pixels
    float vertical;     // 1: travel along y (menu rows), 0: along x (tray icons)
    float trackOrigin;  // pixel position of track coordinate 0 along the travel axis
    float crossMid;     // centre line of the slots across the travel axis
    float seedCross;    // where the liquid emerges and retracts across the axis (the pointer)
    float halfAlong;    // half extent of a slot along the travel axis; the liquid's half thickness
    float halfCross;    // half extent of a slot across it
    float spacing;      // typical distance between slot centres
    float grow;         // 0 retracted, 1 at rest
    float bodyU;        // the trailing body
    float leadU;        // the leading mass
    float leadSpeed;    // its speed in pixels per second: a fast drop stays narrow and long
    float drain;        // 0..1, lagging the gap: how much volume has moved into the leading mass
    float settle;       // 0..1, lagging the drain: how spread out the mass still is where it landed
    float pool;         // where the mass gathers across the axis, relative to crossMid
    vec4 tipU;          // xyz: filament tips
    vec4 ctrlU;         // x: bend of the bridge; yzw: bends of the filaments, lagging behind
    vec4 baseColor;     // theme primary: the body of the liquid
    vec4 accentColor;   // theme secondary: its highlights
    float inkPass;      // 1: ink over the content texture instead of drawing the liquid
    float aa;
};

layout(binding = 1) uniform sampler2D content;

const float T = 0.5;            // iso level
const float BLUR = 4.0;         // reach of the blurred edge outside the outline, in pixels
const float THICK = 0.454;      // iso half extent of a unit mass, as a fraction of its kernel radius
const float WIDE = 0.674;       // same across the axis, where the kernel falls off with the 4th power

// Per filament: root across the body's width, sideways drift of the tip, bow of the path.
// Uneven on purpose, and all bowed to one side, so they read as one flow.
const vec3 ANCHOR = vec3(-0.55, 0.30, 0.02);
const vec3 DRIFT  = vec3(-0.35, 0.45, -0.15);
const vec3 BOW    = vec3(0.50, 0.85, 0.30);

// Compact, smooth falloff on a squared normalised distance: 1 at the centre, 0 from 1 outward.
float kern(float e) {
    float t = max(1.0 - e, 0.0);
    return t * t * t;
}

// A lens-shaped mass at c: radius ru along the axis, rvNeg / rvPos across it on either side.
// Blunt ends at rest (round = 0); rounder, drop-like, as it is pulled (round = 1).
float lens(vec2 q, vec2 c, float ru, float rvNeg, float rvPos, float m, float round) {
    vec2 d = q - c;
    float a = d.x / ru;
    float b = abs(d.y) / (d.y < 0.0 ? rvNeg : rvPos);
    float b2 = b * b;
    // Both profiles meet the iso level at the same width, so rounding never shrinks it.
    return m * kern(a * a + mix(b2 * b2, b2 * 0.454, round));
}

// Field of a segment whose radius and strength change from a to b.
float segment(vec2 q, vec2 a, vec2 b, float ra, float rb, float ma, float mb) {
    vec2 ab = b - a;
    float t = clamp(dot(q - a, ab) / max(dot(ab, ab), 1e-4), 0.0, 1.0);
    float r = mix(ra, rb, t);
    vec2 e = (q - a - ab * t) / r;
    return mix(ma, mb, t) * kern(dot(e, e));
}

vec2 bezier(vec2 a, vec2 c, vec2 b, float t) {
    float u = 1.0 - t;
    return u * u * a + 2.0 * u * t * c + t * t * b;
}

// A curved path as three segments; the strongest piece wins, so joints add nothing extra.
float path(vec2 q, vec2 a, vec2 c, vec2 b, float ra, float rb, float ma, float mb) {
    vec2 lo = min(min(a, b), c) - vec2(max(ra, rb));
    vec2 hi = max(max(a, b), c) + vec2(max(ra, rb));
    if (any(lessThan(q, lo)) || any(greaterThan(q, hi))) return 0.0;
    vec2 p0 = a;
    vec2 p1 = bezier(a, c, b, 1.0 / 3.0);
    vec2 p2 = bezier(a, c, b, 2.0 / 3.0);
    float r1 = mix(ra, rb, 1.0 / 3.0), r2 = mix(ra, rb, 2.0 / 3.0);
    float m1 = mix(ma, mb, 1.0 / 3.0), m2 = mix(ma, mb, 2.0 / 3.0);
    float f = segment(q, p0, p1, ra, r1, ma, m1);
    f = max(f, segment(q, p1, p2, r1, r2, m1, m2));
    return max(f, segment(q, p2, b, r2, rb, m2, mb));
}

float field(vec2 q) {
    float r = halfAlong;
    float g = clamp(grow, 0.0, 1.0);
    // Emerges from, and withdraws toward, the pointer; spreads over the slot at rest.
    float v = mix(seedCross, crossMid, g);
    float ru = r / THICK;
    float rv = max(halfCross - r * 0.25, r) / WIDE;

    float gap = abs(leadU - bodyU);
    float e = smoothstep(0.0, 0.8, gap / spacing);   // how far the mass is pulled apart
    float dir = leadU >= bodyU ? 1.0 : -1.0;

    // Volume moves from the body into the leading mass after they part, and back as they meet:
    // the leading edge reaches out thin first while the body stays full and attached.
    // The body keeps its thickness and gives up width, so it gathers in instead of thinning to a
    // sheet, and it sags toward the neck it is dragged by.
    float mT = mix(1.0, 0.80, drain) * grow;
    float mL = mix(0.58, 0.86, drain) * e * grow;
    // Width goes first: the body gathers toward the neck as soon as it is pulled.
    float drainT = mix(1.0, 0.40, max(drain, 0.7 * e));
    // Where it has landed the mass is still spread from the pull: wider and flatter, gathering
    // in as settle runs out. The body is the landed mass once the drop has been taken back.
    float pooled = settle * (1.0 - e);
    float f = lens(q, vec2(bodyU + dir * r * 0.35 * drain, v + pool * 0.5),
                   ru * mix(1.0, 1.15, drain) * (1.0 - 0.16 * pooled),
                   rv * drainT * 0.95 * (1.0 + 0.14 * pooled),
                   rv * drainT * 1.05 * (1.0 + 0.14 * pooled), mT, drain * 0.5);
    // It gathers a little thicker under the pointer, and draws that in as it drains.
    f += lens(q, vec2(bodyU, v + pool * drainT), ru * 1.05, rv * 0.30 * drainT, rv * 0.30 * drainT,
              0.16 * grow * (1.0 - e), 0.0);
    if (e <= 0.0) return f;

    // A moving drop is long and narrow; it spreads over the slot as it slows down.
    float spread = drain / (1.0 + leadSpeed / 260.0);
    // It lands spread a little wider than it will rest, and flatter.
    float land = 1.0 + 0.14 * settle * drain;
    f += lens(q, vec2(leadU, v + pool * 0.3), ru * mix(1.2, 1.0, spread) / land,
              rv * mix(0.42, 0.92, spread) * land, rv * mix(0.42, 1.0, spread) * land, mL,
              1.0 - spread);

    // A sticky neck keeps both joined: broad where it clings to each mass, thinning in the
    // middle as it stretches (its volume is spread over a longer length), and sagging sideways.
    vec2 a = vec2(bodyU, v + pool * 0.5);
    vec2 b = vec2(leadU, v + pool * 0.3);
    // Its middle lags behind, kept between the two ends so it never doubles back.
    float cu = clamp(ctrlU.x, min(a.x, b.x), max(a.x, b.x));
    vec2 c = vec2(cu, 0.5 * (a.y + b.y) + clamp(gap * 0.14, 0.0, r));
    vec2 mid = bezier(a, c, b, 0.5);
    float thin = clamp(spacing / max(gap, 1.0), 0.0, 1.0);
    float rMid = ru * mix(0.24, 0.52, thin);
    float mNeck = 0.66 * e * grow;
    f += path(q, a, mix(a, c, 0.5), mid, ru * 0.85, rMid, mNeck, mNeck * 0.8);
    f += path(q, mid, mix(c, b, 0.5), b, rMid, ru * 0.85, mNeck * 0.8, mNeck);

    // Filaments pulled out of the body around the neck, reaching ahead of the drop. They are the
    // first to reach and the first to be drawn back in as the volume follows.
    float wT = rv * WIDE * drainT;
    for (int i = 0; i < 3; i++) {
        float reach = (tipU[i] - bodyU) * dir;
        float pres = smoothstep(6.0, 26.0, reach) * (1.0 - 0.8 * drain) * grow;
        if (pres <= 0.0) continue;
        // Sideways travel is a fraction of the filament's own length, so a short one stays a
        // bump on the surface instead of a horn.
        float side = min(reach * 0.25, r);
        vec2 ra = vec2(bodyU + dir * r * 0.2, v + pool * 0.5 + ANCHOR[i] * wT * 0.35);
        vec2 rb = vec2(tipU[i], ra.y + DRIFT[i] * side);
        float cu = clamp(ctrlU[i + 1], min(ra.x, rb.x), max(ra.x, rb.x));
        vec2 rc = vec2(mix(0.5 * (ra.x + rb.x), cu, 0.6), 0.5 * (ra.y + rb.y) + BOW[i] * side);
        f += path(q, ra, rc, rb, r * 1.1, r * 0.6, 0.9 * pres, 0.55 * pres);
    }
    // A slow, uneven ripple of the rim, set by where the liquid is: still at rest.
    float phase = bodyU * 0.09 + leadU * 0.05;
    return f * (1.0 + 0.035 * sin(q.y * 0.13 + phase) * sin(q.y * 0.047 - phase * 0.7));
}

vec2 track(vec2 p) {
    return vertical > 0.5 ? vec2(p.y - trackOrigin, p.x) : vec2(p.x - trackOrigin, p.y);
}

// The field has compact support: beyond the parts and one kernel radius it is zero.
bool outside(vec2 q) {
    float lo = min(min(min(bodyU, leadU), min(min(tipU.x, tipU.y), tipU.z)), min(min(ctrlU.x, ctrlU.y), min(ctrlU.z, ctrlU.w)));
    float hi = max(max(max(bodyU, leadU), max(max(tipU.x, tipU.y), tipU.z)), max(max(ctrlU.x, ctrlU.y), max(ctrlU.z, ctrlU.w)));
    float margin = halfAlong / THICK + halfAlong * 2.0;
    return q.x < lo - margin || q.x > hi + margin;
}

// Signed distance to the outline, estimated from the field and its gradient (in pixel space).
// Trusted only near the outline, which is all it is used for.
float surface(vec2 q) {
    float h = 0.75;
    float f = field(q);
    vec2 grad = vec2(field(q + vec2(h, 0.0)) - f, field(q + vec2(0.0, h)) - f) / h;
    return (T - f) / max(length(grad), 1e-5);
}

// How much of the liquid is at q: a blurred version of its outline, 0 outside. The liquid and the
// ink both use it.
float veil(vec2 q) {
    float d = surface(q);
    return 1.0 - smoothstep(-BLUR * 1.75, BLUR, d);
}

// The bar's workspace lights for occupied workspaces (Workspaces.hasWindowsColor: glowPrimary at
// half alpha, drawn by blob.frag denser at the centre and fading to nothing at the rim): the
// exact colour, faint, densest where the liquid is thickest and blurred at the edge. It sits on
// the surface's own dark glass, so the shell's blur shows through the way it does on the bar.
vec4 liquidAt(vec2 p) {
    vec2 q = track(p);
    if (outside(q)) return vec4(0.0);
    float v = veil(q);
    if (v <= 0.0) return vec4(0.0);
    float dense = smoothstep(0.45, 1.05, field(q));
    float a = v * mix(0.18, 0.40, dense);
    return vec4(baseColor.rgb * a, a);
}

void main() {
    vec2 p = qt_TexCoord0 * areaSize;
    vec4 outc = vec4(0.0);
    if (grow > 0.001) {
        vec2 q = track(p);
        if (inkPass > 0.5) {
            // Eaten glyphs turn black, fading in across the soft edge. Coverage is boosted so
            // antialiased edges darken with the stems.
            float a = texture(content, qt_TexCoord0).a;
            if (a > 0.0 && !outside(q)) {
                float ink = smoothstep(0.3, 0.8, veil(q)) * min(1.0, a * 1.6);
                outc = vec4(baseColor.rgb * 0.02 * ink, ink);
            }
        } else {
            outc = liquidAt(p);
        }
    }
    fragColor = outc * qt_Opacity;
}
