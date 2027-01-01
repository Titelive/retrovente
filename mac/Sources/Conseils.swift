// Les conseils : quoi faire maintenant pour mieux vendre, sur l'Accueil et en haut de chaque fiche.
// Les règles sont dans ReglesConseils.swift ; ici, on leur donne les vrais chiffres de l'app et on exécute l'action.
// Rien ne part jamais tout seul : un conseil se suit d'un clic, et l'annonce du Bon Coin se valide comme d'habitude.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

struct Conseil: Identifiable {
    enum Action {
        case regle(RegleConseil)            // sur la fiche de l'article
        case conversation(String)           // répondre à un acheteur
        case message(String, String)        // conversation, et message déjà prêt (rien ne part sans ton clic)
        case effacer                        // lots à retirer des sites
        case connexion                      // se reconnecter au Bon Coin
        case vacances                       // voir ou finir ses vacances
        case lot([String], IdeeLot?)        // composer un lot avec ces articles
    }
    /// Change dès que la situation change : un conseil écarté peut revenir avec d'autres chiffres.
    let id: String
    let force: Int
    let symbole: String, titre: String, raison: String, bouton: String
    var article: String? = nil
    let action: Action
    /// Baisse de prix d'une annonce en ligne : l'autre façon de faire, la supprimer puis la remettre en ligne (Relance.swift).
    var relance: RegleConseil? = nil
    /// Un message ou une vente en double ne s'écarte pas : le conseil part quand c'est fait.
    var ecartable = true
}

extension Appli {
    /// Jours entiers depuis une date « AAAA-MM-JJ… ».
    static func joursDepuis(_ s: String) -> Int? {
        guard s.count >= 10, let d = Appli.jourIso.date(from: String(s.prefix(10))) else { return nil }
        return max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d), to: Calendar.current.startOfDay(for: Date())).day ?? 0)
    }
    private static let jourIso: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    /// Les jours de vacances ou de pause ne comptent pas : personne ne voyait l'annonce.
    private func joursEnVente(_ a: Article, depuis s: String) -> Int? {
        Appli.joursDepuis(s).map { max(0, $0 - ReglesVacances.joursAbsents(depuis: s, jusqua: Vacances.aujourdhui, vacances.periodes + periodesPause(a))) }
    }

    private func faits(_ a: Article) -> FaitsArticle {
        var f = FaitsArticle()
        f.id = a.id; f.titre = a.titre; f.lot = a.estLot
        f.enVente = a.statut == "en_vente"
        if a.statut == "vendu", a.remise != "main_propre", a.suivi.isEmpty, a.livreLe.isEmpty, !(lotDe(a)?.vendu ?? false) { f.aEnvoyerDepuis = Appli.joursDepuis(a.dateVente) }
        f.rangement = rangementDe(a); f.preuvesFaites = a.preuvesFaites
        f.morte = a.annonceMorte(self); f.attente = enAttente(a); f.pause = enPause(a)
        f.surLbc = a.publiee; f.surEbay = !a.annonceEbay.isEmpty
        f.dansUnLotEnLigne = lotsDe(a).contains { !$0.vendu && $0.statut != "retire" && ($0.publiee || !$0.annonceEbay.isEmpty) }
        f.prix = a.prixDemande; f.prixAchat = a.prixAchat; f.prixFerme = a.prixFerme
        f.conseille = a.cote?.conseille; f.rapide = a.cote?.rapide; f.ageCote = a.cote.flatMap { Appli.joursDepuis($0.date) }
        f.vues = a.vuesTotal; f.favoris = a.favorisTotal
        let s = a.stats.values.compactMap { $0.semaine?.vues }
        f.vuesSemaine = s.isEmpty || s.count < a.stats.count ? nil : s.reduce(0, +)
        let convs = messagerie.conversationsDe(a.id)
        f.conversations = convs.count; f.conversationsRecentes = convs.filter(\.recent).count
        // Date de la première mise en vente : la remettre en ligne ne la change pas.
        f.jours = joursEnVente(a, depuis: a.dateMiseEnVente.isEmpty ? a.cree : a.dateMiseEnVente)
        f.joursDepuisPrix = a.histPrix.count > 1 ? a.histPrix.last.flatMap { joursEnVente(a, depuis: $0.j) } : nil
        f.photos = a.photos.count
        f.texteVide = a.texteAnnonce.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return f
    }

    /// Les conseils d'un article, le plus utile d'abord, sans ceux écartés.
    func conseils(pour a: Article) -> [Conseil] {
        // En vacances : on envoie ce qui est vendu, le reste attend le retour.
        ReglesConseils.pour(faits(a), ReglesBaisse.enregistrees).filter { !vacances.absent || $0.genre == .envoyer }.map { r in
            let bouton: String, symbole: String
            switch r.genre {
            case .envoyer: (bouton, symbole) = ("C'est envoyé", "shippingbox")
            case .redeposer: (bouton, symbole) = ("Redéposer", "exclamationmark.triangle")
            case .fixerPrix: (bouton, symbole) = ("Prendre ce prix", "eurosign.circle")
            case .coter: (bouton, symbole) = ("Estimer la cote", "chart.line.uptrend.xyaxis")
            case .deposer: (bouton, symbole) = ("Déposer", "paperplane")
            case .photos: (bouton, symbole) = ("Ajouter", "camera")
            // Le prix se modifie encore après le clic (FeuillePrix).
            case .monter: (bouton, symbole) = ("Passer à \(r.prix.map(ReglesConseils.euros) ?? "")", "arrow.up.right.circle")
            case .baisser: (bouton, symbole) = ("Passer à \(r.prix.map(ReglesConseils.euros) ?? "")", "arrow.down.right.circle")
            case .rediger: (bouton, symbole) = ("Réécrire", "sparkles")
            case .ebay: (bouton, symbole) = ("Vendre sur eBay", "storefront")
            case .lot: (bouton, symbole) = ("Composer un lot", "shippingbox")
            case .relancer: (bouton, symbole) = ("Remettre en ligne", "arrow.triangle.2.circlepath")
            }
            var c = Conseil(id: [a.id, r.genre.rawValue, r.prix.map { String(Int($0)) } ?? ""].joined(separator: "/"), force: r.force, symbole: symbole,
                           titre: r.titre, raison: r.raison, bouton: bouton, article: a.id,
                           action: r.genre == .lot ? .lot([a.id], nil) : .regle(r), ecartable: r.genre != .envoyer)
            if r.genre == .baisser, relancable(a) { c.relance = RegleConseil(genre: .relancer, force: r.force, titre: r.titre, raison: r.raison, prix: r.prix) }
            return c
        }.filter { !estEcarte($0) }
    }

    /// Le conseil en haut de la fiche : pas ceux que « Où c'est en vente » propose déjà juste dessous.
    func conseilFiche(_ a: Article) -> Conseil? {
        if let c = conseilDispo(a) ?? conseilColis(a), !estEcarte(c) { return c }
        return conseils(pour: a).first { c in
            if case .regle(let r) = c.action { return ![.deposer, .redeposer, .ebay].contains(r.genre) }
            return true
        }
    }

    /// Le calcul de `conseilsDuJour` (Fluidite.swift). Une nouvelle donnée lue ici s'ajoute à CalculsGardes.CleConseils.
    func calculerConseilsDuJour() -> [Conseil] {
        var l: [Conseil] = []
        let aEffacer = articles.reduce(0) { $0 + $1.lotsAEffacer.count }
        if aEffacer > 0 {
            l.append(Conseil(id: "effacer", force: 100, symbole: "trash", titre: aEffacer > 1 ? "\(aEffacer) lots à retirer des sites" : "Un lot à retirer des sites",
                             raison: "Un de ses articles est **déjà vendu** : retire l'annonce pour ne pas le vendre **deux fois**.", bouton: "Voir", action: .effacer, ecartable: false))
        }
        if let e = vacances.etat, vacances.absent {
            let rate = e.erreur != nil
            l.append(Conseil(id: "vacances", force: rate ? 99 : 60, symbole: "beach.umbrella", titre: rate ? "Vacances : à vérifier" : "En vacances",
                             raison: e.erreur ?? "**\(Vacances.pl(e.enPause.count))** en pause, retour **\(ReglesVacances.lisible(e.periode.retour))**.",
                             bouton: rate ? "Voir" : "Gérer", action: .vacances, ecartable: false))
        }
        for c in messagerie.conversations where c.nonLu {
            guard let id = messagerie.rattachees[c.cle] else { continue }
            let qui = c.acheteur.isEmpty ? "Un acheteur" : c.acheteur
            l.append(Conseil(id: "message/" + c.cle, force: 98, symbole: "bubble.left.and.bubble.right", titre: "\(qui) attend ta réponse",
                             raison: "L'IA t'a préparé des **réponses**, il reste à choisir.", bouton: "Répondre", article: id, action: .conversation(c.cle), ecartable: false))
        }
        if messagerie.etat == .connexion, articles.contains(where: { $0.publiee && !$0.vendu }) {
            l.append(Conseil(id: "connexion", force: 97, symbole: "person.crop.circle.badge.exclamationmark", titre: "Reconnecte-toi au Bon Coin",
                             raison: "Sans ça, tes **nouveaux messages** ne sont plus lus.", bouton: "Me connecter", action: .connexion, ecartable: false))
        }
        let ecrits = Set(l.compactMap(\.article))   // on répond d'abord, le reste attendra
        l += articles.filter { !ecrits.contains($0.id) }.compactMap { conseilDispo($0) ?? conseilColis($0) }.filter { !estEcarte($0) }
        l += articles.filter { !ecrits.contains($0.id) }.compactMap { conseils(pour: $0).first }
        if !vacances.absent { l += ideesAffichees.filter { !$0.articles.contains { parId($0).map(enPause) ?? false } }.prefix(3).map { x in
            Conseil(id: "idee/" + x.id, force: x.complet ? 58 : 47, symbole: "shippingbox", titre: "\(x.theme) : à vendre ensemble",
                    raison: "**\(x.articles.count) articles**" + (x.conseille.map { " pour **\(ReglesConseils.euros($0.rounded()))**" } ?? "") + (x.complet ? ", la **série est complète**." : ", ça part souvent mieux en **lot**."),
                    bouton: "Voir le lot", article: x.articles.first, action: .lot(x.articles, x))
        }.filter { !estEcarte($0) } }
        return l.enumerated().sorted { $0.element.force != $1.element.force ? $0.element.force > $1.element.force : $0.offset < $1.offset }.map(\.element)
    }

    /// « Mon compte » > vendeur, où se règlent les vacances.
    func ouvrirVacances() { selection = nil; ongletCompte = "vendeur"; compteOuvert = true }

    // MARK: Suivre ou écarter

    func suivre(_ c: Conseil) {
        switch c.action {
        case .conversation(let cle): ouvrirConversation(cle, article: c.article)
        case .message(let cle, let texte): messagerie.brouillonPret = (cle, texte); ouvrirConversation(cle, article: c.article)
        case .vacances: ouvrirVacances()
        case .connexion: fenetre?.allerSurLeSite(.messages)
        case .effacer: effacerOuvert = true
        case .lot(let ids, let idee): allerA("en_vente"); commencerChoix(ids, theme: idee)
        case .regle(let r): suivre(r, article: c.article)
        }
    }
    func suivre(_ r: RegleConseil, article: String?) {
        guard let id = article, let a = parId(id) else { return }
        if r.genre == .envoyer { Task { await changerStatut(a, "envoye") }; return }
        if selection == id { conseilASuivre.send(r); return }
        selection = id
        // Le temps que la fiche s'affiche, comme pour les raccourcis clavier.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            if self?.selection == id { self?.conseilASuivre.send(r) }
        }
    }

    private static let cleEcartes = "conseilsEcartes"
    /// Écarté : il ne revient pas avant un mois, sauf si le prix conseillé change.
    func ecarter(_ c: Conseil) {
        guard c.ecartable else { return }
        let t = Date().timeIntervalSince1970
        withAnimation(.easeOut(duration: 0.2)) { conseilsEcartes = conseilsEcartes.filter { t - $0.value < 30 * 86400 }.merging([c.id: t]) { _, n in n } }
        UserDefaults.standard.set(conseilsEcartes, forKey: Appli.cleEcartes)
    }
    private func estEcarte(_ c: Conseil) -> Bool { conseilsEcartes[c.id].map { Date().timeIntervalSince1970 - $0 < 30 * 86400 } ?? false }
    static func ecartesEnregistres() -> [String: Double] { UserDefaults.standard.dictionary(forKey: cleEcartes) as? [String: Double] ?? [:] }
}

// MARK: Affichage

/// Croix discrète pour écarter un conseil.
private struct CroixConseil: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.rrDoux).frame(width: 24, height: 24).contentShape(Rectangle())
        }.auClavier().buttonStyle(.plain).help("Écarter ce conseil").accessibilityLabel("Écarter ce conseil")
    }
}

/// À côté de « Passer à … € » : supprimer l'annonce et la remettre en ligne à ce prix, sans que les vautours voient la baisse.
private struct BoutonRelance: View {
    let appli: Appli, conseil: Conseil
    var body: some View {
        if let r = conseil.relance {
            Button("🚀 Remettre en ligne") { appli.suivre(r, article: conseil.article) }.boutonVerre().fixedSize()
                .help("Supprime l'annonce et la remet en ligne à \(r.prix.map(ReglesConseils.euros) ?? "ce prix") : les acheteurs vautours, qui guettent les baisses, ne voient pas le prix descendre")
                .accessibilityLabel("Supprimer et remettre en ligne moins cher")
        }
    }
}

/// Un conseil en haut de la fiche : une ligne, un bouton, une croix.
struct BandeConseil: View {
    let appli: Appli
    let conseil: Conseil
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: conseil.symbole).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.rrIcone).frame(width: 22)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { titre.fixedSize(); raison.fixedSize() }
                VStack(alignment: .leading, spacing: 1) { titre; raison.lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            BoutonRelance(appli: appli, conseil: conseil)
            Button(conseil.bouton) { appli.suivre(conseil) }.boutonVerre().fixedSize().help("Suivre ce conseil (⌥⌘S)")
            if conseil.ecartable { CroixConseil { appli.ecarter(conseil) } }
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8)
        .background(Teinte.orange.pastel.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityLabel("Conseil")
    }
    private var titre: some View { Text(conseil.titre).font(.system(size: 13.5, weight: .bold)).foregroundStyle(Color.rrTexteFort) }
    private var raison: some View { Text(.init(conseil.raison)).font(.system(size: 13)).foregroundStyle(Color.rrDoux) }
}

#if os(macOS)
/// Un conseil sur l'Accueil : l'article, quoi faire, pourquoi, et le bouton.
struct CarteConseil: View {
    static let hauteur: CGFloat = 138
    @ObservedObject var appli: Appli
    let conseil: Conseil
    private var lots: Binding<Bool> {
        Binding(get: { if case .effacer = conseil.action { return appli.effacerOuvert } else { return false } }, set: { if !$0 { appli.effacerOuvert = false } })
    }
    var body: some View {
        let a = conseil.article.flatMap(appli.parId)
        HStack(alignment: .top, spacing: 14) {
            Group {
                if let a { Vignette(article: a, taille: .mini) }
                else { Teinte.orange.pastel.overlay { Image(systemName: conseil.symbole).font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.rrIcone) } }
            }
            .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                if let a { Text(a.titre).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.rrDoux).lineLimit(1).padding(.trailing, 18) }
                HStack(spacing: 4) {
                    Text(conseil.titre).font(.system(size: 14.5, weight: .bold)).foregroundStyle(Color.rrTexteFort).lineLimit(1).minimumScaleFactor(0.85)
                }
                Text(.init(conseil.raison)).font(.system(size: 12.5)).foregroundStyle(Color.rrDoux).lineLimit(2).help(conseil.raison.replacingOccurrences(of: "**", with: ""))
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    BoutonRelance(appli: appli, conseil: conseil)
                    Button(conseil.bouton) { appli.suivre(conseil) }.boutonVerre().fixedSize()
                        .popover(isPresented: lots, arrowEdge: .bottom) {
                            ScrollView { LotsAEffacer(appli: appli).padding(14) }.frame(width: 680).frame(maxHeight: 460)
                        }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity).frame(height: Self.hauteur).fondCarte()
        .overlay(alignment: .topTrailing) { if conseil.ecartable { CroixConseil { appli.ecarter(conseil) }.padding(6) } }
        .contentShape(RoundedRectangle(cornerRadius: Carte.arrondi))
        .onTapGesture { if let a { appli.selection = a.id } }
    }
}

/// Tous les conseils, dans une bulle, quand il y en a plus que la place.
struct TousLesConseils: View {
    @ObservedObject var appli: Appli
    @ObservedObject var messagerie: Messagerie
    var body: some View {
        let l = appli.conseilsDuJour
        VStack(alignment: .leading, spacing: 12) {
            Text("Tous les conseils").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.rrTexteFort)
            ScrollView {
                VStack(spacing: 10) { ForEach(l) { c in CarteConseil(appli: appli, conseil: c) } }.padding(2)
            }
            HStack {
                Text("Calculés sur tes **vues**, tes **favoris**, tes **prix** et tes **cotes**.").font(.caption).foregroundStyle(Color.rrDoux)
                Spacer()
                Button { Task { await appli.chargerIdees(ia: true) } } label: { Label(appli.ideesCharge ? "Recherche…" : "Idées de lots avec l'IA", systemImage: "sparkles") }
                    .boutonVerre().disabled(appli.ideesIA || appli.ideesCharge)
            }
        }
        .padding(18).frame(width: 520).frame(maxHeight: 560).background(Color.rrFond)
    }
}
#endif
