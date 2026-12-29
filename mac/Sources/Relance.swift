#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// « 🚀 Remettre en ligne » : au lieu de baisser le prix d'une annonce en ligne (les acheteurs le voient descendre et attendent
/// la baisse suivante), l'app supprime l'annonce puis la remet en ligne, neuve, au nouveau prix.
/// 1. la personne choisit le prix et confirme ; 2. l'annonce est supprimée en coulisses (Gestion.swift) ;
/// 3. « Mes annonces » doit confirmer qu'elle n'y est plus : jamais deux annonces du même article ;
/// 4. dépôt habituel (`Appli.deposer`), qui s'arrête sur le récapitulatif : rien n'est publié sans le clic « Publier ».
/// L'émoticône reste dans l'app : elle n'est jamais écrite dans l'annonce.
struct Relance: Equatable {
    let id: String             // l'article
    let annonce: String        // le lien de l'annonce à supprimer
    let prix: Double, texte: String
    var supprimeeLe: Date? = nil   // suppression faite, on attend que « Mes annonces » le confirme
    var numero: String { Relance.numero(annonce) }
    static func numero(_ lien: String) -> String {
        let chemin = URL(string: lien)?.path ?? lien
        return chemin.split(separator: "/").last.map { String($0.prefix { $0.isNumber }) } ?? ""
    }
}

extension Appli {
    /// Une annonce en ligne d'un article à vendre, dont on connaît le numéro.
    func relancable(_ a: Article) -> Bool {
        a.statut == "en_vente" && a.publiee && !a.annonceMorte(self) && !enAttente(a) && !enPause(a) && !Relance.numero(a.annonce).isEmpty
    }
}

extension Fenetre {
    static let delaiRetrait: TimeInterval = 300

    /// Départ, une fois la personne d'accord. `texte` : l'annonce, avec le nouveau prix si elle le cite.
    func relancerEnCoulisses(_ a: Article, prix: Double, texte: String) {
        guard ProcessInfo.processInfo.environment["RR_DEMO"] == nil else { return }   // démo : jamais Le Bon Coin
        guard modele.relancable(a), prix >= 1, prix < (a.prixDemande ?? .infinity) else { return }
        guard !enCoulisses else { NSSound.beep(); return }
        supprimerEnCoulisses(a)
        guard modele.gestion?.id == a.id else { return }   // pas parti : rien à enchaîner
        modele.relance = Relance(id: a.id, annonce: a.annonce, prix: prix, texte: texte)
    }

    /// Suppression faite : le nouveau prix est gardé dans la fiche, puis on attend que « Mes annonces » confirme.
    /// Le lien n'est oublié qu'à ce moment-là : si l'annonce est toujours en ligne, la fiche continue de la suivre.
    func retraitFait(_ g: GestionAnnonce, _ r: Relance) {
        veilleCoulisses?.invalidate(); veilleCoulisses = nil
        var r = r; r.supprimeeLe = Date(); modele.relance = r
        var g = g; g.envoye = true
        g.etape = .travail("J'attends que l'annonce disparaisse de « Mes annonces »…"); modele.gestion = g
        Task { @MainActor in
            if var n = modele.parId(r.id) {
                n.prixDemande = r.prix; n.texteAnnonce = r.texte
                guard await modele.enregistrer(n) != nil else {
                    if modele.relance == r { besoinDeToi("L'annonce est supprimée, mais le nouveau prix n'a pas pu être enregistré.") }
                    return
                }
            }
            await attendreRetrait(r)
        }
    }

    /// Relit « Mes annonces » jusqu'à ce que l'ancienne annonce n'y soit plus, dans une liste lue en entier après la suppression.
    private func attendreRetrait(_ r: Relance) async {
        guard let quand = r.supprimeeLe else { return }
        let fin = Date().addingTimeInterval(Fenetre.delaiRetrait)
        while modele.relance == r, Date() < fin {
            modele.releve.releverLbc()
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard modele.relance == r else { break }
            if let l = modele.listeLbc, l.date > quand, !l.ids.contains(r.numero) { await remettreEnLigne(r); return }
        }
        if modele.relance == r { besoinDeToi("L'ancienne annonce est encore dans « Mes annonces ». J'attends qu'elle disparaisse avant de remettre l'article en ligne, pour ne pas créer de doublon.") }
        else if modele.gestion == nil { modele.message = "Ancienne annonce supprimée, nouveau prix gardé. Dépose l'article quand tu veux." }
    }

    private func remettreEnLigne(_ r: Relance) async {
        guard var n = modele.parId(r.id) else { modele.gestion = nil; return }
        // Vendu ou réservé entre-temps : on ne remet rien en ligne.
        guard ["en_vente", "retire"].contains(n.statut) else {
            modele.gestion = nil; modele.message = "« \(n.titre) » n'est plus à vendre : je ne le remets pas en ligne."; return
        }
        n.annonce = ""; n.statut = "en_vente"; n.prixDemande = r.prix; n.texteAnnonce = r.texte
        let e = await modele.enregistrer(n)
        guard modele.relance == r else { return }   // annulé pendant l'enregistrement
        guard let e else { besoinDeToi("La fiche n'a pas pu être enregistrée."); return }
        modele.oublierDepot(r.id)   // l'ancienne annonce n'existe plus : ce dépôt n'est pas un doublon
        modele.gestion = nil   // ferme la feuille et les coulisses, et oublie la relance
        // Le temps que la feuille se ferme : celle du dépôt prend sa place.
        try? await Task.sleep(nanoseconds: 700_000_000)
        if !enCoulisses { modele.deposer(e) }
    }

    /// « Réessayer » : la suppression, ou seulement l'attente si l'annonce est déjà supprimée (jamais une deuxième suppression).
    func reprendreRelance(_ r: Relance, _ a: Article) {
        guard r.supprimeeLe != nil, let g = modele.gestion else {
            modele.gestion = nil; supprimerEnCoulisses(a)
            if modele.gestion?.id == a.id { modele.relance = r }
            return
        }
        retraitFait(g, r)
    }
}

/// Choix du prix avant de supprimer puis de remettre en ligne.
struct FeuilleRelance: View {
    let article: Article
    let conversations: Int
    @State var prix: Double?
    let relancer: (Double) -> Void
    let fermer: () -> Void
    private var actuel: Double { article.prixDemande ?? 0 }
    private var valable: Double? { prix.flatMap { $0 >= 1 && $0 < actuel ? $0 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Text("🚀").font(.system(size: 40)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Remettre en ligne moins cher").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.rrTexteFort)
                    Text(article.titre).font(.callout).foregroundStyle(Color.rrDoux).lineLimit(1)
                }
            }
            Text("L'annonce est **supprimée**, puis déposée **à neuf** au nouveau prix. Les **acheteurs vautours**, qui guettent chaque baisse, ne voient pas le prix descendre : ils n'ont **rien à attendre**.")
                .font(.system(size: 13.5)).foregroundStyle(Color.rrTexteFort).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(Libelles.prix(article.prixDemande)).strikethrough().foregroundStyle(Color.rrDoux)
                Image(systemName: "arrow.right").foregroundStyle(Color.rrDoux).accessibilityLabel("devient")
                ChampNombre(valeur: $prix).textFieldStyle(StyleChamp()).frame(width: 110)
                    .overlay(alignment: .trailing) { Text("€").foregroundStyle(Color.rrDoux).padding(.trailing, 8) }
                    .accessibilityLabel("Nouveau prix")
                if valable == nil { Text("Choisis un prix sous **\(Libelles.prix(article.prixDemande))**.").font(.callout).foregroundStyle(Color.rrAlerte) }
            }.font(.system(size: 16, weight: .semibold))
            VStack(alignment: .leading, spacing: 6) {
                Label { Text("Les **vues** et les **favoris** repartent de **zéro**.") } icon: { Image(systemName: "eye") }
                if conversations > 0 {
                    Label { Text("**\(conversations) conversation\(conversations > 1 ? "s" : "")** en cours sur cette annonce : \(conversations > 1 ? "ces acheteurs verront" : "cet acheteur verra") qu'elle est supprimée.") } icon: { Image(systemName: "bubble.left.and.bubble.right") }
                }
                if !article.annonceEbay.isEmpty { Label { Text("Sur **eBay**, change le prix toi-même.") } icon: { Image(systemName: "storefront") } }
                Label { Text("Tu **relis** et tu cliques **« Publier »** avant la remise en ligne.") } icon: { Image(systemName: "checkmark.circle") }
            }.font(.callout).foregroundStyle(Color.rrDoux).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Annuler", action: fermer).boutonVerre().keyboardShortcut(.cancelAction)
                Spacer(minLength: 8)
                // ⌘⌫ comme les autres suppressions : Entrée serait trop facile à presser.
                Button { if let p = valable { fermer(); relancer(p) } } label: { Text("Supprimer et remettre en ligne") }
                    .boutonVerre(principal: true).keyboardShortcut(.delete, modifiers: .command).disabled(valable == nil).help("Confirmer (⌘⌫)")
            }
        }
        .padding(24).frame(maxWidth: 480).background(Color.rrFond)
    }
}

/// Suivre un conseil de prix : le prix proposé se modifie avant de valider.
struct FeuillePrix: View {
    let article: Article
    @State var prix: Double?
    let valider: (Double) -> Void
    let fermer: () -> Void
    private var valable: Double? { prix.flatMap { $0 >= 1 && $0 != article.prixDemande ? $0 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Changer le prix").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.rrTexteFort)
                Text(article.titre).font(.callout).foregroundStyle(Color.rrDoux).lineLimit(1)
            }
            HStack(spacing: 10) {
                if article.prixDemande != nil {
                    Text(Libelles.prix(article.prixDemande)).strikethrough().foregroundStyle(Color.rrDoux)
                    Image(systemName: "arrow.right").foregroundStyle(Color.rrDoux).accessibilityLabel("devient")
                }
                ChampNombre(valeur: $prix).textFieldStyle(StyleChamp()).frame(width: 110)
                    .overlay(alignment: .trailing) { Text("€").foregroundStyle(Color.rrDoux).padding(.trailing, 8) }
                    .accessibilityLabel("Nouveau prix")
            }.font(.system(size: 16, weight: .semibold))
            Text("C'est le prix conseillé : **change-le** si tu veux.").explication()
            HStack {
                Button("Annuler", action: fermer).boutonVerre().keyboardShortcut(.cancelAction)
                Spacer(minLength: 8)
                Button { if let p = valable { fermer(); valider(p) } } label: { Text("Prendre ce prix") }
                    .boutonVerre(principal: true).keyboardShortcut(.defaultAction).disabled(valable == nil)
            }
        }
        .padding(24).frame(maxWidth: 400).background(Color.rrFond)
    }
}

extension ReglesBaisse {
    static let cleJours = "baisseJours", clePourcent = "baissePourcent", clePlancher = "baissePlancher"
    /// Les valeurs choisies sur ce Mac, sinon celles de départ.
    static var enregistrees: ReglesBaisse {
        func lire(_ cle: String, _ defaut: Int, _ bornes: ClosedRange<Int>) -> Int {
            min(bornes.upperBound, max(bornes.lowerBound, UserDefaults.standard.object(forKey: cle) as? Int ?? defaut))
        }
        let d = ReglesBaisse()
        return ReglesBaisse(jours: lire(cleJours, d.jours, bornesJours), pourcent: lire(clePourcent, d.pourcent, bornesPourcent), plancher: lire(clePlancher, d.plancher, bornesPlancher))
    }
}

/// Un réglage chiffré : le texte à gauche, « − valeur + » aligné à droite. Celui du système est gris et suit la fin du texte.
struct LigneReglage: View {
    let titre: LocalizedStringKey, unite: String
    @Binding var valeur: Int
    let bornes: ClosedRange<Int>
    var pas = 1
    private func borner(_ v: Int) -> Int { min(bornes.upperBound, max(bornes.lowerBound, v)) }
    var body: some View {
        HStack(spacing: 6) {
            Text(titre).foregroundStyle(Color.rrTexteFort).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button { valeur = borner(valeur - pas) } label: { Image(systemName: "minus").frame(width: 12, height: 14) }
                .boutonVerre().disabled(valeur <= bornes.lowerBound).accessibilityLabel("Moins")
            // Le nombre se tape aussi ; hors limites, il y revient une fois le champ quitté.
            ChampNombre(valeur: Binding(get: { Double(valeur) }, set: { if let v = $0, v < 1000 { valeur = Int(v) } }), saisie: { if !$0 { valeur = borner(valeur) } })
                .textFieldStyle(StyleChamp()).multilineTextAlignment(.center).frame(width: 52)
            Text(unite).foregroundStyle(Color.rrDoux).frame(width: 36, alignment: .leading)
            Button { valeur = borner(valeur + pas) } label: { Image(systemName: "plus").frame(width: 12, height: 14) }
                .boutonVerre().disabled(valeur >= bornes.upperBound).accessibilityLabel("Plus")
        }
    }
}

/// Réglages des baisses conseillées (Mon compte > Vendeur) : enregistrés tout de suite.
struct ReglagesBaisse: View {
    private static let depart = ReglesBaisse()
    @AppStorage(ReglesBaisse.cleJours) private var jours = ReglagesBaisse.depart.jours
    @AppStorage(ReglesBaisse.clePourcent) private var pourcent = ReglagesBaisse.depart.pourcent
    @AppStorage(ReglesBaisse.clePlancher) private var plancher = ReglagesBaisse.depart.plancher

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { Text("Baisses conseillées").font(.headline) } icon: { Image(systemName: "arrow.down.right.circle").foregroundStyle(Color.rrIcone) }
            Text("Quand un article **ne part pas**, l'app te conseille de baisser un peu son prix. **Rien ne change sans ton clic.**").explication()
            LigneReglage(titre: "**Délai** avant de baisser, et entre deux baisses", unite: "jours", valeur: $jours, bornes: ReglesBaisse.bornesJours)
            LigneReglage(titre: "**Baisse** proposée", unite: "%", valeur: $pourcent, bornes: ReglesBaisse.bornesPourcent)
            LigneReglage(titre: "**Minimum**, en part de la cote", unite: "%", valeur: $plancher, bornes: ReglesBaisse.bornesPlancher, pas: 5)
            if ReglesBaisse(jours: jours, pourcent: pourcent, plancher: plancher) != Self.depart {
                Button("Remettre les valeurs de départ") { jours = Self.depart.jours; pourcent = Self.depart.pourcent; plancher = Self.depart.plancher }.boutonVerre()
            }
        }
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).fondCarte(22)
    }
}
