#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

// Messages dans la fiche : plus d'onglet Messages. Chaque conversation Le Bon Coin est rattachée à l'article (ou au lot)
// dont elle parle (Messagerie.rattacher) et vit dans sa fiche : fil, réponses de l'IA, envoi sur ton clic.
// Un nouveau message ou une nouvelle offre déclenche une grande alerte en haut de l'app (AlertesMessages).

/// Nouveau message ou nouvelle offre, en attente de ton clic.
struct AlerteMessage: Identifiable, Equatable {
    let id = UUID()
    let cle: String, acheteur: String, annonce: String, texte: String, image: String
    let offre: Double?
    let article: String?
}

extension Appli {
    /// Une alerte par conversation : la plus récente passe devant, la précédente de la même conversation est remplacée.
    func alerter(_ a: AlerteMessage) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
            alertes.removeAll { $0.cle == a.cle }
            alertes.insert(a, at: 0)
            if alertes.count > 20 { alertes.removeLast(alertes.count - 20) }
        }
    }
    func oublierAlerte(_ cle: String) {
        guard alertes.contains(where: { $0.cle == cle }) else { return }
        withAnimation(.easeOut(duration: 0.25)) { alertes.removeAll { $0.cle == cle } }
    }
    /// Croix de la grande alerte (ou Échap) : tout se ferme, les messages restent dans les fiches et dans la cloche.
    func fermerAlertes() { withAnimation(.easeOut(duration: 0.25)) { alertes.removeAll() } }
    /// Ouvre la fiche de l'article sur la conversation. Conversation rattachée à aucun article : la messagerie Le Bon Coin.
    func ouvrirConversation(_ cle: String?, article: String?) {
        if let c = cle { oublierAlerte(c) }
        let id = cle.flatMap { messagerie.rattachees[$0] } ?? article
        guard let id = id, parId(id) != nil else {
            if cle != nil || article == nil { fenetre?.allerSurLeSite(.messages) }
            return
        }
        fenetre?.aller(.appli)
        choixDepot = false
        selection = id
        conversationAOuvrir = cle
    }
}

// MARK: Grande alerte

struct AlertesMessages: View {
    @ObservedObject var appli: Appli
    var body: some View {
        ZStack {
            if let a = appli.alertes.first {
                CarteAlerte(appli: appli, alerte: a, autres: appli.alertes.count - 1)
                    .id(a.id)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity.combined(with: .scale(scale: 0.95))))
            }
        }
        #if os(iOS)
        .padding(.top, 8).padding(.horizontal, 10)
        #else
        .padding(.top, 12).padding(.horizontal, 40)
        #endif
        .animation(.spring(response: 0.45, dampingFraction: 0.72), value: appli.alertes.first?.id)
    }
}

private struct CarteAlerte: View {
    @ObservedObject var appli: Appli
    let alerte: AlerteMessage
    let autres: Int
    @State private var onde = false
    @State private var secousse = false
    @Environment(\.accessibilityReduceMotion) private var sansMouvement

    #if os(iOS)
    static let espace: CGFloat = 10
    #else
    static let espace: CGFloat = 16
    #endif
    private var qui: String { alerte.acheteur.isEmpty ? "Un acheteur" : alerte.acheteur }
    private var titre: LocalizedStringKey {
        if let o = alerte.offre { return "**\(qui)** te propose **\(Libelles.prix(o))**" }
        return "**\(qui)** t'a écrit"
    }

    var body: some View {
        HStack(alignment: .center, spacing: CarteAlerte.espace) {
            ZStack {
                if !sansMouvement {
                    // L'animation sans fin reste sur l'onde seule : lancée pour toute la carte, elle pourrait gêner son départ.
                    Circle().stroke(Color.white.opacity(0.7), lineWidth: 3).frame(width: 56, height: 56)
                        .scaleEffect(onde ? 1.6 : 1).opacity(onde ? 0 : 1)
                        .animation(.easeOut(duration: 1.3).repeatForever(autoreverses: false), value: onde)
                        .allowsHitTesting(false)
                }
                Circle().fill(Color.white).frame(width: 56, height: 56).shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                Image(systemName: alerte.offre == nil ? "bubble.left.and.bubble.right.fill" : "tag.fill")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(Color.rrAccent)
                    .rotationEffect(.degrees(secousse ? -12 : 0))
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(alerte.offre == nil ? "NOUVEAU MESSAGE" : "NOUVELLE OFFRE")
                    .font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(1.4).foregroundStyle(Color.white.opacity(0.9))
                Text(titre).font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(Color.white).lineLimit(1)
                Text(alerte.annonce).font(.callout.weight(.bold)).foregroundStyle(Color.white).lineLimit(1)
                if !alerte.texte.isEmpty, alerte.offre == nil || AvisOffre.montant(alerte.texte) == nil {
                    Text("« \(alerte.texte) »").font(.callout).foregroundStyle(Color.white.opacity(0.92)).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                Button { appli.ouvrirConversation(alerte.cle, article: alerte.article) } label: {
                    Label(alerte.offre == nil ? "Répondre" : "Voir l'offre", systemImage: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Color.rrAccent)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Capsule().fill(Color.white)).shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                }
                .auClavier().buttonStyle(.plain).keyboardShortcut(.return, modifiers: [.command, .option])
                .help("Ouvre la fiche de l'article sur cette conversation (⌥⌘↩)")
                Button { appli.oublierAlerte(alerte.cle) } label: {
                    Text(autres > 0 ? "Suivante (\(autres))" : "Plus tard").font(.callout.weight(.bold)).foregroundStyle(Color.white).underline()
                        .padding(.horizontal, 10).padding(.vertical, 5).contentShape(Rectangle())
                }
                .auClavier().buttonStyle(.plain).help(autres > 0 ? "Voir l'alerte suivante" : "Fermer : le message reste dans la fiche et dans la cloche")
            }
            #if os(iOS)
            .fixedSize()   // iPhone : le bouton garde sa largeur, c'est le texte de gauche qui se raccourcit
            #endif
            Button { appli.fermerAlertes() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.white)
                    .frame(width: 32, height: 32).background(Circle().fill(Color.white.opacity(0.22))).contentShape(Circle())
            }
            .auClavier().buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Fermer")
            .help(autres > 0 ? "Fermer toutes les alertes (Échap) : les messages restent dans les fiches" : "Fermer (Échap) : le message reste dans la fiche")
        }
        #if os(iOS)
        .padding(.horizontal, 14).padding(.vertical, 14)
        #else
        .padding(.horizontal, 20).padding(.vertical, 16)
        #endif
        .frame(maxWidth: 680)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.rrDegrade))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5))
        .overlay(alignment: .topLeading) {
            if autres > 0 {
                Text("+\(autres)").font(.caption.weight(.heavy)).foregroundStyle(Color.rrAccent)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.white))
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 1).offset(x: -6, y: -8)
            }
        }
        .shadow(color: Color.rrAccent.opacity(0.5), radius: 24, y: 10)
        .onAppear {
            guard !sansMouvement else { return }
            onde = true
            withAnimation(.easeInOut(duration: 0.12).repeatCount(6, autoreverses: true)) { secousse = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { withAnimation(.easeOut(duration: 0.15)) { secousse = false } }
        }
    }
}

// MARK: Pastille des cartes (Mes articles)

/// Bulle sur la carte d'un article : nombre de conversations, en orange plein dès qu'un message n'est pas lu.
struct PastilleMessages: View {
    @ObservedObject var m: Messagerie
    let id: String
    var body: some View {
        let n = m.rattachees.values.filter { $0 == id }.count, nonLus = m.nonLusDe(id)
        if n > 0 {
            HStack(spacing: 4) {
                Image(systemName: nonLus > 0 ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right").font(.system(size: 10, weight: .bold))
                Text("\(nonLus > 0 ? nonLus : n)").font(.system(size: 11, weight: .heavy, design: .rounded)).monospacedDigit()
            }
            .foregroundStyle(nonLus > 0 ? Color.white : Color.rrAccent)
            .padding(.horizontal, 8).frame(height: 22)
            .background(Capsule().fill(nonLus > 0 ? AnyShapeStyle(Color.rrDegrade) : AnyShapeStyle(Color.rrCarte)))
            .overlay(Capsule().strokeBorder(Color.rrAccent.opacity(nonLus > 0 ? 0 : 0.5)))
            .shadow(color: Color.rrAccent.opacity(nonLus > 0 ? 0.45 : 0), radius: 6, y: 2)
            .help(nonLus > 0 ? "\(nonLus) message\(nonLus > 1 ? "s" : "") non lu\(nonLus > 1 ? "s" : "") : ouvre la fiche pour répondre" : "\(n) conversation\(n > 1 ? "s" : "") sur cette annonce")
            .transition(.scale.combined(with: .opacity))
        }
    }
}

// MARK: Messages dans la fiche

struct MessagesFiche: View {
    @ObservedObject var appli: Appli
    @ObservedObject var m: Messagerie
    let article: Article
    /// Fiche étroite : les messages passent sous la fiche, sur toute la largeur.
    var pleineLargeur = false
    /// Fenêtre basse : la liste des acheteurs s'efface pendant qu'on lit une conversation, pour garder la réponse à l'écran.
    var basse = false
    @State private var consigne = ""
    @State private var aSupprimer: ConversationLbc? = nil
    @State private var aBloquer: ConversationLbc? = nil
    @FocusState private var champ: Champ?
    private enum Champ { case message, consigne }
    @State private var autoFait = false   // la conversation la plus récente s'ouvre seule, une fois par fiche
    @Environment(\.accessibilityReduceMotion) private var sansMouvement

    private var liste: [ConversationLbc] { m.conversationsDe(article.id) }
    private var ecartees: [ConversationLbc] { m.ecarteesDe(article.id) }
    private var ouverte: ConversationLbc? { liste.first { $0.cle == m.ouverte } }
    private var nonLus: Int { liste.filter(\.nonLu).count }

    var body: some View {
        // Colonne de droite de la fiche, sur toute la hauteur : rien du tout si l'article n'a ni message ni annonce en ligne.
        Group {
            if !liste.isEmpty || !ecartees.isEmpty { bloc.frame(maxHeight: .infinity, alignment: .top) }
            else if article.publiee && !article.vendu { attente }
        }
        #if os(iOS)
        .frame(maxWidth: .infinity, alignment: .top)
        #else
        .frame(minWidth: pleineLargeur ? 0 : 360, idealWidth: 460, maxWidth: pleineLargeur ? .infinity : 520, alignment: .top)
        #endif
        .onAppear { ouvrirDemandee() }
        .onReceive(appli.commandesMessages) { executer($0) }
        .onChange(of: appli.conversationAOuvrir) { _ in ouvrirDemandee() }
        .onChange(of: m.rattachees) { _ in ouvrirDemandee() }
        // Fiche fermée : sa conversation aussi (plus de relecture du fil ni de réponses de l'IA en fond).
        .onDisappear { if let o = m.ouverte, m.rattachees[o] == article.id { m.fermerConversation() } }
        .confirmationBrocante("Supprimer la conversation avec \(aSupprimer.map { $0.acheteur.isEmpty ? $0.nom : $0.acheteur } ?? "") ?",
                              isPresented: Binding(get: { aSupprimer != nil }, set: { if !$0 { aSupprimer = nil } }), symbole: "trash.fill",
                              message: Text("**Supprimée** sur Le Bon Coin, elle **ne pourra pas être récupérée**. **Masquée**, elle reste sur Le Bon Coin et tu peux la faire réapparaître."),
                              choix: aSupprimer.map { c in [ChoixConfirmation(titre: "Supprimer sur Le Bon Coin", destructif: true) { Task { await m.supprimer(c) } },
                                                         ChoixConfirmation(titre: "Seulement la masquer ici") { m.masquer(c) }] } ?? [])
        .confirmationBrocante("Bloquer \(aBloquer.map { $0.acheteur.isEmpty ? $0.nom : $0.acheteur } ?? "") ?",
                              isPresented: Binding(get: { aBloquer != nil }, set: { if !$0 { aBloquer = nil } }), symbole: "hand.raised.fill",
                              message: Text("Cette personne **ne pourra plus t'écrire** ni t'envoyer d'offre. Tu pourras la **débloquer** plus tard sur Le Bon Coin."),
                              choix: aBloquer.map { c in [ChoixConfirmation(titre: "Bloquer sur Le Bon Coin", destructif: true) { Task { await m.bloquer(c) } }] } ?? [])
    }

    /// Clic sur une alerte ou une notification : la conversation s'ouvre dès qu'elle est là.
    /// Sinon, à l'ouverture de la fiche, la conversation non lue (ou la plus récente) s'affiche d'elle-même.
    private func ouvrirDemandee() {
        if let cle = appli.conversationAOuvrir, let c = liste.first(where: { $0.cle == cle }) {
            appli.conversationAOuvrir = nil; autoFait = true
            ouvrir(c); return
        }
        guard !autoFait, appli.conversationAOuvrir == nil, ouverte == nil, let c = liste.first(where: \.nonLu) ?? liste.first else { return }
        autoFait = true
        ouvrir(c)
    }
    private func ouvrir(_ c: ConversationLbc) {
        appli.oublierAlerte(c.cle)
        Task { await m.ouvrir(c) }
    }

    /// Les actions au clavier (menu Messages).
    private func executer(_ c: CommandeClavier) {
        if case .conversation(let d) = c {
            guard !liste.isEmpty else { return }
            let i = liste.firstIndex { $0.cle == m.ouverte }
            ouvrir(liste[i.map { ($0 + d + liste.count) % liste.count } ?? 0]); return
        }
        guard let o = ouverte else { return }
        switch c {
        case .proposition(let n): if m.reponses.indices.contains(n - 1) { m.brouillon = m.reponses[n - 1].texte; champ = .message }
        case .autresIdees: if !m.iaCharge { Task { await m.proposer() } }
        case .consigne: champ = .consigne
        case .ecrireMessage: champ = .message
        case .envoyer: if peutEnvoyer { Task { await m.envoyer() } }
        case .fermerConversation: m.fermerConversation()
        case .masquer: m.masquer(o)
        case .bloquer: aBloquer = o
        case .supprimerConversation: aSupprimer = o
        default: break
        }
    }

    // MARK: En-tête et liste

    private var bloc: some View {
        let avis = AvisOffre.pour(liste, appli: appli)
        return VStack(alignment: .leading, spacing: 12) {
            // Fenêtre basse, conversation ouverte : l'onglet dit déjà « Messages ».
            if !(basse && ouverte != nil) { HStack(alignment: .center, spacing: 8) {
                Label { Text("Messages").font(.headline) } icon: { Image(systemName: "bubble.left.and.bubble.right.fill").foregroundStyle(Color.rrAccent) }
                Text("\(liste.count) acheteur\(liste.count > 1 ? "s" : "")").font(.caption.weight(.bold)).foregroundStyle(Color.rrDoux)
                if nonLus > 0 {
                    Text("\(nonLus) nouveau\(nonLus > 1 ? "x" : "")").font(.caption.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(Color.rrDegrade))
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer()
                if m.etat == .chargement { ProgressView().controlSize(.small) }
                Menu {
                    Button("Relire la messagerie") { m.recharger() }
                    if !m.masquees.isEmpty { Button("Réafficher les conversations masquées (\(m.masquees.count))") { m.toutAfficher() } }
                    if !ecartees.isEmpty {
                        Menu("Offres écartées (\(ecartees.count))") {
                            ForEach(ecartees) { c in
                                Button("\(c.acheteur.isEmpty ? c.nom : c.acheteur) · \(c.apercu.isEmpty ? c.nom : c.apercu)") { m.reafficher(c) }
                            }
                        }
                    }
                    Divider()
                    Button("Ouvrir la messagerie Le Bon Coin") { appli.fenetre?.allerSurLeSite(.messages) }
                } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                .menuStyle(.borderlessButton).fixedSize().help("Relire, conversations masquées, offres écartées")
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: nonLus) }
            if m.etat == .connexion { connexion }
            if liste.isEmpty {
                Text("**\(ecartees.count) offre\(ecartees.count > 1 ? "s" : "") écartée\(ecartees.count > 1 ? "s" : "")** : réponse automatique envoyée. Elles sont dans le menu **…** ci-dessus.")
                    .font(.callout).foregroundStyle(Color.rrDoux)
            }
            // Beaucoup d'acheteurs : la liste défile dans un cadre, la conversation garde la place.
            if basse && ouverte != nil { EmptyView() }
            else if liste.count > 4 {
                ScrollView { VStack(spacing: 6) { ForEach(liste) { c in ligne(c, avis: avis[c.cle]) } } }.frame(maxHeight: 250)
            } else {
                VStack(spacing: 6) { ForEach(liste) { c in ligne(c, avis: avis[c.cle]) } }
            }
            if let c = ouverte {
                conversation(c).transition(.opacity).frame(maxHeight: .infinity)
            } else if !liste.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 34)).foregroundStyle(Color.rrAccent)
                    Text("**Choisis un acheteur** : la conversation s'affiche ici, avec les **réponses de l'IA**.")
                        .font(.callout).foregroundStyle(Color.rrDoux).multilineTextAlignment(.center)
                }
                .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(Carte.marge).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .fondCarte()
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.rrAccent.opacity(nonLus > 0 ? 0.8 : 0), lineWidth: 2))
        .animation(sansMouvement ? nil : .spring(response: 0.35, dampingFraction: 0.85), value: m.ouverte)
    }

    /// Annonce en ligne, pas encore de message : une ligne, pour dire qu'on veille.
    private var attente: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { Text("Messages").font(.headline) } icon: { Image(systemName: "bubble.left.and.bubble.right").foregroundStyle(Color.rrAccent) }
            Text(m.etat == .connexion ? "Le Bon Coin te demande de **te connecter** pour lire tes messages."
                 : "**Pas encore de message** sur cette annonce. Tu seras **prévenu tout de suite** au premier message ou à la première offre.")
                .font(.callout).foregroundStyle(Color.rrDoux).fixedSize(horizontal: false, vertical: true)
            if m.etat == .connexion { Button("Se connecter") { appli.fenetre?.allerSurLeSite(.messages) }.boutonVerre(principal: true) }
        }
        .padding(Carte.marge).frame(maxWidth: .infinity, alignment: .leading)
        .fondCarte()
    }

    private var connexion: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.exclamationmark").font(.title3).foregroundStyle(Color.rrAccent)
            Text("Le Bon Coin te demande de **te connecter** : les nouveaux messages ne sont plus lus.").font(.callout)
            Spacer(minLength: 0)
            Button("Se connecter") { appli.fenetre?.allerSurLeSite(.messages) }.boutonVerre(principal: true)
        }
        .padding(12).background(Color.rrAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }

    private func initiale(_ c: ConversationLbc) -> String { String((c.acheteur.isEmpty ? c.nom : c.acheteur).prefix(1)).uppercased() }

    /// Pseudo, note et nombre d'avis, date : le message garde toute sa ligne, le montant d'une offre reste lisible.
    private func titreLigne(_ c: ConversationLbc, nouveau: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(c.acheteur.isEmpty ? c.nom : c.acheteur).font(.system(size: 13.5, weight: c.nonLu ? .heavy : .bold, design: .rounded)).lineLimit(1)
            if let p = m.profil(c) { NoteAcheteur(profil: p, court: true) }
            if c.nonLu && nouveau {
                Text("Nouveau").font(.caption2.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Color.rrAccent))
            }
            if m.bloques.contains(c.cle) {
                Label("Bloqué", systemImage: "nosign").font(.caption2.weight(.bold)).foregroundStyle(.red)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Color.red.opacity(0.1), in: Capsule())
            }
            Spacer(minLength: 4)
            Text(c.date).font(.caption2.weight(c.nonLu ? .bold : .medium)).foregroundStyle(c.nonLu ? Color.rrAccent : Color.rrDoux).lineLimit(1).fixedSize()
        }
    }

    private func ligne(_ c: ConversationLbc, avis: AvisOffre?) -> some View {
        let active = m.ouverte == c.cle
        return Button { if active { m.fermerConversation() } else { ouvrir(c) } } label: {
            HStack(alignment: .center, spacing: 12) {
                AvatarAcheteur(profil: m.profil(c), initiale: initiale(c), taille: 38, vif: c.nonLu, anneau: c.nonLu)
                VStack(alignment: .leading, spacing: 3) {
                    // Colonne étroite : « Nouveau » s'efface le premier (l'anneau et le gras le disent déjà), puis le pseudo se coupe.
                    ViewThatFits(in: .horizontal) {
                        titreLigne(c, nouveau: true)
                        titreLigne(c, nouveau: false)
                    }
                    (Appli.estEnvoi(c.apercu) ? Text(Image(systemName: "shippingbox.fill")) + Text(" Colis envoyé")
                     : Appli.estRappelEnvoi(c.apercu) ? Text(Image(systemName: "shippingbox")) + Text(" Colis à envoyer")
                     : Text(Messagerie.enGras(c.apercu.isEmpty ? (c.details.last ?? "") : c.apercu, nom: c.acheteur))).font(.callout)
                        .foregroundStyle(c.nonLu ? Color.primary : Color.rrDoux).lineLimit(1)
                    // Avis sur l'offre : accepter, contre-proposition ou refuser (rien ne part sans ton clic).
                    if let a = avis, a.enAttente {
                        Label(a.titre, systemImage: a.symbole).font(.caption2.weight(.heavy)).foregroundStyle(a.couleur)
                            .padding(.horizontal, 7).padding(.vertical, 3).background(a.couleur.opacity(0.12), in: Capsule())
                            .help(a.raison)
                    }
                }
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Color.rrAccent).rotationEffect(.degrees(active ? 180 : 0))
            }
            .padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(active ? Color.rrAccent.opacity(0.14) : Color.rrCarte.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(active ? Color.rrAccent.opacity(0.7) : Color.rrTrait, lineWidth: active ? 1.5 : 1))
            .opacity(m.suppression == c.cle ? 0.4 : 1)
        }
        .auClavier().buttonStyle(.plain)
        .help(active ? "Replier la conversation" : "Ouvrir la conversation")
        .contextMenu {
            Button("Masquer cette conversation") { m.masquer(c) }
            Button("Bloquer cet utilisateur…", role: .destructive) { aBloquer = c }
            Button("Supprimer…", role: .destructive) { aSupprimer = c }
        }
    }

    // MARK: Conversation ouverte

    private var acheteurOuvert: String { m.fil.acheteur.isEmpty ? (ouverte?.acheteur ?? "") : m.fil.acheteur }

    private func conversation(_ c: ConversationLbc) -> some View {
        VStack(spacing: 0) {
            entete(c)
            ScrollViewReader { p in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if m.filCharge { ProgressView().frame(maxWidth: .infinity).padding() }
                        ForEach(Array(m.fil.affiches.enumerated()), id: \.element.id) { i, msg in
                            element(msg, precedent: i > 0 ? m.fil.affiches[i - 1] : nil).id(msg.id)
                                .transition(sansMouvement ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .animation(sansMouvement ? nil : .spring(response: 0.35, dampingFraction: 0.85), value: m.fil.affiches.count)
                }
                .modifier(OuvrirEnBas())
                .frame(minHeight: basse ? 60 : 100, maxHeight: .infinity)
                .onChange(of: m.fil.affiches.count) { _ in if let d = m.fil.affiches.last { withAnimation { p.scrollTo(d.id, anchor: .bottom) } } }
                .onAppear {
                    if let d = m.fil.affiches.last { p.scrollTo(d.id, anchor: .bottom) }
                    // Une fois la hauteur connue (petite fenêtre) : le dernier message reste visible.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if let d = m.fil.affiches.last { p.scrollTo(d.id, anchor: .bottom) } }
                }
            }
            .background(LinearGradient(colors: [Color.rrAccent.opacity(0.05), .clear], startPoint: .top, endPoint: .bottom))
            if m.ouverteBloquee {
                HStack(spacing: 10) {
                    Image(systemName: "nosign").font(.title3).foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Utilisateur bloqué").font(.headline)
                        Text("Le Bon Coin **ne vous laisse plus vous écrire**. Si tu changes d'avis, tu peux **débloquer ce compte** sur le site.").font(.callout).foregroundStyle(Color.rrDoux)
                    }
                    Spacer()
                }
                .padding(14).background(Color.red.opacity(0.07))
                .overlay(alignment: .top) { Rectangle().fill(Color.rrTrait).frame(height: 1) }
            } else {
                redaction
            }
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.rrFond))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.rrTrait))
    }

    private func entete(_ c: ConversationLbc) -> some View {
        let nom = acheteurOuvert.isEmpty ? "Conversation" : acheteurOuvert
        let prix = m.fil.annonce.first { $0.range(of: #"\d\s?€"#, options: .regularExpression) != nil }
        return HStack(spacing: 12) {
            // Fenêtre basse : la liste est cachée, on dit combien d'acheteurs il y a et on y revient d'un clic.
            if basse && liste.count > 1 {
                Button { m.fermerConversation() } label: { Label("\(liste.count) acheteurs", systemImage: "chevron.left").font(.callout.weight(.semibold)).foregroundStyle(Color.rrAccent).contentShape(Rectangle()) }
                    .auClavier().buttonStyle(.plain).fixedSize().help("Voir tous les acheteurs")
            }
            AvatarAcheteur(profil: m.profil(c), initiale: initiale(c), taille: 40, vif: true)
            VStack(alignment: .leading, spacing: 1) {
                // Note à côté du pseudo, ou dessous quand la colonne est étroite.
                let titre = Text(nom).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(1)
                if let p = m.profil(c) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) { titre.fixedSize(); NoteAcheteur(profil: p) }
                        VStack(alignment: .leading, spacing: 1) { titre; NoteAcheteur(profil: p) }
                    }
                } else { titre }
                Text(c.nom).font(.caption.weight(.semibold)).foregroundStyle(Color.rrDoux).lineLimit(1)
            }
            Spacer()
            if let p = prix {
                Text(p).font(.callout.weight(.heavy).monospacedDigit()).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4).background(Color.rrAccent, in: Capsule())
            }
            Menu {
                Button("Masquer cette conversation") { m.masquer(c) }
                Button("Bloquer cet utilisateur…", role: .destructive) { aBloquer = c }
                Button("Supprimer…", role: .destructive) { aSupprimer = c }
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
            .menuStyle(.borderlessButton).fixedSize()
            Button { m.fermerConversation() } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Color.rrDoux) }
                .auClavier().buttonStyle(.plain).help("Replier la conversation")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.rrCarte)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.rrTrait).frame(height: 1) }
    }

    @ViewBuilder private func element(_ msg: MessageLbc, precedent: MessageLbc?) -> some View {
        switch msg.genre {
        case .heure:
            Text(msg.texte).font(.caption2.weight(.semibold)).foregroundStyle(Color.rrDoux)
                .padding(.horizontal, 10).padding(.vertical, 3).background(Color.rrTrait.opacity(0.6), in: Capsule())
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        case .auto:
            carteLbc(msg).frame(maxWidth: .infinity).padding(.vertical, 6)
        case .message:
            if msg.cote == "centre" {
                Text(msg.texte).font(.caption).foregroundStyle(Color.rrDoux).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 4)
            } else {
                bulle(msg, suite: precedent?.genre == .message && precedent?.cote == msg.cote)
            }
        }
    }

    private func bulle(_ msg: MessageLbc, suite: Bool) -> some View {
        let moi = msg.cote == "moi"
        let initiale = String((acheteurOuvert.isEmpty ? "?" : acheteurOuvert).prefix(1)).uppercased()
        return HStack(alignment: .bottom, spacing: 8) {
            if moi { Spacer(minLength: 70) }
            else {
                AvatarAcheteur(profil: ouverte.flatMap { m.profil($0) }, initiale: initiale, taille: 26).opacity(suite ? 0 : 1)
            }
            VStack(alignment: moi ? .trailing : .leading, spacing: 3) {
                Text(msg.texte.replacingOccurrences(of: " €", with: "\u{00A0}€")).textSelection(.enabled).font(.system(size: 13.5))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .foregroundStyle(moi ? Color.white : Color.primary)
                    .background {
                        if moi {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.rrAccent)
                                .shadow(color: Color.rrAccent.opacity(0.25), radius: 6, y: 2)
                        } else {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.rrCarte)
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.rrTrait))
                                .shadow(color: Color.rrOmbre.opacity(0.08), radius: 4, y: 1)
                        }
                    }
                if !msg.meta.isEmpty { Text(msg.meta).font(.caption2).foregroundStyle(Color.rrDoux).padding(.horizontal, 6) }
            }
            if !moi { Spacer(minLength: 70) }
        }
        .padding(.top, suite ? 0 : 6)
    }

    /// Message automatique Le Bon Coin (offre, vente, envoi…) : une carte à part, avec son icône et sa couleur.
    private func carteLbc(_ msg: MessageLbc) -> some View {
        let t = msg.titreAuto.lowercased()
        let (icone, teinte): (String, Color) =
            t.contains("refus") || t.contains("expir") ? ("xmark.circle.fill", .red)
            : t.contains("offre") && t.contains("accept") ? ("checkmark.seal.fill", Teinte.vert.vif)
            : t.contains("offre") ? ("tag.fill", .blue)
            : t.contains("vendu") || t.contains("paiement") ? ("eurosign.circle.fill", Teinte.vert.vif)
            : t.contains("colis") || t.contains("commande") || t.contains("envoi") ? ("shippingbox.fill", Color.rrAlerte)
            : ("info.circle.fill", Color.rrAccent)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: icone).font(.system(size: 20)).foregroundStyle(teinte)
                .frame(width: 36, height: 36).background(teinte.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(Messagerie.enGras(msg.titreAuto, nom: acheteurOuvert)).font(.callout.weight(.heavy))
                    Spacer(minLength: 8)
                    Text("Le Bon Coin").font(.caption2.weight(.bold)).foregroundStyle(Color.rrDoux)
                }
                if !msg.corpsAuto.isEmpty { Text(Messagerie.enGras(msg.corpsAuto, nom: acheteurOuvert)).font(.callout).foregroundStyle(Color.rrDoux).textSelection(.enabled) }
                if !msg.meta.isEmpty { Text(msg.meta).font(.caption2).foregroundStyle(Color.rrDoux) }
            }
        }
        .padding(12).frame(maxWidth: 480, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.rrCarte))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(teinte.opacity(0.35), lineWidth: 1))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(teinte).frame(width: 4).padding(.vertical, 10) }
    }

    // MARK: Réponse

    private var peutEnvoyer: Bool { !m.envoi && !m.brouillon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// L'acheteur ne veut que quelques articles du lot (rien si tu as déjà répondu en dernier).
    private var demandePartie: DemandePartie? {
        guard let c = ouverte, !m.fil.dernierMoi, let a = m.articleDe(c, appli), a.estLot else { return nil }
        return PartieLot.dansFil(m.fil, cle: c.cle, lot: a, appli: appli)
    }

    private func bouton<C: View>(_ r: ReponseIA, _ forme: CGFloat, @ViewBuilder _ contenu: @escaping (Bool) -> C) -> some View {
        let choisie = m.brouillon == r.texte
        return Button { withAnimation(.easeOut(duration: 0.15)) { m.brouillon = r.texte } } label: {
            contenu(choisie)
                .background(RoundedRectangle(cornerRadius: forme, style: .continuous).fill(choisie ? AnyShapeStyle(Color.rrAccent) : AnyShapeStyle(Color.rrCarte)))
                .overlay(RoundedRectangle(cornerRadius: forme, style: .continuous).strokeBorder(choisie ? Color.clear : Color.rrTrait))
                .contentShape(RoundedRectangle(cornerRadius: forme, style: .continuous))
        }.auClavier().buttonStyle(.plain)
    }

    /// Mac : une ligne par réponse, toutes visibles sans faire glisser ; un clic la met en entier dans le message.
    /// iPhone : des cartes qui glissent.
    @ViewBuilder private var propositions: some View {
        #if os(macOS)
        if basse {
            // Fenêtre basse : les titres seulement, côte à côte ; la conversation garde la hauteur.
            // Titres entiers si la place le permet, sinon largeurs égales.
            ViewThatFits(in: .horizontal) { titresReponses(entiers: true); titresReponses(entiers: false) }
        } else { VStack(spacing: 5) {
            ForEach(m.reponses) { r in
                bouton(r, 11) { choisie in
                    HStack(spacing: 8) {
                        Text(r.titre.isEmpty ? "Réponse" : r.titre).font(.caption.weight(.heavy)).foregroundStyle(choisie ? Color.white : Color.rrAccent).lineLimit(1).fixedSize()
                        Text(Messagerie.enGras(r.texte, nom: acheteurOuvert)).font(.caption).foregroundStyle(choisie ? Color.white : Color.rrDoux).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 10).frame(height: 28)
                }.help(r.texte)
            }
        } }
        #else
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(m.reponses) { r in
                    bouton(r, 14) { choisie in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(r.titre.isEmpty ? "Réponse" : r.titre).font(.caption.weight(.heavy)).foregroundStyle(choisie ? Color.white : Color.rrAccent)
                            Text(Messagerie.enGras(r.texte, nom: acheteurOuvert)).font(.caption).foregroundStyle(choisie ? Color.white.opacity(0.92) : Color.rrDoux).lineLimit(4).multilineTextAlignment(.leading)
                        }.frame(width: 190, alignment: .leading).padding(10)
                    }.help("Placer cette réponse dans le message (tu peux la modifier)")
                }
            }.padding(.vertical, 2)
        }
        #endif
    }

    #if os(macOS)
    private func titresReponses(entiers: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(m.reponses) { r in
                bouton(r, 14) { choisie in
                    Text(r.titre.isEmpty ? "Réponse" : r.titre).font(.caption.weight(.heavy)).foregroundStyle(choisie ? Color.white : Color.rrAccent)
                        .lineLimit(1).minimumScaleFactor(0.8).fixedSize(horizontal: entiers, vertical: false)
                        .padding(.horizontal, entiers ? 10 : 8).frame(maxWidth: entiers ? nil : .infinity).frame(height: 28)
                }.help(r.texte)
            }
        }.frame(maxWidth: entiers ? nil : .infinity, alignment: .leading)
    }
    #endif

    private var redaction: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let d = demandePartie { CartePartieLot(demande: d, brouillon: $m.brouillon) }
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Color.rrAccent)
                Text("L'IA te propose").font(.callout.weight(.heavy))
                if m.iaCharge { ProgressView().controlSize(.small) }
                Spacer()
                Button { Task { await m.proposer() } } label: { Label("Autres idées", systemImage: "arrow.triangle.2.circlepath") }
                    .auClavier().buttonStyle(.borderless).foregroundStyle(Color.rrAccent).disabled(m.iaCharge)
            }
            if !m.iaErreur.isEmpty { Text(m.iaErreur).font(.callout).foregroundStyle(Color.rrAlerte) }
            else if m.fil.dernierMoi && m.reponses.isEmpty && !m.iaCharge { Text("Tu as **répondu en dernier** : je te proposerai une réponse **dès que l'acheteur écrit**.").font(.callout).foregroundStyle(Color.rrDoux) }
            else if !m.resume.isEmpty && !basse { Text(Messagerie.enGras(m.resume, nom: acheteurOuvert)).font(.callout).foregroundStyle(Color.rrDoux).lineLimit(2) }
            if !m.reponses.isEmpty { propositions }
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars").foregroundStyle(Color.rrAccent)
                TextField("Ta consigne : « propose 40 € »", text: $consigne).textFieldStyle(.plain).focused($champ, equals: .consigne)
                    .onSubmit { let c = consigne; consigne = ""; Task { await m.proposer(c) } }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.rrAccent.opacity(0.07), in: Capsule())
            HStack(alignment: .bottom, spacing: 10) {
                TextEditor(text: $m.brouillon).focused($champ, equals: .message).font(.system(size: 13.5)).frame(minHeight: 44, maxHeight: 130).scrollContentBackground(.hidden)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.rrCarte))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(peutEnvoyer ? Color.rrAccent.opacity(0.6) : Color.rrTrait))
                Button { Task { await m.envoyer() } } label: {
                    ZStack {
                        Circle().fill(peutEnvoyer ? Color.rrAccent : Color.rrAccent.opacity(0.15)).frame(width: 42, height: 42)
                            .shadow(color: Color.rrAccent.opacity(peutEnvoyer ? 0.4 : 0), radius: 8, y: 2)
                        if m.envoi { ProgressView().controlSize(.small) }
                        else { Image(systemName: "paperplane.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(peutEnvoyer ? Color.white : Color.rrAccent.opacity(0.6)) }
                    }
                }
                // ⌘↩ enregistre déjà la fiche : l'envoi passe par ⇧⌘↩.
                .auClavier().buttonStyle(.plain).keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(!peutEnvoyer)
                .help("Envoie ce message à l'acheteur sur Le Bon Coin (⇧⌘↩)")
                .scaleEffect(peutEnvoyer ? 1 : 0.92).animation(.spring(response: 0.3, dampingFraction: 0.6), value: peutEnvoyer)
            }
            if !m.avis.isEmpty { Text(m.avis).font(.callout).foregroundStyle(Color.rrAlerte) }
        }
        .padding(14)
        .background(Color.rrCarte)
        .overlay(alignment: .top) { Rectangle().fill(Color.rrTrait).frame(height: 1) }
    }
}

/// Une conversation s'ouvre sur son dernier message.
private struct OuvrirEnBas: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, iOS 17.0, *) { content.defaultScrollAnchor(.bottom) } else { content }
    }
}
