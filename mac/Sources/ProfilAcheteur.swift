import SwiftUI

// Profil Le Bon Coin de l'acheteur : photo, note et nombre d'avis, lus par lbc.js (profilLu) dans la conversation.
// La liste des conversations du Bon Coin ne les donne pas : on les garde dès qu'une conversation a été lue une fois.

struct ProfilAcheteur: Equatable, Codable {
    var nom = "", avatar = "", note: Double? = nil, avis: Int? = nil

    init(nom: String, avatar: String = "", note: Double? = nil, avis: Int? = nil) { self.nom = nom; self.avatar = avatar; self.note = note; self.avis = avis }
    init?(_ d: [String: Any]?) {
        guard let d = d, let n = d["nom"] as? String, !n.isEmpty else { return nil }
        nom = n; avatar = d["avatar"] as? String ?? ""
        note = (d["note"] as? NSNumber)?.doubleValue; avis = (d["avis"] as? NSNumber)?.intValue
    }
    var adresse: URL? { avatar.hasPrefix("https://") || avatar.hasPrefix("data:image/") ? URL(string: avatar) : nil }
    var noteTexte: String? {
        note.map { ($0 == $0.rounded() ? String(Int($0)) : String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",")) }
    }
    /// Une lecture pendant que la fiche se charge (photo ou note pas encore là) n'efface pas ce qu'on savait.
    func complete(par ancien: ProfilAcheteur?) -> ProfilAcheteur {
        guard let a = ancien, a.nom == nom else { return self }
        var p = self
        if p.avatar.isEmpty { p.avatar = a.avatar }
        if p.note == nil, a.note != nil { p.note = a.note; p.avis = a.avis }
        if p.avis == nil { p.avis = a.avis }
        return p
    }

    // MARK: Mémoire, sur cet appareil seulement
    private static let cleReglage = "profilsAcheteurs"
    static func charger() -> [String: ProfilAcheteur] {
        UserDefaults.standard.data(forKey: cleReglage).flatMap { try? JSONDecoder().decode([String: ProfilAcheteur].self, from: $0) } ?? [:]
    }
    static func enregistrer(_ l: [String: ProfilAcheteur]) {
        if let d = try? JSONEncoder().encode(l) { UserDefaults.standard.set(d, forKey: cleReglage) }
    }
}

extension Messagerie {
    /// Clé stable : l'adresse de la conversation, sinon le pseudo (les autres clés changent à chaque message).
    private func cleProfil(_ c: ConversationLbc) -> String { c.cle.hasPrefix("t:") ? "nom:" + c.acheteur.lowercased() : c.cle }
    func profil(_ c: ConversationLbc) -> ProfilAcheteur? { profils[cleProfil(c)] }

    /// Garde le profil lu avec un fil, seulement s'il porte bien le pseudo de cette conversation (la page change en deux temps).
    func retenirProfil(_ f: FilLbc, _ c: ConversationLbc) {
        guard let lu = f.profil, !c.acheteur.isEmpty, lu.nom.lowercased() == c.acheteur.lowercased() else { return }
        let cle = cleProfil(c), p = lu.complete(par: profils[cle])
        guard profils[cle] != p else { return }
        var l = profils
        // Conversations disparues : on fait le ménage au-delà de 300 profils.
        if l.count >= 300 { let vues = Set((conversations + ecartees).map(cleProfil)); l = l.filter { vues.contains($0.key) } }
        l[cle] = p; profils = l
        ProfilAcheteur.enregistrer(l)
    }
}

/// Photo de l'acheteur dans un rond ; son initiale tant qu'il n'y a pas de photo (ou qu'elle ne se charge pas).
struct AvatarAcheteur: View {
    let profil: ProfilAcheteur?, initiale: String, taille: CGFloat
    var vif = false
    /// Non lu : un anneau, car la photo recouvre le rond orange.
    var anneau = false
    var body: some View {
        Circle().fill(vif ? AnyShapeStyle(Color.rrDegrade) : AnyShapeStyle(Color.rrAccent.opacity(0.16)))
            .overlay(Text(initiale).font(.system(size: taille * 0.4, weight: .heavy, design: .rounded)).foregroundStyle(vif ? Color.white : Color.rrAccent))
            .overlay {
                if let u = profil?.adresse {
                    AsyncImage(url: u) { phase in
                        if let i = phase.image { i.resizable().scaledToFill().frame(width: taille, height: taille).clipShape(Circle()) }
                    }
                }
            }
            .frame(width: taille, height: taille)
            .overlay { if anneau { Circle().strokeBorder(Color.rrAccent, lineWidth: 2.5) } }
            .accessibilityHidden(true)
    }
}

/// « ★ 4,8 (46) » dans la liste, « ★ 4,8 · 46 avis » en tête de conversation, « Aucun avis » si Le Bon Coin n'en montre pas.
struct NoteAcheteur: View {
    let profil: ProfilAcheteur
    var court = false
    private var parle: String {
        guard let n = profil.noteTexte else { return "Aucun avis sur Le Bon Coin" }
        return "Note de \(n) sur 5" + (profil.avis.map { ", \($0) avis sur Le Bon Coin" } ?? "")
    }
    var body: some View {
        if profil.note != nil || profil.avis == 0 {
            HStack(spacing: 3) {
                if let n = profil.noteTexte {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color.rrAccent)
                    Text(n).font(.caption.weight(.heavy)).foregroundStyle(Color.primary)
                    if let a = profil.avis { Text(court ? "(\(a))" : "· \(a) avis").font(.caption.weight(.semibold)).foregroundStyle(Color.rrDoux) }
                } else {
                    Text("Aucun avis").font(.caption.weight(.bold)).foregroundStyle(Color.rrDoux)
                }
            }
            .monospacedDigit().lineLimit(1).fixedSize()
            .help(parle).accessibilityElement(children: .ignore).accessibilityLabel(parle)
        }
    }
}
