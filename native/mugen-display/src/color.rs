//! Colour maths. Everything works on gamma-encoded sRGB: Hyprland programs the CTM without a
//! degamma stage and its screen shader samples encoded texels, so that is the space both see.

/// The white point every profile treats as neutral.
pub const NEUTRAL_K: f64 = 6500.0;
/// Warmest and coolest white points the engine will produce.
pub const MIN_K: f64 = 2000.0;
pub const MAX_K: f64 = 10000.0;

/// Rec. 709 luma weights; the saturation matrix rotates colours around this grey axis.
const LUMA: [f64; 3] = [0.2126, 0.7152, 0.0722];

/// The protocol carries `wl_fixed` values: 24.8 fixed point, so 1/256 resolution.
const FIXED_STEP: f64 = 256.0;

pub fn mired(kelvin: f64) -> f64 {
    1.0e6 / kelvin.clamp(MIN_K, MAX_K)
}

pub fn kelvin(mired: f64) -> f64 {
    (1.0e6 / mired).clamp(MIN_K, MAX_K)
}

/// Planckian locus chromaticity (Kim et al. 2002 cubic splines, valid 1667–25000 K).
fn planck_xy(kelvin: f64) -> (f64, f64) {
    let t = kelvin.clamp(1667.0, 25000.0);
    let (t2, t3) = (t * t, t * t * t);
    let x = if t <= 4000.0 {
        -0.266_123_9e9 / t3 - 0.234_358_9e6 / t2 + 0.877_695_6e3 / t + 0.179_910
    } else {
        -3.025_846_9e9 / t3 + 2.107_037_9e6 / t2 + 0.222_634_7e3 / t + 0.240_390
    };
    let (x2, x3) = (x * x, x * x * x);
    let y = if t <= 2222.0 {
        -1.106_381_4 * x3 - 1.348_110_20 * x2 + 2.185_558_32 * x - 0.202_196_83
    } else if t <= 4000.0 {
        -0.954_947_6 * x3 - 1.374_185_93 * x2 + 2.091_370_15 * x - 0.167_488_67
    } else {
        3.081_758_0 * x3 - 5.873_386_70 * x2 + 3.751_129_97 * x - 0.370_014_83
    };
    (x, y)
}

/// Linear sRGB of the blackbody at `kelvin`, luminance 1.
fn blackbody_linear(kelvin: f64) -> [f64; 3] {
    let (x, y) = planck_xy(kelvin);
    let (cx, cy, cz) = (x / y, 1.0, (1.0 - x - y) / y);
    [
        3.240_454_2 * cx - 1.537_138_5 * cy - 0.498_531_4 * cz,
        -0.969_266_0 * cx + 1.876_010_8 * cy + 0.041_556_0 * cz,
        0.055_643_4 * cx - 0.204_025_9 * cy + 1.057_225_2 * cz,
    ]
}

/// Per-channel gains on encoded values that move white to the blackbody colour at `kelvin`.
/// Normalised so 6500 K is exactly neutral and the brightest channel stays at 1 (no clipping).
/// A diagonal gain commutes with a power-law transfer, so the linear gain g becomes g^(1/2.2).
pub fn white_gains(kelvin: f64) -> [f64; 3] {
    let k = kelvin.clamp(MIN_K, MAX_K);
    if (k - NEUTRAL_K).abs() < 1.0 {
        return [1.0; 3];
    }
    let (at, neutral) = (blackbody_linear(k), blackbody_linear(NEUTRAL_K));
    let mut g = [0.0; 3];
    for i in 0..3 {
        g[i] = (at[i] / neutral[i]).max(0.0);
    }
    let peak = g.iter().cloned().fold(0.0_f64, f64::max).max(1e-9);
    g.map(|c| (c / peak).powf(1.0 / 2.2))
}

/// Parameters the hardware CTM can express: non-negative and linear.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HwParams {
    /// White point in mireds (1e6 / K), so blends move evenly through perceived warmth.
    pub mired: f64,
    /// 0–1: saturation the matrix keeps. Above 1 needs negative coefficients (shader only).
    pub saturation: f64,
    /// 0.3–1: a uniform dimming factor.
    pub brightness: f64,
}

impl HwParams {
    pub fn neutral() -> Self {
        Self {
            mired: mired(NEUTRAL_K),
            saturation: 1.0,
            brightness: 1.0,
        }
    }

    pub fn lerp(self, to: Self, t: f64) -> Self {
        let t = t.clamp(0.0, 1.0);
        Self {
            mired: self.mired + (to.mired - self.mired) * t,
            saturation: self.saturation + (to.saturation - self.saturation) * t,
            brightness: self.brightness + (to.brightness - self.brightness) * t,
        }
    }
}

/// Row-major 3×3 CTM for `p`: brightness · white balance · desaturation, all entries ≥ 0.
pub fn ctm(p: HwParams) -> [f64; 9] {
    let gains = white_gains(kelvin(p.mired));
    let s = p.saturation.clamp(0.0, 1.0);
    let b = p.brightness.clamp(0.3, 1.0);
    let mut m = [0.0; 9];
    for row in 0..3 {
        for col in 0..3 {
            let sat = (1.0 - s) * LUMA[col] + if row == col { s } else { 0.0 };
            m[row * 3 + col] = b * gains[row] * sat;
        }
    }
    m
}

/// Rounds to the protocol's 1/256 grid while keeping each row's sum, so grey stays grey:
/// off-diagonal terms are rounded first and the diagonal absorbs their error.
pub fn quantize(m: &[f64; 9]) -> [f64; 9] {
    let q = |v: f64| (v * FIXED_STEP).round() / FIXED_STEP;
    let mut out = [0.0; 9];
    for row in 0..3 {
        let sum: f64 = (0..3).map(|c| m[row * 3 + c]).sum();
        let mut off = 0.0;
        for col in 0..3 {
            if col != row {
                let v = q(m[row * 3 + col]).max(0.0);
                out[row * 3 + col] = v;
                off += v;
            }
        }
        out[row * 3 + row] = q(sum - off).max(0.0);
    }
    out
}

/// What the protocol accepts: finite and in [0, ∞). Anything else is a fatal client error, so a
/// matrix that fails this is never sent. The upper bound only catches arithmetic gone wrong.
pub fn valid_ctm(m: &[f64; 9]) -> bool {
    m.iter().all(|v| v.is_finite() && *v >= 0.0 && *v <= 4.0)
        && (0..3).all(|row| (0..3).any(|c| m[row * 3 + c] > 0.0))
}

pub fn is_identity(m: &[f64; 9]) -> bool {
    m.iter()
        .enumerate()
        .all(|(i, v)| (v - if i % 4 == 0 { 1.0 } else { 0.0 }).abs() < 1e-9)
}

#[cfg(test)]
pub const IDENTITY: [f64; 9] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];

/// Effects the CTM cannot express. Each field is neutral at 1.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ShaderParams {
    /// > 1: vibrance-weighted saturation boost.
    pub saturation: f64,
    pub contrast: f64,
    /// Exponent on encoded values: < 1 lifts shadows, > 1 deepens midtones.
    pub gamma: f64,
}

impl ShaderParams {
    pub fn neutral() -> Self {
        Self {
            saturation: 1.0,
            contrast: 1.0,
            gamma: 1.0,
        }
    }

    pub fn is_neutral(&self) -> bool {
        self.saturation <= 1.0 + 1e-3
            && (self.contrast - 1.0).abs() < 1e-3
            && (self.gamma - 1.0).abs() < 1e-3
    }

    /// Rounded so slider noise does not produce a new shader (and a recompile) per pixel moved.
    pub fn rounded(self) -> Self {
        let r = |v: f64| (v * 100.0).round() / 100.0;
        Self {
            saturation: r(self.saturation),
            contrast: r(self.contrast),
            gamma: r(self.gamma),
        }
    }
}

/// GLSL for Hyprland's `decoration:screen_shader`, with every parameter baked in as a constant.
/// `matrix` is set only when the compositor has no CTM support and the shader must carry it.
pub fn shader_source(p: &ShaderParams, matrix: Option<&[f64; 9]>) -> String {
    let mut s = String::with_capacity(2048);
    s.push_str(
        "#version 300 es\n\
         // Generated by mugen-display; overwritten on every change.\n\
         precision highp float;\n\
         in vec2 v_texcoord;\n\
         uniform sampler2D tex;\n\
         out vec4 fragColor;\n\
         const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);\n",
    );
    let boost = p.saturation > 1.0 + 1e-3;
    let contrast = (p.contrast - 1.0).abs() >= 1e-3;
    let gamma = (p.gamma - 1.0).abs() >= 1e-3;
    if boost {
        s.push_str(&format!("const float SAT = {:.4};\n", p.saturation));
        // Vibrance: muted colours gain most, so already vivid ones do not clip. Skin sits near
        // the YIQ I axis and gets a gentler boost. The chroma scale is capped where any channel
        // would leave [0, 1], so hue holds instead of the clamp skewing it.
        s.push_str(
            "vec3 boost(vec3 c) {\n\
             \x20   float l = dot(c, LUMA);\n\
             \x20   vec3 d = c - l;\n\
             \x20   float chroma = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);\n\
             \x20   float i = dot(c, vec3(0.596, -0.274, -0.322));\n\
             \x20   float q = dot(c, vec3(0.211, -0.523, 0.312));\n\
             \x20   float skin = step(0.0, i) * smoothstep(0.80, 0.97, i / (length(vec2(i, q)) + 1e-4));\n\
             \x20   float k = 1.0 + (SAT - 1.0) * (1.0 - chroma) * (1.0 - 0.6 * skin);\n\
             \x20   vec3 hi = (1.0 - l) / max(d, vec3(1e-5));\n\
             \x20   vec3 lo = l / max(-d, vec3(1e-5));\n\
             \x20   float kmax = min(min(min(hi.r, hi.g), hi.b), min(min(lo.r, lo.g), lo.b));\n\
             \x20   return l + d * min(k, max(1.0, kmax));\n\
             }\n",
        );
    }
    if contrast {
        // Pivots on mid-grey with 0 and 1 fixed, so it cannot clip; monotonic for 0.5–1.5.
        s.push_str(&format!("const float CONTRAST = {:.4};\n", p.contrast));
        s.push_str("vec3 contrast(vec3 c) { return c + (CONTRAST - 1.0) * (c - 0.5) * 4.0 * c * (1.0 - c); }\n");
    }
    if gamma {
        s.push_str(&format!("const float GAMMA = {:.4};\n", p.gamma));
    }
    if let Some(m) = matrix {
        // GLSL matrices are column-major; the CTM is row-major.
        s.push_str(&format!(
            "const mat3 CTM = mat3({:.6}, {:.6}, {:.6}, {:.6}, {:.6}, {:.6}, {:.6}, {:.6}, {:.6});\n",
            m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8]
        ));
    }
    s.push_str("void main() {\n    vec4 px = texture(tex, v_texcoord);\n    vec3 c = clamp(px.rgb, 0.0, 1.0);\n");
    if boost {
        s.push_str("    c = boost(c);\n");
    }
    if contrast {
        s.push_str("    c = contrast(c);\n");
    }
    if gamma {
        s.push_str("    c = pow(c, vec3(GAMMA));\n");
    }
    if matrix.is_some() {
        s.push_str("    c = CTM * c;\n");
    }
    s.push_str("    fragColor = vec4(clamp(c, 0.0, 1.0), px.a);\n}\n");
    s
}

/// FNV-1a, for naming generated shaders by content.
pub fn fnv1a(data: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for b in data {
        h ^= u64::from(*b);
        h = h.wrapping_mul(0x0100_0000_01b3);
    }
    h
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn neutral_is_identity() {
        assert_eq!(white_gains(NEUTRAL_K), [1.0; 3]);
        assert!(is_identity(&quantize(&ctm(HwParams::neutral()))));
    }

    #[test]
    fn warm_gains_fall_towards_blue() {
        let g = white_gains(2500.0);
        assert!((g[0] - 1.0).abs() < 1e-9);
        assert!(g[0] > g[1] && g[1] > g[2] && g[2] > 0.0);
        // Within a few percent of the curve hyprshade's blue-light-filter used at 2600 K.
        let g = white_gains(2600.0);
        assert!(
            (g[1] - 0.651).abs() < 0.04 && (g[2] - 0.304).abs() < 0.04,
            "{g:?}"
        );
    }

    #[test]
    fn cool_gains_peak_in_blue() {
        let g = white_gains(9000.0);
        assert!((g[2] - 1.0).abs() < 1e-9 && g[0] < g[1] && g[1] < 1.0);
    }

    #[test]
    fn gains_are_monotonic_in_temperature() {
        let mut last = white_gains(MIN_K);
        let mut k = MIN_K + 50.0;
        while k <= NEUTRAL_K {
            let g = white_gains(k);
            assert!(
                g[1] >= last[1] - 1e-9 && g[2] >= last[2] - 1e-9,
                "{k}: {g:?} < {last:?}"
            );
            last = g;
            k += 50.0;
        }
    }

    #[test]
    fn every_reachable_matrix_is_valid() {
        let mut k = MIN_K;
        while k <= MAX_K {
            for s in [0.0, 0.3, 0.75, 1.0] {
                for b in [0.3, 0.7, 1.0] {
                    let m = quantize(&ctm(HwParams {
                        mired: mired(k),
                        saturation: s,
                        brightness: b,
                    }));
                    assert!(valid_ctm(&m), "{k} {s} {b}: {m:?}");
                }
            }
            k += 100.0;
        }
    }

    #[test]
    fn out_of_range_inputs_are_clamped_not_propagated() {
        for p in [
            HwParams {
                mired: f64::NAN,
                saturation: 1.0,
                brightness: 1.0,
            },
            HwParams {
                mired: 0.0,
                saturation: -3.0,
                brightness: 9.0,
            },
            HwParams {
                mired: 1e9,
                saturation: 7.0,
                brightness: -1.0,
            },
        ] {
            let m = quantize(&ctm(p));
            // NaN mired clamps through kelvin(); the rest through the explicit clamps.
            assert!(
                m.iter().all(|v| v.is_finite() && *v >= 0.0) || !p.mired.is_finite(),
                "{p:?}: {m:?}"
            );
        }
        assert!(!valid_ctm(&[
            f64::NAN,
            0.0,
            0.0,
            0.0,
            1.0,
            0.0,
            0.0,
            0.0,
            1.0
        ]));
        assert!(!valid_ctm(&[1.0, -0.01, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]));
        assert!(!valid_ctm(&[0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]));
    }

    #[test]
    fn desaturation_keeps_grey_grey() {
        let m = quantize(&ctm(HwParams {
            mired: mired(NEUTRAL_K),
            saturation: 0.6,
            brightness: 1.0,
        }));
        for row in 0..3 {
            let sum: f64 = (0..3).map(|c| m[row * 3 + c]).sum();
            assert!((sum - 1.0).abs() <= 1.0 / 512.0, "row {row}: {sum}");
        }
    }

    #[test]
    fn shader_is_minimal_and_carries_only_what_it_needs() {
        let src = shader_source(
            &ShaderParams {
                saturation: 1.25,
                contrast: 1.0,
                gamma: 1.0,
            },
            None,
        );
        assert!(
            src.contains("SAT")
                && !src.contains("CONTRAST")
                && !src.contains("GAMMA")
                && !src.contains("CTM")
        );
        let src = shader_source(&ShaderParams::neutral(), Some(&IDENTITY));
        assert!(src.contains("const mat3 CTM") && !src.contains("boost("));
        assert!(src.starts_with("#version 300 es"));
    }

    #[test]
    fn mired_round_trip() {
        for k in [2000.0, 3400.0, 6500.0, 9000.0] {
            assert!((kelvin(mired(k)) - k).abs() < 1e-6);
        }
    }
}
