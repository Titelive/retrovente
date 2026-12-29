// Évolution d'une annonce, dans la fiche : les vues, les favoris et le prix demandé au fil des jours.
// Une seule grande courbe à la fois, choisie parmi trois tuiles : des vues et des euros ne partagent jamais la même
// échelle. Elle passe par les relevés faits (un par jour au plus, voir server/stats.mjs) ; rien n'est inventé avant le premier.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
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

private struct PointEvolution { let date: Date, valeur: Double }

/// Une courbe : ses relevés, et sa forme (x de 0 à 1 dans la période, y en valeur).
private struct TraceEvolution: Identifiable {
    let site: Plateforme?          // nil : le prix, commun aux deux sites
    let points: [PointEvolution]
    let forme: CourbeLisse
    let couleur: Color
    var id: String { site?.rawValue ?? "prix" }
}

/// Une mesure affichée : tout ce qu'il faut pour sa tuile, sa courbe et la bulle du survol.
private struct MesureEvolution {
    let traces: [TraceEvolution]
    let bas: Double, haut: Double      // échelle
    let reperes: [Double]              // valeurs écrites à droite
    let total: Double?, gain: Double
    let resume: String
    func hauteur(_ v: Double) -> Double { haut > bas ? (v - bas) / (haut - bas) : 0.5 }
}

struct CarteEvolution: View {
    let article: Article
    /// La courbe fait deux fois cette hauteur.
    var hauteur: CGFloat = 58
    enum Mesure: String, CaseIterable { case vues = "Vues", favoris = "Favoris", prix = "Prix" }
    @State private var mesure = Mesure.vues
    @State private var periode = 30        // jours montrés (0 : tout l'historique)
    @State private var visee: Mesure?      // tuile sous le pointeur
    @Environment(\.accessibilityReduceMotion) private var sansMouvement

    static let gouttiere: CGFloat = 44, bandeau: CGFloat = 28, axe: CGFloat = 20

    // MARK: Données

    private static let lecture: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH"; return f
    }()
    /// Un jour, placé à midi (jamais décalé d'un jour par le fuseau horaire).
    private static func date(_ j: String) -> Date? { lecture.date(from: j + " 12") }
    private static let jourMois: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "d MMMM"; return f }()
    private static let jourCourt: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "d MMM"; return f }()
    static func jour(_ d: Date, court: Bool = false) -> String {
        (court ? jourCourt : jourMois).string(from: d).replacingOccurrences(of: "^1 ", with: "1er ", options: .regularExpression)
    }
    /// « 2026-11-20 » → « 20 novembre », avec l'année si ce n'est pas celle en cours.
    static func lisible(_ iso: String) -> String {
        guard let d = date(iso) else { return iso }
        let an = Calendar.current.component(.year, from: d)
        return jour(d) + (an == Calendar.current.component(.year, from: Date()) ? "" : " \(an)")
    }
    private static let orange = Color.rrDyn(0xB23300, 0xF27B47), prune = Color.rrDyn(0x553285, 0xC9B6FF)

    private var joursReleves: [Date] { Set(article.stats.values.flatMap { $0.hist.map(\.j) }).compactMap(CarteEvolution.date).sorted() }
    /// Aujourd'hui, ou le dernier relevé d'un article vendu ; et le début de la période choisie.
    private var bornes: (premier: Date, debut: Date, fin: Date) {
        let releves = joursReleves, prix = article.histPrix.compactMap { CarteEvolution.date($0.j) }
        let auj = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        let fin = article.vendu ? releves.last ?? auj : max(auj, releves.last ?? auj)
        let premier = min(releves.first ?? fin, prix.first ?? fin, fin)
        let voulu = periode == 0 ? premier : max(premier, fin.addingTimeInterval(-Double(periode) * 86400 - 7200))
        return (premier, min(voulu, fin.addingTimeInterval(-86400)), fin)   // au moins un jour de large
    }
    private static func place(_ d: Date, _ debut: Date, _ fin: Date) -> Double { d.timeIntervalSince(debut) / fin.timeIntervalSince(debut) }

    private func calculer(_ m: Mesure, _ debut: Date, _ fin: Date) -> MesureEvolution? {
        func trace(_ site: Plateforme?, _ l: [PointEvolution]) -> TraceEvolution? {
            guard !l.isEmpty else { return nil }
            let forme = CourbeLisse(l.map { .init(x: CarteEvolution.place($0.date, debut, fin), y: $0.valeur) }, escalier: site == nil)
            return TraceEvolution(site: site, points: l, forme: forme, couleur: site == .ebay ? CarteEvolution.prune : CarteEvolution.orange)
        }
        var traces: [TraceEvolution]
        if m == .prix {
            // En escalier : le prix en cours au début de la période, chaque changement, puis jusqu'à aujourd'hui.
            let tous = article.histPrix.compactMap { x in CarteEvolution.date(x.j).map { PointEvolution(date: $0, valeur: x.p) } }
                .filter { $0.date <= fin }.sorted { $0.date < $1.date }
            var l = tous.filter { $0.date > debut }
            if let avant = tous.last(where: { $0.date <= debut }) { l.insert(PointEvolution(date: debut, valeur: avant.valeur), at: 0) }
            if let z = l.last, z.date < fin { l.append(PointEvolution(date: fin, valeur: z.valeur)) }
            traces = [trace(nil, l)].compactMap { $0 }
        } else {
            traces = Plateforme.allCases.compactMap { p in
                trace(p, (article.stats[p.rawValue]?.hist ?? []).compactMap { h -> PointEvolution? in
                    guard let d = CarteEvolution.date(h.j), d >= debut, d <= fin, let v = m == .vues ? h.v : h.f else { return nil }
                    return PointEvolution(date: d, valeur: Double(v))
                }.sorted { $0.date < $1.date })
            }
        }
        guard !traces.isEmpty else { return nil }
        let valeurs = traces.flatMap { $0.points.map(\.valeur) }, mini = valeurs.min() ?? 0, maxi = valeurs.max() ?? 0
        let gain = traces.reduce(0) { $0 + ($1.points.last?.valeur ?? 0) - ($1.points.first?.valeur ?? 0) }
        let total = traces.reduce(0) { $0 + ($1.points.last?.valeur ?? 0) }
        let depart = traces.compactMap { $0.points.first?.date }.min() ?? debut
        var resume = ""
        if m == .prix {
            if let c = changements(debut, fin).last { resume = "Passé de \(Libelles.prix(c.avant)) à **\(Libelles.prix(c.apres))** le \(CarteEvolution.jour(c.date))" }
            else { resume = "**\(Libelles.prix(total))** depuis le \(CarteEvolution.jour(depart))" }
            let e = maxi - mini
            return MesureEvolution(traces: traces, bas: e > 0 ? mini - e * 0.35 : mini - 1, haut: e > 0 ? maxi + e * 0.15 : maxi + 1,
                                   reperes: e > 0 ? [mini, maxi] : [mini], total: total, gain: gain, resume: resume)
        }
        if traces.allSatisfy({ $0.points.count < 2 }) { resume = "**Premier relevé** : la courbe se dessine jour après jour" }
        else if gain == 0 { resume = "Pas de changement depuis le \(CarteEvolution.jour(depart))" }
        else { resume = "**\(CarteEvolution.signe(gain)) \(CarteEvolution.unite(m, gain))** depuis le \(CarteEvolution.jour(depart))" }
        return MesureEvolution(traces: traces, bas: 0, haut: max(1, maxi) * 1.08, reperes: [0, max(1, maxi)], total: total, gain: gain, resume: resume)
    }
    /// Jours où le prix a changé, dans la période.
    private func changements(_ debut: Date, _ fin: Date) -> [(date: Date, avant: Double, apres: Double)] {
        zip(article.histPrix, article.histPrix.dropFirst()).compactMap { a, b in
            guard let d = CarteEvolution.date(b.j), d > debut, d <= fin else { return nil }
            return (d, a.p, b.p)
        }
    }
    static func signe(_ n: Double) -> String { (n > 0 ? "+" : n < 0 ? "−" : "") + StatsTexte.nombre(Int(abs(n))) }
    static func unite(_ m: Mesure, _ n: Double) -> String { m == .prix ? "" : (m == .vues ? "vue" : "favori") + (abs(n) >= 2 ? "s" : "") }
    static func ecrire(_ m: Mesure, _ v: Double) -> String { m == .prix ? Libelles.prix(v) : StatsTexte.nombre(Int(v.rounded())) }

    // MARK: Affichage

    var body: some View {
        let b = bornes, anciennete = Int((b.fin.timeIntervalSince(b.premier) / 86400).rounded())
        let mesures = Mesure.allCases.map { m in (m: m, d: calculer(m, b.debut, b.fin)) }.filter { $0.d != nil }
        let choisie = mesures.first { $0.m == mesure } ?? mesures.first
        let ressort: Animation? = sansMouvement ? nil : .spring(response: 0.45, dampingFraction: 0.88)
        carteFiche("Évolution", "chart.xyaxis.line", droite: {
            // Le choix de la période n'apparaît que s'il change quelque chose.
            if anciennete > 7 {
                Pastilles($periode, anciennete > 30 ? [(7, "7 j"), (30, "30 j"), (0, "Tout")] : [(7, "7 j"), (30, "Tout")])
            }
        }) {
            HStack(spacing: 8) { ForEach(mesures, id: \.m) { x in if let d = x.d { tuile(x.m, d, choisie: x.m == choisie?.m) } } }
            if let c = choisie, let d = c.d {
                CourbeEvolution(mesure: c.m, donnees: d, debut: b.debut, fin: b.fin, hauteur: hauteur * 2,
                                changements: c.m == .prix ? [] : changements(b.debut, b.fin).map { x in
                                    (CarteEvolution.place(x.date, b.debut, b.fin), "Prix passé de \(Libelles.prix(x.avant)) à \(Libelles.prix(x.apres)) le \(CarteEvolution.jour(x.date))")
                                }, sansMouvement: sansMouvement)
                    .animation(ressort, value: c.m).animation(ressort, value: periode)
            }
        }
    }

    /// Une mesure : son nom, sa valeur du jour et ce qu'elle a gagné. Un clic montre sa courbe.
    private func tuile(_ m: Mesure, _ d: MesureEvolution, choisie: Bool) -> some View {
        Button { mesure = m } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(m.rawValue, systemImage: m == .vues ? "eye" : m == .favoris ? "heart" : "eurosign").labelStyle(StatsLabel())
                    .font(.caption.weight(.semibold)).foregroundStyle(choisie ? Color.rrTexteFort : Color.rrDoux)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(d.total.map { CarteEvolution.ecrire(m, $0) } ?? "—").font(.system(size: 20, weight: .bold).monospacedDigit()).foregroundStyle(Color.rrTexteFort)
                    if d.gain != 0 {
                        Text(m == .prix ? (d.gain > 0 ? "+" : "−") + Libelles.prix(abs(d.gain)) : CarteEvolution.signe(d.gain))
                            .font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(m == .prix || d.gain < 0 ? Color.rrDoux : Teinte.vert.vif)
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Teinte.orange.pastel.opacity(choisie ? 1 : visee == m ? 0.45 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.rrTrait.opacity(choisie ? 0 : 1), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .auClavier().buttonStyle(.plain)
        .onHover { visee = $0 ? m : visee == m ? nil : visee }
        .animation(sansMouvement ? nil : .easeOut(duration: 0.18), value: choisie).animation(sansMouvement ? nil : .easeOut(duration: 0.12), value: visee)
        .accessibilityAddTraits(choisie ? .isSelected : [])
    }
}

// MARK: La courbe

/// Le dessin seul. Le pointeur est suivi par `LectureCourbe`, posée dessus : le survol ne redessine jamais la courbe.
private struct CourbeEvolution: View {
    let mesure: CarteEvolution.Mesure
    let donnees: MesureEvolution
    let debut: Date, fin: Date
    let hauteur: CGFloat
    let changements: [(x: Double, texte: String)]
    let sansMouvement: Bool

    /// Quatre dates au plus, en partant du dernier jour.
    private var dates: [(x: Double, d: Date)] {
        let jours = fin.timeIntervalSince(debut) / 86400, pas = max(1, Int((jours / 4).rounded(.up)))
        return (0..<4).compactMap { Calendar.current.date(byAdding: .day, value: -$0 * pas, to: fin) }
            .map { ($0.timeIntervalSince(debut) / fin.timeIntervalSince(debut), $0) }.filter { $0.0 >= 0.05 }
    }

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width - CarteEvolution.gouttiere), haut = CarteEvolution.bandeau
            ZStack(alignment: .topLeading) {
                ForEach(Array(donnees.reperes.enumerated()), id: \.offset) { _, v in
                    let y = haut + hauteur * CGFloat(1 - donnees.hauteur(v))
                    Rectangle().fill(Color.rrTrait).frame(width: w, height: 1).offset(y: y - 0.5)
                    Text(CarteEvolution.ecrire(mesure, v)).font(.caption2.monospacedDigit()).foregroundStyle(Color.rrDoux).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: CarteEvolution.gouttiere - 10, height: 14, alignment: .leading).offset(x: w + 10, y: y - 7)
                }
                ForEach(donnees.traces) { t in
                    let v = VecteurCourbe([t.forme.debut, t.forme.fin] + t.forme.echantillons(140).map(donnees.hauteur))
                    ZStack {
                        if mesure != .prix && donnees.traces.count == 1 {
                            FormeCourbe(v: v, remplie: true)
                                .fill(LinearGradient(colors: [t.couleur.opacity(0.24), t.couleur.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        }
                        FormeCourbe(v: v, escalier: t.forme.escalier).stroke(t.couleur, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                    .frame(width: w, height: hauteur).offset(y: haut)
                }
                // Le prix a changé ce jour-là : une petite étiquette posée sur l'axe.
                ForEach(Array(changements.enumerated()), id: \.offset) { _, c in
                    Image(systemName: "tag.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.rrIcone)
                        .frame(width: 18, height: 18).background(Circle().fill(Color.rrCarte)).overlay(Circle().strokeBorder(Color.rrDoux, lineWidth: 1))
                        .help(c.texte).accessibilityLabel(c.texte)
                        .position(x: w * CGFloat(c.x), y: haut + hauteur)
                }
                ForEach(dates, id: \.x) { r in
                    Text(CarteEvolution.jour(r.d, court: true)).font(.caption2).foregroundStyle(Color.rrDoux).fixedSize()
                        .position(x: w * CGFloat(r.x), y: haut + hauteur + CarteEvolution.axe)
                }
                LectureCourbe(mesure: mesure, donnees: donnees, debut: debut, fin: fin, largeur: w, hauteur: hauteur, sansMouvement: sansMouvement)
            }
        }
        .frame(height: CarteEvolution.bandeau + hauteur + CarteEvolution.axe + 8)
    }
}

/// Le point suit la courbe sous le pointeur, en continu ; la bulle dit le jour et la valeur.
/// Entre deux relevés, la valeur est lue sur la courbe et annoncée « environ ».
private struct LectureCourbe: View {
    let mesure: CarteEvolution.Mesure
    let donnees: MesureEvolution
    let debut: Date, fin: Date
    let largeur: CGFloat, hauteur: CGFloat
    let sansMouvement: Bool
    @State private var x: Double?          // place du pointeur, de 0 à 1 ; nil : le dernier relevé

    private var etendue: ClosedRange<Double> {
        let a = donnees.traces.map(\.forme.debut).min() ?? 0, z = donnees.traces.map(\.forme.fin).max() ?? 1
        return a...max(a, z)
    }
    /// Hors de ses relevés (à une demi-journée près), une courbe n'a ni point ni valeur : rien n'est inventé.
    private func releve(_ t: TraceEvolution) -> Bool {
        guard let u = x else { return true }
        let marge = 43200 / fin.timeIntervalSince(debut)
        return u >= t.forme.debut - marge && u <= t.forme.fin + marge
    }
    private func pose(_ t: TraceEvolution) -> CGPoint {
        let u = min(max(x ?? t.forme.fin, t.forme.debut), t.forme.fin)
        return CGPoint(x: largeur * CGFloat(u), y: CarteEvolution.bandeau + hauteur * CGFloat(1 - donnees.hauteur(t.forme.valeur(u))))
    }
    private func jour(_ u: Double) -> Date {
        let cal = Calendar.current, d = debut.addingTimeInterval(fin.timeIntervalSince(debut) * u)
        return cal.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d
    }
    private func texte(_ t: TraceEvolution, _ d: Date) -> String {
        if let p = t.points.last(where: { Calendar.current.isDate($0.date, inSameDayAs: d) }) { return ecrire(p.valeur, "") }
        let u = d.timeIntervalSince(debut) / fin.timeIntervalSince(debut), v = t.forme.valeur(u)
        return ecrire(v, t.site != nil && u > t.forme.debut && u < t.forme.fin ? "environ " : "")
    }
    private func ecrire(_ v: Double, _ avant: String) -> String {
        avant + CarteEvolution.ecrire(mesure, v) + (mesure == .prix || donnees.traces.count > 1 ? "" : " " + CarteEvolution.unite(mesure, v.rounded()))
    }

    var body: some View {
        let actif = x != nil
        ZStack(alignment: .topLeading) {
            HStack(spacing: 12) {
                Text(.init(donnees.resume)).font(.callout).foregroundStyle(Color.rrTexteFort).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if donnees.traces.count > 1 {
                    ForEach(donnees.traces) { t in
                        HStack(spacing: 5) { Circle().fill(t.couleur).frame(width: 7, height: 7); Text(t.site?.nom ?? "").font(.caption.weight(.semibold)).foregroundStyle(Color.rrTexteFort) }.fixedSize()
                    }
                }
            }
            .frame(height: 20).opacity(actif ? 0 : 1)
            if let u = x {
                Capsule().fill(Color.rrAccent.opacity(0.35)).frame(width: 1.5, height: hauteur + 6)
                    .offset(x: largeur * CGFloat(u) - 0.75, y: CarteEvolution.bandeau - 6).transition(.opacity)
                PlaceBulle(x: largeur * CGFloat(u)) { bulle(jour(u)) }.frame(height: 24).offset(y: -2).transition(.opacity)
            }
            ForEach(donnees.traces) { t in
                Circle().fill(t.couleur).frame(width: 11, height: 11)
                    .overlay(Circle().stroke(Color.rrCarte, lineWidth: 2.5))
                    .shadow(color: Color.rrOmbre.opacity(0.18), radius: 3, y: 1)
                    .position(pose(t)).opacity(releve(t) ? 1 : 0)
            }
            Rectangle().fill(.clear).contentShape(Rectangle()).frame(width: largeur + 12, height: CarteEvolution.bandeau + hauteur + 8)
                #if os(macOS)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): suivre(p.x)
                    case .ended: quitter()
                    }
                }
                #else
                // iPhone : on touche la courbe pour lire un jour, on touche encore au même endroit pour revenir au dernier.
                .onTapGesture { p in
                    let u = Double(p.x / largeur)
                    if let a = x, abs(a - u) < 0.03 { quitter() } else { withAnimation(sansMouvement ? nil : .spring(response: 0.35, dampingFraction: 0.85)) { x = borner(u) } }
                }
                #endif
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Évolution, \(mesure.rawValue) : " + donnees.resume.replacingOccurrences(of: "**", with: ""))
    }
    private func bulle(_ d: Date) -> some View {
        HStack(spacing: 6) {
            Text(CarteEvolution.jour(d)).foregroundStyle(Color.rrDoux)
            ForEach(donnees.traces.filter(releve)) { t in
                if donnees.traces.count > 1 { Circle().fill(t.couleur).frame(width: 7, height: 7) }
                Text(texte(t, d)).fontWeight(.bold).foregroundStyle(Color.rrTexteFort)
            }
        }
        .font(.system(size: 12.5, weight: .medium).monospacedDigit()).fixedSize()
        .padding(.horizontal, 10).frame(height: 24)
        .background(Capsule().fill(Color.rrCarte).shadow(color: Color.rrOmbre.opacity(0.14), radius: 5, y: 2))
        .overlay(Capsule().strokeBorder(Color.rrTrait, lineWidth: 1))
    }
    private func borner(_ u: Double) -> Double { min(max(u, etendue.lowerBound), etendue.upperBound) }
    /// Le point rejoint le pointeur d'un petit glissement, puis le suit sans retard (aucune animation à rattraper).
    private func suivre(_ px: CGFloat) {
        let u = borner(Double(px / largeur))
        if x == nil { withAnimation(sansMouvement ? nil : .easeOut(duration: 0.14)) { x = u } } else if x != u { x = u }
    }
    private func quitter() { withAnimation(sansMouvement ? nil : .spring(response: 0.4, dampingFraction: 0.9)) { x = nil } }
}

/// Centre la bulle sur le point, sans jamais sortir du cadre.
private struct PlaceBulle: Layout {
    var x: CGFloat
    var animatableData: CGFloat { get { x } set { x = newValue } }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let t = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: proposal.width ?? t.width, height: t.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let v = subviews.first else { return }
        let t = v.sizeThatFits(.unspecified)
        v.place(at: CGPoint(x: b.minX + min(max(x - t.width / 2, 0), max(0, b.width - t.width)), y: b.minY), proposal: .unspecified)
    }
}

/// Les hauteurs de la courbe, animables : passer d'une mesure à l'autre déforme la courbe au lieu de la remplacer.
private struct VecteurCourbe: VectorArithmetic {
    var t: [Double]
    init(_ t: [Double]) { self.t = t }
    static var zero: VecteurCourbe { VecteurCourbe([]) }
    private static func unir(_ a: VecteurCourbe, _ b: VecteurCourbe, _ f: (Double, Double) -> Double) -> VecteurCourbe {
        VecteurCourbe((0..<max(a.t.count, b.t.count)).map { f($0 < a.t.count ? a.t[$0] : 0, $0 < b.t.count ? b.t[$0] : 0) })
    }
    static func + (a: VecteurCourbe, b: VecteurCourbe) -> VecteurCourbe { unir(a, b, +) }
    static func - (a: VecteurCourbe, b: VecteurCourbe) -> VecteurCourbe { unir(a, b, -) }
    mutating func scale(by k: Double) { for i in t.indices { t[i] *= k } }
    var magnitudeSquared: Double { t.reduce(0) { $0 + $1 * $1 } }
}
private struct FormeCourbe: Shape {
    /// Début et fin (de 0 à 1), puis les hauteurs régulièrement espacées.
    var v: VecteurCourbe
    var remplie = false
    var escalier = false      // un prix change d'un trait vertical
    var animatableData: VecteurCourbe { get { v } set { v = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard v.t.count > 3 else { return p }
        let a = v.t[0], z = v.t[1], n = v.t.count - 2
        func point(_ i: Int) -> CGPoint {
            CGPoint(x: r.minX + r.width * CGFloat(a + (z - a) * Double(i) / Double(n - 1)), y: r.maxY - r.height * CGFloat(v.t[i + 2]))
        }
        p.move(to: point(0))
        for i in 1..<n {
            if escalier { p.addLine(to: CGPoint(x: point(i).x, y: point(i - 1).y)) }
            p.addLine(to: point(i))
        }
        if remplie {
            p.addLine(to: CGPoint(x: point(n - 1).x, y: r.maxY)); p.addLine(to: CGPoint(x: point(0).x, y: r.maxY)); p.closeSubpath()
        }
        return p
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
