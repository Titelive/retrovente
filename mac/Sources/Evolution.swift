// Évolution d'une annonce, dans la fiche : les vues, les favoris et le prix demandé au fil des jours.
// Trois petites courbes l'une sous l'autre, sur les mêmes dates : des vues et des euros ne partagent jamais la même
// échelle. Seuls les relevés faits sont dessinés (un par jour, voir server/stats.mjs), rien n'est inventé avant.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Charts
import SwiftUI

/// Prix demandé à partir d'un jour (« histPrix » du serveur : une entrée par changement).
struct JourPrix: Hashable { let j: String; let p: Double }

extension Article {
    static func lireHistPrix(_ d: [String: Any]) -> [JourPrix] {
        (d["histPrix"] as? [[String: Any]] ?? []).compactMap { x in
            guard let j = x["j"] as? String, let p = (x["p"] as? NSNumber)?.doubleValue else { return nil }
            return JourPrix(j: j, p: p)
        }
    }
    /// Il y a des relevés à dessiner.
    var aEvolution: Bool { stats.values.contains { !$0.hist.isEmpty } }
}

private struct PointEvolution: Identifiable {
    let date: Date, valeur: Double
    var id: Date { date }
}
private struct SerieEvolution: Identifiable {
    let site: Plateforme?          // nil : le prix, commun aux deux sites
    let points: [PointEvolution]
    let couleur: Color
    var id: String { site?.rawValue ?? "prix" }
    /// Dernière valeur connue à cette date.
    func valeur(_ d: Date) -> Double? { points.last { $0.date <= d }?.valeur }
}

struct CarteEvolution: View {
    let article: Article
    /// Hauteur de chaque courbe.
    var hauteur: CGFloat = 58
    @State private var periode = 30        // jours montrés (0 : tout l'historique)
    @State private var survol: Date? = nil // jour sous le pointeur

    // MARK: Données

    private static let lecture: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH"; return f
    }()
    /// Un jour, placé à midi (jamais décalé d'un jour par le fuseau horaire).
    private static func date(_ j: String) -> Date? { lecture.date(from: j + " 12") }
    private static func texte(_ d: Date, _ modele: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = modele
        return f.string(from: d).replacingOccurrences(of: "\\b1 ", with: "1er ", options: .regularExpression)   // « 1er décembre »
    }
    private static func couleur(_ p: Plateforme) -> Color { p == .lbc ? .rrDyn(0xB23300, 0xF27B47) : .rrDyn(0x553285, 0xC9B6FF) }
    private static let couleurPrix = Color.rrDyn(0x553285, 0xC9B6FF)

    private var joursReleves: [Date] { Set(article.stats.values.flatMap { $0.hist.map(\.j) }).compactMap(CarteEvolution.date).sorted() }
    private var joursPrix: [Date] { article.histPrix.compactMap { CarteEvolution.date($0.j) } }
    /// Aujourd'hui, ou le dernier relevé d'un article vendu.
    private var fin: Date {
        let auj = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        return article.vendu ? joursReleves.last ?? auj : max(auj, joursReleves.last ?? auj)
    }
    private var premier: Date { min(joursReleves.first ?? fin, joursPrix.first ?? fin, fin) }
    private var anciennete: Int { Int((fin.timeIntervalSince(premier) / 86400).rounded()) }
    private var debut: Date {
        let voulu = periode == 0 ? premier : max(premier, fin.addingTimeInterval(-Double(periode) * 86400 - 7200))
        return min(voulu, fin.addingTimeInterval(-86400))   // au moins un jour de large
    }

    /// Quatre dates au plus sous les courbes, à midi comme les relevés, en partant du dernier jour.
    private var joursReperes: [Date] {
        let largeur = fin.timeIntervalSince(debut) / 86400, pas = max(1, Int((largeur / 4).rounded(.up)))
        return (0..<4).compactMap { Calendar.current.date(byAdding: .day, value: -$0 * pas, to: fin) }
            .filter { $0.timeIntervalSince(debut) / 86400 >= largeur * 0.05 }
    }

    private func series(_ lire: (StatsSite.Jour) -> Int?) -> [SerieEvolution] {
        Plateforme.allCases.compactMap { p in
            let l = (article.stats[p.rawValue]?.hist ?? []).compactMap { h -> PointEvolution? in
                guard let d = CarteEvolution.date(h.j), d >= debut, d <= fin, let v = lire(h) else { return nil }
                return PointEvolution(date: d, valeur: Double(v))
            }.sorted { $0.date < $1.date }
            return l.isEmpty ? nil : SerieEvolution(site: p, points: l, couleur: CarteEvolution.couleur(p))
        }
    }
    /// Le prix en escalier : celui en cours au début de la période, chaque changement, puis jusqu'à aujourd'hui.
    private var seriePrix: [SerieEvolution] {
        let tous = article.histPrix.compactMap { x in CarteEvolution.date(x.j).map { PointEvolution(date: $0, valeur: x.p) } }
            .filter { $0.date <= fin }.sorted { $0.date < $1.date }
        var l = tous.filter { $0.date > debut }
        if let avant = tous.last(where: { $0.date <= debut }) { l.insert(PointEvolution(date: debut, valeur: avant.valeur), at: 0) }
        guard let dernier = l.last else { return [] }
        if dernier.date < fin { l.append(PointEvolution(date: fin, valeur: dernier.valeur)) }
        return [SerieEvolution(site: nil, points: l, couleur: CarteEvolution.couleurPrix)]
    }
    /// Jours où le prix a changé, dans la période : un trait sur les trois courbes, pour voir l'effet sur les vues.
    private var changements: [(date: Date, avant: Double, apres: Double)] {
        zip(article.histPrix, article.histPrix.dropFirst()).compactMap { a, b in
            guard let d = CarteEvolution.date(b.j), d > debut, d <= fin else { return nil }
            return (d, a.p, b.p)
        }
    }

    // MARK: Affichage

    var body: some View {
        let vues = series(\.v), favoris = series(\.f), prix = seriePrix
        carteFiche("Évolution", "chart.xyaxis.line", droite: {
            // Le choix de la période n'apparaît que s'il change quelque chose.
            if anciennete > 7 {
                Pastilles($periode, anciennete > 30 ? [(7, "7 j"), (30, "30 j"), (0, "Tout")] : [(7, "7 j"), (30, "Tout")])
            }
        }) {
            Text(.init(survol.map { "Le **" + CarteEvolution.texte($0, "EEEE d MMMM") + "**" } ?? resume(vues, favoris))).explication()
            VStack(spacing: 6) {
                rangee("Vues", "eye", vues, dates: false) { StatsTexte.nombre(Int($0)) }
                rangee("Favoris", "heart", favoris, dates: prix.isEmpty) { StatsTexte.nombre(Int($0)) }
                if !prix.isEmpty { rangee("Prix demandé", "eurosign", prix, dates: true) { Libelles.prix($0) } }
            }
        }
    }

    /// Ce qui a bougé dans la période, en une phrase.
    private func resume(_ vues: [SerieEvolution], _ favoris: [SerieEvolution]) -> String {
        guard joursReleves.count > 1 else { return "**Premier relevé** : la courbe se dessine **jour après jour**." }
        func gain(_ l: [SerieEvolution]) -> Int { l.reduce(0) { $0 + Int(($1.points.last?.valeur ?? 0) - ($1.points.first?.valeur ?? 0)) } }
        func signe(_ n: Int, _ mot: String) -> String { "**\(n > 0 ? "+" : n < 0 ? "−" : "")\(StatsTexte.nombre(abs(n))) \(mot)\(abs(n) > 1 ? "s" : "")**" }
        let depart = (vues + favoris).compactMap { $0.points.first?.date }.min() ?? debut
        var t = signe(gain(vues), "vue") + " et " + signe(gain(favoris), "favori") + " depuis le \(CarteEvolution.texte(depart, "d MMMM"))."
        if let c = changements.last { t += " Prix passé de \(Libelles.prix(c.avant)) à **\(Libelles.prix(c.apres))** le \(CarteEvolution.texte(c.date, "d MMMM")) (trait vertical)." }
        return t
    }

    /// Une mesure : son nom et sa valeur (du jour survolé, sinon la dernière) à gauche, sa courbe à droite.
    private func rangee(_ titre: String, _ icone: String, _ l: [SerieEvolution], dates: Bool, _ ecrire: @escaping (Double) -> String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label(titre, systemImage: icone).labelStyle(StatsLabel()).font(.caption.weight(.semibold)).foregroundStyle(Color.rrDoux)
                ForEach(l) { s in
                    HStack(spacing: 6) {
                        if l.count > 1, let p = s.site { PastillePlateforme(p: p).scaleEffect(0.85, anchor: .leading).frame(width: 38, alignment: .leading) }
                        Text((survol.map { s.valeur($0) } ?? s.points.last?.valeur).map(ecrire) ?? "—")
                            .font((l.count > 1 ? Font.callout : .title3).weight(.heavy).monospacedDigit()).foregroundStyle(Color.rrTexteFort)
                    }
                }
                if l.isEmpty { Text("—").font(.title3.weight(.heavy)).foregroundStyle(Color.rrDoux) }
            }
            .lineLimit(1).frame(width: 104, alignment: .leading)
            courbe(titre, l, dates: dates, ecrire).frame(height: hauteur + (dates ? 18 : 0))
        }
    }

    private func courbe(_ titre: String, _ l: [SerieEvolution], dates: Bool, _ ecrire: @escaping (Double) -> String) -> some View {
        let valeurs = l.flatMap { $0.points.map(\.valeur) }
        let bas = valeurs.min() ?? 0, haut = valeurs.max() ?? 1
        let marge = haut > bas ? (haut - bas) * 0.16 : 1
        let reperes = haut > bas ? [bas, haut] : [bas]
        return Chart {
            ForEach(changements, id: \.date) { c in
                RuleMark(x: .value("Changement de prix", c.date))
                    .foregroundStyle(CarteEvolution.couleurPrix.opacity(0.45)).lineStyle(StrokeStyle(lineWidth: 1))
            }
            if let s = survol {
                RuleMark(x: .value("Jour", s)).foregroundStyle(Color.rrDoux).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(l) { s in
                ForEach(s.points) { p in
                    LineMark(x: .value("Jour", p.date), y: .value(titre, p.valeur), series: .value("Site", s.site?.nom ?? titre))
                        .interpolationMethod(s.site == nil ? .stepEnd : .linear)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(s.couleur)
                }
                // Le point du jour survolé, sinon le dernier.
                if let p = survol.map({ d in s.points.last { $0.date <= d } }) ?? s.points.last {
                    PointMark(x: .value("Jour", survol != nil && s.site == nil ? survol! : p.date), y: .value(titre, p.valeur))
                        .symbolSize(56).foregroundStyle(s.couleur)
                }
            }
        }
        .chartXScale(domain: debut...fin, range: .plotDimension(padding: 6))
        .chartYScale(domain: (bas - marge)...(haut + marge))
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: reperes) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.rrTrait)
                // Largeur fixe : les trois courbes restent alignées, jour pour jour.
                AxisValueLabel {
                    Text(v.as(Double.self).map(ecrire) ?? "").font(.caption2.monospacedDigit()).foregroundStyle(Color.rrDoux)
                        .lineLimit(1).minimumScaleFactor(0.7).frame(width: 44, alignment: .leading)
                }
            }
        }
        .chartXAxis {
            if dates {
                AxisMarks(values: joursReperes) { v in
                    AxisValueLabel(horizontalSpacing: 0) {   // largeur 1 : le texte dépasse autant à gauche qu'à droite, donc centré sous son jour
                        if let d = v.as(Date.self) { Text(CarteEvolution.texte(d, "d MMM")).font(.caption2).foregroundStyle(Color.rrDoux).fixedSize().frame(width: 1) }
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { g in
                let cadre = g[proxy.plotAreaFrame]
                Rectangle().fill(.clear).contentShape(Rectangle())
                    #if os(macOS)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p): choisir(proxy.value(atX: p.x - cadre.minX, as: Date.self))
                        case .ended: survol = nil
                        }
                    }
                    #else
                    // iPhone : on touche la courbe pour lire un jour, on touche encore le même jour pour revenir au dernier.
                    .onTapGesture { p in
                        let avant = survol
                        choisir(proxy.value(atX: p.x - cadre.minX, as: Date.self))
                        if survol == avant { survol = nil }
                    }
                    #endif
            }
        }
        .accessibilityLabel("Évolution : \(titre)")
    }

    /// Le jour relevé (ou de changement de prix) le plus proche du pointeur.
    private func choisir(_ d: Date?) {
        guard let d else { return }
        let proche = (joursReleves + changements.map(\.date)).filter { $0 >= debut && $0 <= fin }
            .min { abs($0.timeIntervalSince(d)) < abs($1.timeIntervalSince(d)) }
        if proche != survol { survol = proche }
    }
}

/// Captures (RR_DEMO) : un relevé par jour, des vues qui montent plus vite après la baisse de prix (il y a 9 jours).
func demoHist(_ jours: Int, vues: Int, favoris: Int) -> [[String: Any]] {
    (0...jours).map { i in
        let t = Double(i) / Double(jours), baisse = max(0, Double(i - (jours - 9)) / 9)
        let part = 0.6 * t + 0.4 * baisse + 0.03 * sin(Double(i) * 1.7) * (1 - t) * t * 4
        return ["j": demoJour(Double(jours - i)), "v": Int((Double(vues) * part).rounded()), "f": Int((Double(favoris) * (0.5 * t + 0.5 * baisse)).rounded(.down))]
    }
}
