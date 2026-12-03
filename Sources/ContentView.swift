import SwiftUI
import simd

struct ContentView: View {
    var body: some View {
        TabView {
            WhitePointView()
                .tabItem { Label("Point blanc", systemImage: "sun.max") }
            UniformityView()
                .tabItem { Label("Uniformité", systemImage: "square.grid.3x3") }
            CalibrationView()
                .tabItem { Label("Étalonnage", systemImage: "scope") }
            GuideView()
                .tabItem { Label("Guide", systemImage: "list.number") }
        }
    }
}

// MARK: - Visée

struct Viewfinder: View {
    @EnvironmentObject var meter: CameraMeter

    var body: some View {
        ZStack {
            CameraPreview(session: meter.session)
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(red: 0.78, green: 0.06, blue: 0.18), lineWidth: 2)
                .frame(width: 90, height: 90)
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct Warnings: View {
    let r: Reading

    var body: some View {
        if r.clipped {
            Label("Saturation : reverrouillez l'exposition ou éloignez l'iPhone.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else if r.tooDark {
            Label("Signal trop faible : visez un patch clair.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

// MARK: - Point blanc

struct WhitePointView: View {
    @EnvironmentObject var meter: CameraMeter
    @AppStorage("refLum") private var refLum: Double = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Viewfinder()
                    Text(meter.status).font(.footnote).foregroundStyle(.secondary)
                    Label(meter.isCalibrated ? "Caméra étalonnée" : "Caméra non étalonnée : voir l'onglet Étalonnage",
                          systemImage: meter.isCalibrated ? "checkmark.seal.fill" : "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(meter.isCalibrated ? .green : .orange)

                    if let r = meter.live {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(Int(r.cct.rounded())) K")
                                .font(.system(size: 56, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Spacer()
                            Text(Advice.cctLabel(r.cct)).font(.headline)
                        }
                        Text("Cible : 6500 K · écart \(Int((r.cct - 6500).rounded())) K")
                            .foregroundStyle(.secondary)
                        Text("Teinte par rapport à D65 : \(String(format: "%+.4f", r.tint)), \(Advice.tintLabel(r.tint))")
                        Text(Advice.whitePoint(r)).font(.headline)

                        if meter.exposureLocked {
                            Divider()
                            if refLum > 0 {
                                let pct = r.luminance / refLum * 100
                                Text("Luminosité : \(Int(pct.rounded())) % de la référence")
                                    .font(.title3.bold())
                                Text(abs(pct - 100) <= 5 ? "Dans la tolérance (± 5 %)."
                                     : pct > 100 ? "Plus lumineux que la référence : baissez la luminosité."
                                     : "Moins lumineux que la référence : montez la luminosité.")
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Indice de luminosité : \(String(format: "%.2f", r.luminance))")
                                    .font(.title3.bold())
                                Text("Quand la luminosité vous convient, mémorisez-la : les prochaines séances viseront la même.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Warnings(r: r)
                    }

                    Button {
                        meter.lockExposure()
                    } label: {
                        Text("Verrouiller l'exposition sur ce patch").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    if meter.exposureLocked, let r = meter.live, !r.clipped, !r.tooDark {
                        Button {
                            refLum = r.luminance
                        } label: {
                            Text("Mémoriser cette luminosité comme référence").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }

                    Text("Mesure indicative : la caméra de l'iPhone n'est pas étalonnée comme une sonde.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Point blanc")
        }
    }
}

// MARK: - Uniformité

struct UniformityView: View {
    @EnvironmentObject var meter: CameraMeter
    @State private var zones: [Int: Reading] = [:]

    private let names = ["Haut gauche", "Haut", "Haut droite",
                         "Gauche", "Centre", "Droite",
                         "Bas gauche", "Bas", "Bas droite"]
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Viewfinder()
                    Text("Affichez le patch blanc en plein écran. Verrouillez l'exposition au centre, puis touchez chaque zone en plaçant l'iPhone devant elle, toujours à la même distance.")
                        .font(.callout)
                    if !meter.exposureLocked {
                        Text("Verrouillez d'abord l'exposition dans l'onglet Point blanc.")
                            .foregroundStyle(.orange)
                    }

                    LazyVGrid(columns: cols, spacing: 8) {
                        ForEach(0..<9, id: \.self) { i in
                            Button {
                                if let r = meter.live { zones[i] = r }
                            } label: {
                                VStack(spacing: 4) {
                                    Text(names[i]).font(.caption)
                                    Text(cellText(i)).font(.headline).monospacedDigit()
                                }
                                .frame(maxWidth: .infinity, minHeight: 72)
                                .background(cellColor(i), in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                            .disabled(!meter.exposureLocked)
                        }
                    }

                    Text("Écart de luminosité et de température par rapport au centre. Au-delà de 10 % ou 200 K, l'écran est inégal : évitez de juger les couleurs près de ces zones.")
                        .font(.footnote).foregroundStyle(.secondary)

                    Button("Effacer les mesures", role: .destructive) { zones = [:] }
                }
                .padding()
            }
            .navigationTitle("Uniformité")
        }
    }

    private func cellText(_ i: Int) -> String {
        guard let r = zones[i] else { return "—" }
        guard i != 4, let c = zones[4], c.luminance > 0 else { return "\(Int(r.cct.rounded())) K" }
        let pct = (r.luminance / c.luminance - 1) * 100
        let dk = Int((r.cct - c.cct).rounded())
        return String(format: "%+.0f %%  %+ld K", pct, dk)
    }

    private func cellColor(_ i: Int) -> Color {
        guard let r = zones[i] else { return Color.gray.opacity(0.18) }
        guard i != 4, let c = zones[4], c.luminance > 0 else { return Color.gray.opacity(0.35) }
        let pct = abs(r.luminance / c.luminance - 1) * 100
        let dk = abs(r.cct - c.cct)
        if pct > 10 || dk > 200 { return Color.red.opacity(0.45) }
        if pct > 5 || dk > 100 { return Color.orange.opacity(0.4) }
        return Color.green.opacity(0.3)
    }
}

// MARK: - Étalonnage

struct CalibrationView: View {
    @EnvironmentObject var meter: CameraMeter
    @State private var samples: [Int: SIMD3<Double>] = [:]
    @State private var result: String?
    @State private var measuring: Int?
    @State private var clipped = false

    private let patches: [(String, Color)] = [("Blanc 255", .white), ("Rouge", .red), ("Vert", .green), ("Bleu", .blue)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Viewfinder()
                    Label(meter.isCalibrated ? "Caméra étalonnée" : "Caméra non étalonnée",
                          systemImage: meter.isCalibrated ? "checkmark.seal.fill" : "exclamationmark.circle")
                        .font(.headline)
                        .foregroundStyle(meter.isCalibrated ? .green : .orange)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("À faire une fois, sur l'écran intégré du MacBook, qui sert de référence.")
                        Text("1. Coupez True Tone et la luminosité automatique. Profil couleur : celui par défaut de l'écran intégré.")
                        Text("2. Ouvrez la page de mires sur l'écran intégré, onglet Patchs de mesure, et affichez Blanc 255 en plein écran.")
                        Text("3. Posez l'iPhone à plat contre l'écran, au centre, puis verrouillez l'exposition (bouton en bas).")
                        Text("4. Mesurez le blanc. Sans bouger l'iPhone, appuyez sur la flèche droite du clavier pour passer au rouge, au vert puis au bleu, et mesurez chacun. Chaque mesure dure 2 secondes : ne bougez pas.")
                        Text("5. Touchez Calculer l'étalonnage.")
                    }
                    .font(.callout)

                    ForEach(0..<4, id: \.self) { i in
                        HStack {
                            Circle().fill(patches[i].1)
                                .frame(width: 24, height: 24)
                                .overlay(Circle().stroke(Color.gray, lineWidth: 1))
                            Text(patches[i].0)
                            Spacer()
                            if measuring == i {
                                ProgressView()
                            } else if samples[i] != nil {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                            Button("Mesurer") {
                                measuring = i
                                meter.sample { r, c in
                                    if let r { samples[i] = r }
                                    if c { clipped = true }
                                    measuring = nil
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(!meter.exposureLocked || measuring != nil)
                        }
                        .frame(minHeight: 44)
                    }

                    Button {
                        meter.lockExposure()
                        samples = [:]
                        result = nil
                        clipped = false
                    } label: {
                        Text("Verrouiller l'exposition (sur le blanc)").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button {
                        compute()
                    } label: {
                        Text("Calculer l'étalonnage").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(samples.count < 4 || measuring != nil)

                    if let result {
                        Text(result).font(.callout)
                    }

                    if meter.isCalibrated {
                        Button("Supprimer l'étalonnage", role: .destructive) {
                            meter.setCalibration(nil)
                            result = nil
                        }
                    }

                    Text("Après un étalonnage, mémorisez de nouveau votre luminosité de référence dans l'onglet Point blanc.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Étalonnage")
        }
    }

    private func compute() {
        guard let w = samples[0], let r = samples[1], let g = samples[2], let b = samples[3] else { return }
        if clipped {
            result = "Une mesure était saturée. Baissez la luminosité du MacBook, reverrouillez l'exposition et recommencez."
            return
        }
        // Sur un écran sain, blanc = rouge + vert + bleu (même exposition).
        let additivity = simd_length(w - (r + g + b)) / max(simd_length(w), 1e-9) * 100
        guard additivity < 35, let m = ColorMath.calibrationMatrix(r: r, g: g, b: b, w: w) else {
            result = String(format: "Mesures incohérentes (écart %.0f %%). Vérifiez que la couleur change bien sur le MacBook à chaque flèche, que l'iPhone ne bouge pas et que True Tone est coupé. Recommencez.", additivity)
            return
        }
        meter.setCalibration(m)
        let check = ColorMath.reading(linear: w, matrix: m, exposureFactor: 0, clipped: false)
        let k = Int((check?.cct ?? 0).rounded())
        let quality = additivity < 10 ? "excellente" : additivity < 20 ? "bonne" : "moyenne : refaites-la si possible"
        result = String(format: "Étalonnage enregistré. Cohérence des mesures %@ (écart %.0f %%). Contrôle : le blanc de référence se lit à %ld K (cible 6500 K).", quality, additivity, k)
    }
}

// MARK: - Guide

struct GuideView: View {
    private let steps: [(String, String)] = [
        ("Préchauffer", "Écran allumé depuis 30 minutes, True Tone, luminosité auto et Night Shift coupés."),
        ("Afficher le patch blanc", "Ouvrez la page de mires sur le Mac, onglet Patchs de mesure, puis Blanc 255 en plein écran."),
        ("Viser", "iPhone à 10–15 cm, bien parallèle à l'écran, sans ombre ni reflet. Le cadre rouge doit être entièrement dans le blanc."),
        ("Verrouiller l'exposition", "Un seul verrouillage par séance. Refaites-le si un avertissement de saturation apparaît."),
        ("Régler le point blanc", "Ajustez la température du moniteur jusqu'à environ 6500 K et une teinte neutre."),
        ("Régler la luminosité", "La première fois, réglez à l'œil puis mémorisez la référence. Les fois suivantes, revenez à 100 %."),
        ("Contrôler l'uniformité", "Mesurez les 9 zones avec le même verrouillage."),
        ("Finir avec les mires", "Gamma, noirs, blancs, neutralité et dégradés, puis créez le profil dans macOS.")
    ]

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(i + 1). \(s.0)").font(.headline)
                        Text(s.1).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Link("Ouvrir la page de mires", destination: URL(string: "https://claude.ai/artifact/TZPmWDGi7F6g7uHkmeqYX6")!)
                } footer: {
                    Text("Pour un profil ICC fiable, une sonde reste nécessaire. Cette app sert à dégrossir et à garder des réglages constants d'une séance à l'autre.")
                }
            }
            .navigationTitle("Guide")
        }
    }
}
