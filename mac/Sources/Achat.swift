import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

private extension String {
    /// Les mots entre ** en gras. Jamais pour un texte venu d'une annonce : il pourrait contenir un lien.
    var gras: AttributedString { (try? AttributedString(markdown: self)) ?? AttributedString(self) }
}

/// Un article vu dans l'annonce, avec sa cote quand elle a été trouvée.
struct ArticleVu: Identifiable {
    let id = UUID()
    let brut: [String: Any]
    var cote: [String: Any]? = nil
    private func t(_ k: String) -> String { brut[k] as? String ?? "" }
    var titre: String { t("titre") }
    var copie: Bool { t("origine") == "repro" }
    var details: String {
        let contenu = Libelles.contenus(pour: t("plateforme")).first { !$0.0.isEmpty && $0.0 == t("contenu") }?.1 ?? ""
        let etat = Libelles.etats.first { !$0.0.isEmpty && $0.0 == t("etat") }?.1 ?? ""
        return [t("plateforme"), t("region"), contenu, etat].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private func n(_ k: String) -> Double? { (cote?[k] as? NSNumber)?.doubleValue }
    /// Une reproduction ne se compare pas à la cote de l'original.
    var revente: Double? { copie || cote == nil ? nil : ReglesAchat.revente(probable: n("probable"), conseille: n("conseille"), bas: n("bas"), haut: n("haut")) }
    var conseille: Double? { n("conseille") }
    var releves: Int { (cote?["releves"] as? [Any])?.count ?? 0 }
}

/// « Je l'achète ou pas ? » : le lien d'une annonce (ou le nom d'un jeu) donne la cote, le bénéfice probable et le prix
/// à ne pas dépasser. Rien n'est envoyé au vendeur, rien n'est acheté.
struct AchatOuPas: View {
    @ObservedObject var appli: Appli
    private enum Etape { case saisie, lecture, reconnaissance, cote, resultat }
    @State private var etape = Etape.saisie
    @State private var saisie = ""
    @State private var lien: URL? = nil
    @State private var titre = ""
    @State private var prix: Double? = nil
    @State private var frais: Double? = nil
    @State private var photo: NSImage? = nil
    @State private var articles: [ArticleVu] = []
    @State private var autres = 0
    @State private var alertes: [String] = []
    @State private var message = ""
    @State private var ajout = false
    @State private var travail: Task<Void, Never>? = nil
    @State private var lecteur = LecteurAnnonce()
    @AppStorage("achatObjectif") private var objectif = ReglesAchat.objectifParDefaut
    @FocusState private var champ: Bool
    private func fermer() { arreter(); appli.achatOuvert = false }
    private func arreter() { travail?.cancel(); travail = nil; lecteur.fermer() }

    var body: some View {
        #if os(iOS)
        ScrollView { contenu.padding(20) }
        #else
        contenu.padding(26).frame(width: 600)
        #endif
    }
    private var contenu: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Je l'achète ou pas ?").font(.title2.weight(.bold))
                Spacer()
                Button(etape == .resultat ? "Fermer" : "Annuler") { fermer() }.boutonVerre().keyboardShortcut(.cancelAction)
            }
            switch etape {
            case .saisie: demande
            case .resultat: resultat
            default: attente
            }
            if !message.isEmpty { Text(message.gras).foregroundStyle(Color.rrAlerte).fixedSize(horizontal: false, vertical: true) }
        }
        .onAppear { if ProcessInfo.processInfo.environment["RR_DEMO"] == "achat" { exemple() } else { champ = true } }
        .onDisappear { arreter() }
    }

    // MARK: Demander

    private var demande: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Colle le **lien** d'une annonce **Le Bon Coin** ou **eBay**. Tu l'as vu en brocante ? Écris juste **le nom du jeu et sa console**.")
                .foregroundStyle(Color.rrDoux).fixedSize(horizontal: false, vertical: true)
            TextField(invite: "https://www.leboncoin.fr/ad/…", text: $saisie).textFieldStyle(StyleChamp()).focused($champ).onSubmit { verifier() }
            HStack {
                Spacer()
                Button { verifier() } label: { Label("Vérifier", systemImage: "sparkle.magnifyingglass") }
                    .boutonVerre(principal: true).controlSize(.large).keyboardShortcut(.defaultAction)
                    .disabled(saisie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
    private var attente: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text(etape == .lecture ? "Je lis l'annonce…" : etape == .reconnaissance ? "Je regarde ce qui est vendu…" : articles.count > 1 ? "Je cherche la cote des \(articles.count) articles…" : "Je cherche combien il se revend…").font(.headline)
            if !titre.isEmpty { Text(titre).foregroundStyle(Color.rrDoux).lineLimit(1) }
            if etape == .cote { Text("Jusqu'à deux minutes").font(.caption).foregroundStyle(Color.rrDoux) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
    }

    private func verifier() {
        let t = saisie.trimmingCharacters(in: .whitespacesAndNewlines)
        guard etape == .saisie, !t.isEmpty else { return }
        message = ""; lien = ReglesAchat.lien(t); prix = nil; frais = nil; photo = nil; articles = []; alertes = []; autres = 0; titre = ""
        if lien == nil && ReglesAchat.contientUnLien(t) {
            message = "Je lis seulement les annonces **Le Bon Coin** et **eBay**. Colle le lien d'une annonce, ou écris le nom du jeu."; return
        }
        travail = Task { await chercher(t) }
    }
    private func chercher(_ t: String) async {
        do {
            var a = AnnonceLue(titre: String(t.prefix(200)))
            if let u = lien {
                etape = .lecture
                a = try await lecteur.lire(u, dans: appli.fenetre)
                titre = a.titre; prix = a.prix
                if let p = a.photo, let (d, _) = try? await URLSession.shared.data(from: p) { photo = NSImage(data: d) }
            }
            titre = a.titre
            try Task.checkCancellation()
            etape = .reconnaissance
            let p = photo.flatMap { jpegData($0, max: 1200, poids: 450_000) }
            var corps: [String: Any] = ["titre": a.titre, "texte": a.texte]
            if let p = p { corps["photo"] = p }
            let j = try await API.json("POST", "/api/ia/achat", corps)
            try Task.checkCancellation()
            articles = (j["articles"] as? [[String: Any]] ?? []).map { ArticleVu(brut: $0) }
            autres = (j["autres"] as? NSNumber)?.intValue ?? 0
            alertes = j["alertes"] as? [String] ?? []
            etape = .cote
            await coter(p)
            try Task.checkCancellation()
            etape = .resultat
        } catch is CancellationError {
        } catch let e as EchecLecture {
            etape = .saisie
            switch e {
            case .disparue: message = "Cette annonce n'est **plus en ligne**."
            case .verification: message = "Le site veut vérifier que tu n'es pas un robot. Écris plutôt **le nom du jeu et sa console**, tu ajouteras le prix ensuite."
            case .illisible: message = "Je n'arrive pas à lire cette annonce. Écris plutôt **le nom du jeu et sa console**, tu ajouteras le prix ensuite."
            }
        } catch {
            guard !Task.isCancelled else { return }
            etape = .saisie; message = (error as? ErreurRR)?.message ?? "RetroRevente ne répond pas. Vérifie ta connexion, puis réessaie."
        }
    }
    /// Toutes les cotes en même temps : un lot ne prend pas plus longtemps qu'un article seul.
    /// La photo ne sert que pour un article seul (celle d'un lot montre tout à la fois).
    private func coter(_ photo: String?) async {
        let seul = articles.count == 1
        let taches: [(Int, Task<Cote?, Error>)] = articles.enumerated().filter { !$0.element.copie }.map { i, a in
            var o = a.brut; if seul, let p = photo { o["photo"] = p }
            let objet = o
            return (i, Task { @MainActor in (try await API.json("POST", "/api/ia/cote", ["objet": objet])["cote"] as? [String: Any]).flatMap { Cote($0) } })
        }
        var echec = ""
        for (i, t) in taches {
            do { articles[i].cote = try await t.value?.brut as? [String: Any] }
            catch { echec = (error as? ErreurRR)?.message ?? "La recherche de prix n'a pas répondu à temps. Réessaie dans un instant." }
        }
        if !articles.contains(where: { $0.revente != nil }), !articles.contains(where: \.copie) { message = echec.isEmpty ? "Je n'ai pas trouvé de prix pour cet article." : echec }
    }

    // MARK: Répondre

    private var cotes: [ArticleVu] { articles.filter { $0.revente != nil } }
    private var revente: Double { cotes.reduce(0) { $0 + ($1.revente ?? 0) } }
    private var sansCote: Int { articles.count - cotes.count + autres }

    private var resultat: some View {
        let b = cotes.isEmpty ? nil : ReglesAchat.bilan(prix: prix, frais: frais, revente: revente, objectif: objectif)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                if let i = photo { Image(nsImage: i).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(articles.count == 1 ? articles[0].titre : titre).font(.headline).lineLimit(2)
                    Text(articles.count == 1 ? articles[0].details : "\(articles.count + autres) articles").font(.callout).foregroundStyle(Color.rrDoux).lineLimit(2)
                }
                Spacer(minLength: 0)
                if let u = lien { Button("Voir l'annonce") { NSWorkspace.shared.open(u) }.boutonVerre() }
            }
            if let b = b { verdict(b); chiffres(b) } else if articles.contains(where: \.copie) { copie }
            // Un gros lot défile dans sa liste : les boutons restent à l'écran, même dans une petite fenêtre.
            if articles.count > 4 { ScrollView { liste.padding(.trailing, 12) }.frame(height: 132) } else if articles.count > 1 { liste }
            let notes = remarques
            if !notes.isEmpty || !alertes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(alertes, id: \.self) { remarque(Text(verbatim: $0)) }
                    ForEach(notes, id: \.self) { remarque(Text($0.gras)) }
                }
            }
            HStack(spacing: 10) {
                Button { recommencer() } label: { Label("Une autre", systemImage: "arrow.uturn.backward") }.boutonVerre().controlSize(.large)
                Spacer()
                if b != nil {
                    Button { acheter() } label: {
                        if ajout { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Je l'ajoute…") } } else { Label("Je l'ai acheté", systemImage: "plus") }
                    }
                    .boutonVerre(principal: true).controlSize(.large).disabled(ajout)
                    .help(cotes.count > 1 ? "Crée une fiche par article, avec sa part du prix d'achat et sa cote" : "Crée sa fiche, avec le prix d'achat et la cote")
                }
            }
        }
    }
    private func verdict(_ b: BilanAchat) -> some View {
        let max_ = Libelles.prix(b.prixMax)
        let (symbole, couleur, t, d): (String, Color, String, String) = {
            switch b.verdict {
            case .acheter: return ("checkmark.circle.fill", Teinte.vert.vif, "Oui, achète-le", "Il te reste assez de marge. Ne dépasse pas **\(max_)**.")
            case .negocier: return ("arrow.left.arrow.right.circle.fill", Teinte.jaune.vif, "Oui, mais négocie", "À ce prix, ton bénéfice est trop petit. Propose **\(max_)** au plus.")
            case .laisser: return ("xmark.circle.fill", Color.rrTexteFort, "Non, laisse-le", b.prixMax == nil ? "Il se revend **trop peu** pour rembourser l'achat et la livraison." : "Il faudrait le payer **\(max_)** au plus : trop loin du prix demandé.")
            case .sansPrix: return ("eurosign.circle.fill", Color.rrTexteFort, "Pas plus de \(max_)", "Écris le **prix demandé** pour savoir si c'est une bonne affaire.")
            }
        }()
        return HStack(spacing: 14) {
            Image(systemName: symbole).font(.system(size: 34)).foregroundStyle(couleur)
            VStack(alignment: .leading, spacing: 3) {
                Text(t).font(.title3.weight(.bold)).foregroundStyle(Color.rrTexteFort)
                Text(d.gras).foregroundStyle(Color.rrDoux).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16).background(Color.rrCreux, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
    private func chiffres(_ b: BilanAchat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                chiffre("Se revend environ", Libelles.prix(b.revente))
                chiffre("Bénéfice probable", b.benefice.map { ($0 < 0 ? "−" : "") + Libelles.prix(abs($0)) } ?? "—")
                chiffre("Prix maximum", b.prixMax.map { Libelles.prix($0) } ?? "—")
            }
            TraitFin()
            HStack(spacing: 16) {
                HStack(spacing: 8) { Text("Prix demandé"); ChampNombre(valeur: $prix).textFieldStyle(StyleChamp()).frame(width: 76) }
                HStack(spacing: 8) { Text("Livraison et frais"); ChampNombre(valeur: $frais).textFieldStyle(StyleChamp()).frame(width: 76) }
                    .help("Le port et la protection acheteur, affichés par le site au moment de payer")
                Spacer(minLength: 0)
            }
            HStack(spacing: 12) {
                Text("Bénéfice visé")
                Pastilles($objectif, ReglesAchat.objectifs)
                Spacer(minLength: 0)
            }.help("La part du prix de revente que tu veux garder (5 € au moins)")
        }
        .font(.callout)
    }
    private func chiffre(_ nom: String, _ valeur: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(nom).font(.caption).foregroundStyle(Color.rrDoux)
            Text(valeur).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(Color.rrTexteFort)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var copie: some View {
        Text("C'est sans doute une **reproduction** : elle ne vaut pas la cote de l'original. **Laisse-la.**").fixedSize(horizontal: false, vertical: true)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.rrCreux, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    private var liste: some View {
        VStack(spacing: 0) {
            ForEach(Array(articles.enumerated()), id: \.element.id) { i, a in
                if i > 0 { TraitFin() }
                HStack(spacing: 10) {
                    Text(a.titre).lineLimit(1)
                    Text(a.details).font(.caption).foregroundStyle(Color.rrDoux).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(a.copie ? "Copie" : a.revente.map { Libelles.prix($0) } ?? "Sans cote").monospacedDigit().fontWeight(.semibold)
                }.font(.callout).padding(.vertical, 7)
            }
        }
    }
    private func remarque(_ t: Text) -> some View {
        Label { t.fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.rrAlerte) }.font(.callout)
    }
    /// Ce que le calcul ne sait pas, à la suite de ce que l'annonce montre (alertes).
    private var remarques: [String] {
        var l: [String] = []
        if articles.count + autres > 1, sansCote > 0, !cotes.isEmpty { l.append("**\(sansCote) article\(sansCote > 1 ? "s" : "") sans cote** : pas compté\(sansCote > 1 ? "s" : "") dans le calcul.") }
        if cotes.count == 1, cotes[0].releves < 3 { l.append("**Peu de prix trouvés** : garde une marge plus grande.") }
        if lien != nil, frais == nil, !cotes.isEmpty { l.append("**Livraison pas encore comptée** : ajoute-la si tu ne vas pas le chercher.") }
        return l
    }
    private func recommencer() { arreter(); etape = .saisie; saisie = ""; message = ""; DispatchQueue.main.async { champ = true } }

    /// Une fiche par article coté : prix d'achat (sa part, livraison comprise), cote et prix conseillé. Rien n'est publié.
    private func acheter() {
        guard !ajout, !cotes.isEmpty else { return }
        ajout = true; message = ""
        let l = cotes, parts = prix.map { ReglesAchat.parts($0 + max(0, frais ?? 0), l.map { $0.revente ?? 0 }) }, source = lien?.absoluteString
        Task {
            var faits: [UUID] = [], premier: String? = nil
            do {
                for (i, a) in l.enumerated() {
                    var o = a.brut
                    if (o["origine"] as? String ?? "").isEmpty { o["origine"] = nil }
                    o["cote"] = a.cote; o["prixDemande"] = a.conseille ?? a.revente
                    if let p = parts { o["prixAchat"] = p[i] }
                    if let s = source { o["notes"] = "Acheté ici : " + s }
                    let n = try await appli.creerBrut(o, photo: nil)
                    premier = premier ?? n.id; faits.append(a.id)
                }
                try? await appli.chargerProfil()
                appli.message = l.count > 1 ? "\(l.count) fiches créées. Ajoute leurs photos quand tu les as reçus." : "Fiche créée. Ajoute ses photos quand tu l'as reçu."
                fermer()
                if l.count == 1, let id = premier { appli.selection = id }
            } catch {
                // Les fiches déjà créées sortent de la liste : un second clic ne les crée pas deux fois.
                let k = faits.count
                if k > 0, let p = parts { prix = p.dropFirst(k).reduce(0, +); frais = nil }
                articles.removeAll { faits.contains($0.id) }
                message = ((error as? ErreurRR)?.message ?? "Création impossible.") + (k > 0 ? " \(k) fiche\(k > 1 ? "s" : "") déjà créée\(k > 1 ? "s" : "")." : "")
                ajout = false
            }
        }
    }

    /// Captures (RR_DEMO=achat) : RR_DEMO_ACHAT = saisie, lot, ou le prix demandé.
    private func exemple() {
        let v = ProcessInfo.processInfo.environment["RR_DEMO_ACHAT"] ?? "28"
        guard v != "saisie" else { return }
        let c: (Double) -> [String: Any] = { ["probable": $0, "conseille": ($0 * 1.1).rounded(), "bas": $0 - 8, "haut": $0 + 9, "releves": [["site": "eBay"], ["site": "eBay"], ["site": "PriceCharting"]]] }
        lien = URL(string: "https://www.leboncoin.fr/ad/jeux_video/2987654321")
        func jeu(_ t: String, _ x: Double) -> ArticleVu { ArticleVu(brut: ["titre": t, "categorie": "jeux", "plateforme": "Nintendo 64", "region": "PAL EUR", "etat": "bon", "contenu": "seul"], cote: c(x)) }
        if v == "lot" { titre = "Lot Nintendo 64, 4 jeux"; articles = [jeu("Banjo-Kazooie", 32), jeu("Super Mario 64", 30), jeu("Lylat Wars", 18)]; autres = 1; prix = 45; frais = 6 }
        else { articles = [jeu("Banjo-Kazooie", 52)]; titre = "Banjo-Kazooie N64"; prix = Double(v); frais = 5; alertes = ["L'étiquette est abîmée sur la photo."] }
        etape = .resultat
    }
}
