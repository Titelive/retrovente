// Fluidité : ce qui évite de refaire le même travail à chaque image.
// Un écran SwiftUI est recalculé dès que quelque chose bouge dans l'app ; les listes triées, les conseils et les trophées,
// eux, ne changent que si les données changent. Ils sont donc gardés, avec tout ce dont ils dépendent comme clé.
// Ajouter une donnée à un de ces calculs = l'ajouter à sa clé, sinon l'écran montrerait un ancien résultat.
import CryptoKit
import Foundation
import SwiftUI

/// Le petit message du bas, à part : le montrer ne redessine que lui.
@MainActor
final class TexteBandeau: ObservableObject { @Published var texte: String? = nil }

/// Les derniers résultats, avec leur clé.
@MainActor
final class CalculsGardes {
    struct CleListe: Hashable { let version: Int; let filtre: String?, recherche, tri: String; let lot: Bool }
    fileprivate var listes: [CleListe: [Article]] = [:]

    struct CleConseils: Equatable {
        let version: Int, heure: Int
        let vacances: EtatVacances?, passees: [PeriodeVacances], regles: ReglesBaisse
        let conversations: [ConversationLbc], rattachees: [String: String], etat: Messagerie.Etat, bloques: Set<String>, profils: [String: ProfilAcheteur]
        let relances: MemoireRelances, pauses: [String: PauseAnnonce], mortes: [String: String], validation: [String: Double]
        let ecartes: [String: Double], idees: [IdeeLot]
    }
    fileprivate var conseils: (cle: CleConseils, l: [Conseil])?

    struct CleTrophees: Equatable { let version: Int, jour: String, profil: Profil, minutes: [String: Int] }
    fileprivate var trophees: (cle: CleTrophees, l: [Trophees.T])?
}

extension Appli {
    /// La liste affichée, comme sur le site : un lot vendu regroupe ses articles dans sa carte.
    func visibles(_ filtre: String?, _ recherche: String = "") -> [Article] {
        let cle = CalculsGardes.CleListe(version: versionArticles, filtre: filtre, recherche: recherche, tri: tri, lot: choix != nil)
        if let l = calculs.listes[cle] { return l }
        if calculs.listes.count > 24 || calculs.listes.keys.contains(where: { $0.version != versionArticles }) { calculs.listes = [:] }
        let l = calculerVisibles(filtre, recherche)
        calculs.listes[cle] = l
        return l
    }

    /// Tous les conseils du moment, pour l'Accueil : un seul par article, les plus pressés devant.
    var conseilsDuJour: [Conseil] {
        // L'heure : des jours passent (« en vente depuis 14 jours ») sans que rien d'autre ne change.
        let cle = CalculsGardes.CleConseils(version: versionArticles, heure: Int(Date().timeIntervalSince1970 / 3600), vacances: vacances.etat, passees: vacances.passees,
                                            regles: .enregistrees, conversations: messagerie.conversations, rattachees: messagerie.rattachees, etat: messagerie.etat,
                                            bloques: messagerie.bloques, profils: messagerie.profils, relances: relances, pauses: pauses, mortes: annoncesMortes,
                                            validation: enValidation, ecartes: conseilsEcartes, idees: idees)
        if let c = calculs.conseils, c.cle == cle { return c.l }
        let l = calculerConseilsDuJour()
        calculs.conseils = (cle, l)
        return l
    }

    /// Les trophées, gagnés ou en cours : la barre latérale en tire le niveau à chaque affichage.
    func tropheesGardes(_ calculer: () -> [Trophees.T]) -> [Trophees.T] {
        let cle = CalculsGardes.CleTrophees(version: versionArticles, jour: Vacances.aujourdhui, profil: profil, minutes: TempsGagne.minutes)
        if let t = calculs.trophees, t.cle == cle { return t.l }
        let l = calculer()
        calculs.trophees = (cle, l)
        return l
    }
}

/// Les photos déjà vues, gardées sur le disque de cet appareil : à l'ouverture de l'app, elles sont là tout de suite.
/// L'adresse d'une photo contient la date de sa fiche : une photo retouchée a une autre adresse, jamais une ancienne image.
enum PhotosGardees {
    private static let dossier: URL? = {
        guard ProcessInfo.processInfo.environment["RR_DEMO"] == nil,
              let c = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let d = c.appendingPathComponent("RetroRevente/photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private static func fichier(_ u: URL) -> URL? {
        // Sans date dans l'adresse, rien ne dirait que la photo a changé : elle n'est pas gardée.
        guard u.query?.contains("v=") == true else { return nil }
        return dossier?.appendingPathComponent(SHA256.hash(data: Data(u.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined() + ".jpg")
    }
    static func lire(_ u: URL) -> Data? { fichier(u).flatMap { try? Data(contentsOf: $0) } }
    static func ecrire(_ d: Data, _ u: URL) { if let f = fichier(u) { try? d.write(to: f, options: .atomic) } }
    static func retirer(_ u: URL) { if let f = fichier(u) { try? FileManager.default.removeItem(at: f) } }
    /// Compte déconnecté : rien ne reste sur l'appareil.
    static func vider() {
        guard let d = dossier else { return }
        for f in (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
    }
    /// Une fois par ouverture : au-delà de 300 Mo, les plus anciennes s'en vont.
    static func menage() {
        guard let d = dossier else { return }
        let cles: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let l = ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: Array(cles))) ?? []).compactMap { f -> (f: URL, le: Date, poids: Int)? in
            guard let v = try? f.resourceValues(forKeys: cles) else { return nil }
            return (f, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
        }.sorted { $0.le > $1.le }
        var total = 0
        for x in l { total += x.poids; if total > 300 << 20 { try? FileManager.default.removeItem(at: x.f) } }
    }
}

#if os(macOS)
/// L'arrivée d'une page : un fondu, et la page qui s'avance un peu (une fiche) ou monte un peu (une rubrique).
/// L'animation est confiée à macOS (Core Animation), sur la page déjà dessinée. Avec une transition SwiftUI, l'ancienne et la
/// nouvelle page étaient toutes deux recalculées à chaque image : c'est ce qui faisait saccader l'ouverture d'une fiche.
private struct ArriveePage: NSViewRepresentable {
    let cle: String, avance: Bool, active: Bool
    final class Repere: NSView {
        var cle: String?
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        /// La vue qui dessine toute la page (celle de la colonne de droite).
        var page: NSView? {
            var v = superview, trouvee: NSView? = nil
            while let x = v, !(x is NSSplitView) { if String(describing: type(of: x)).contains("HostingView") { trouvee = x }; v = x.superview }
            return v == nil ? nil : trouvee
        }
    }
    func makeNSView(context: Context) -> Repere { Repere() }
    func updateNSView(_ v: Repere, context: Context) {
        let avant = v.cle; v.cle = cle
        guard active, let avant, avant != cle, let l = v.page?.layer else { return }
        let t = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        let fondu = CABasicAnimation(keyPath: "opacity"); fondu.fromValue = 0.25; fondu.toValue = 1.0
        let b = l.bounds, c = CGPoint(x: b.midX - l.anchorPoint.x * b.width, y: b.midY - l.anchorPoint.y * b.height)
        var d = CATransform3DIdentity
        if avance { d = CATransform3DTranslate(d, c.x, c.y, 0); d = CATransform3DScale(d, 0.975, 0.975, 1); d = CATransform3DTranslate(d, -c.x, -c.y, 0) }
        else { d = CATransform3DMakeTranslation(0, l.isGeometryFlipped || v.page?.isFlipped == true ? 8 : -8, 0) }
        let place = CABasicAnimation(keyPath: "sublayerTransform"); place.fromValue = NSValue(caTransform3D: d); place.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        fondu.duration = 0.18; place.duration = 0.28
        for a in [fondu, place] { a.timingFunction = t }
        l.add(fondu, forKey: "rr.fondu"); l.add(place, forKey: "rr.place")
    }
}
#endif

extension View {
    @ViewBuilder func arriveePage(_ cle: String, avance: Bool, active: Bool) -> some View {
        #if os(macOS)
        background(ArriveePage(cle: cle, avance: avance, active: active).accessibilityHidden(true))
        #else
        self
        #endif
    }
}

/// Survol d'une carte : seulement si la souris s'y pose. Pendant un défilement, les cartes qui passent dessous ne s'animent pas.
private struct SurvolPose: ViewModifier {
    @Binding var survol: Bool
    @State private var dedans = Reference()
    private final class Reference { var tour = 0 }
    func body(content: Content) -> some View {
        content.onHover { d in
            dedans.tour += 1
            guard d else { if survol { survol = false }; return }
            let tour = dedans.tour
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { if dedans.tour == tour { survol = true } }
        }
    }
}
extension View {
    func survolPose(_ survol: Binding<Bool>) -> some View { modifier(SurvolPose(survol: survol)) }
}
