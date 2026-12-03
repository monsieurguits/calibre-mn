import Foundation
import simd

/// Une mesure tirée d'une image de la caméra.
struct Reading {
    let cct: Double        // température de couleur corrélée, en kelvins
    let duv: Double        // écart au locus de Planck : > 0 = vert, < 0 = magenta
    let x: Double          // chromaticité CIE xy
    let y: Double
    let luminance: Double  // luminance relative (Y / (durée × ISO)), unité arbitraire
    let clipped: Bool      // pixels saturés : mesure faussée
    let tooDark: Bool      // signal trop faible

    /// Teinte relative à D65 (dont le Duv vaut environ +0,0033) : 0 = même teinte que D65.
    var tint: Double { duv - 0.0033 }
}

enum ColorMath {
    /// Table sRGB 8 bits -> valeur linéaire.
    static let lut: [Double] = (0...255).map { i in
        let c = Double(i) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    /// sRGB linéaire (D65) -> XYZ.
    static func xyz(_ l: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(0.4124564 * l.x + 0.3575761 * l.y + 0.1804375 * l.z,
              0.2126729 * l.x + 0.7151522 * l.y + 0.0721750 * l.z,
              0.0193339 * l.x + 0.1191920 * l.y + 0.9503041 * l.z)
    }

    /// Approximation de McCamy.
    static func cct(x: Double, y: Double) -> Double {
        let n = (x - 0.3320) / (0.1858 - y)
        return 449 * n * n * n + 3525 * n * n + 6823.3 * n + 5520.33
    }

    /// Coordonnées CIE 1960 uv.
    static func uv(x: Double, y: Double) -> (Double, Double) {
        let d = -2 * x + 12 * y + 3
        return (4 * x / d, 6 * y / d)
    }

    /// Locus de Planck en uv (Krystek 1985, valable 1000–15000 K).
    static func planckUV(_ t: Double) -> (Double, Double) {
        let u = (0.860117757 + 1.54118254e-4 * t + 1.28641212e-7 * t * t)
              / (1 + 8.42420235e-4 * t + 7.08145163e-7 * t * t)
        let v = (0.317398726 + 4.22806245e-5 * t + 4.20481691e-8 * t * t)
              / (1 - 2.89741816e-5 * t + 1.61456053e-7 * t * t)
        return (u, v)
    }

    static func duv(x: Double, y: Double, cct t: Double) -> Double {
        let (u, v) = uv(x: x, y: y)
        let (ut, vt) = planckUV(min(max(t, 1000), 15000))
        let d = ((u - ut) * (u - ut) + (v - vt) * (v - vt)).squareRoot()
        return v >= vt ? d : -d
    }

    /// Colonnes = XYZ des primaires sRGB pleines (blanc D65 de luminance 1).
    static let srgbPrimaries = simd_double3x3(columns: (
        SIMD3(0.4124564, 0.2126729, 0.0193339),
        SIMD3(0.3575761, 0.7151522, 0.1191920),
        SIMD3(0.1804375, 0.0721750, 0.9503041)))

    /// Matrice caméra -> XYZ calculée à partir des mesures des patchs rouge, vert et bleu
    /// affichés par un écran de référence fidèle au sRGB.
    static func calibrationMatrix(r: SIMD3<Double>, g: SIMD3<Double>, b: SIMD3<Double>) -> simd_double3x3? {
        let c = simd_double3x3(columns: (r, g, b))
        guard abs(c.determinant) > 1e-12 else { return nil }
        return srgbPrimaries * c.inverse
    }

    /// Moindres carrés sur rouge, vert, bleu et blanc : M = (Σ t·cᵀ)(Σ c·cᵀ)⁻¹.
    static func calibrationMatrix(r: SIMD3<Double>, g: SIMD3<Double>, b: SIMD3<Double>, w: SIMD3<Double>) -> simd_double3x3? {
        let p = srgbPrimaries
        let pairs = [(p.columns.0, r), (p.columns.1, g), (p.columns.2, b),
                     (p.columns.0 + p.columns.1 + p.columns.2, w)]
        var a = simd_double3x3(0)
        var bb = simd_double3x3(0)
        for (t, c) in pairs {
            a += simd_double3x3(columns: (t * c.x, t * c.y, t * c.z))
            bb += simd_double3x3(columns: (c * c.x, c * c.y, c * c.z))
        }
        guard abs(bb.determinant) > 1e-15 else { return nil }
        return a * bb.inverse
    }

    static func reading(linear l: SIMD3<Double>, matrix: simd_double3x3? = nil, exposureFactor f: Double, clipped: Bool) -> Reading? {
        let X = matrix.map { $0 * l } ?? xyz(l)
        let s = X.x + X.y + X.z
        guard s > 1e-6 else { return nil }
        let x = X.x / s, y = X.y / s
        let t = cct(x: x, y: y)
        return Reading(cct: t,
                       duv: duv(x: x, y: y, cct: t),
                       x: x, y: y,
                       luminance: f > 0 ? X.y / f : 0,
                       clipped: clipped,
                       tooDark: X.y < 0.02)
    }
}

enum Advice {
    static func cctLabel(_ t: Double) -> String {
        if t < 6300 { return "Trop chaud" }
        if t > 6700 { return "Trop froid" }
        return "Proche de D65"
    }

    static func tintLabel(_ d: Double) -> String {
        if d > 0.003 { return "dominante verte" }
        if d < -0.003 { return "dominante magenta" }
        return "neutre"
    }

    static func whitePoint(_ r: Reading) -> String {
        var parts: [String] = []
        if r.cct < 6300 {
            parts.append("Montez la température du moniteur (ou baissez le rouge).")
        } else if r.cct > 6700 {
            parts.append("Baissez la température du moniteur (ou baissez le bleu).")
        }
        if r.tint > 0.003 {
            parts.append("Baissez légèrement le vert.")
        } else if r.tint < -0.003 {
            parts.append("Montez légèrement le vert.")
        }
        return parts.isEmpty ? "Point blanc dans la cible. Passez aux mires." : parts.joined(separator: " ")
    }
}
