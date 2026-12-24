// Vente sur Le Bon Coin et eBay : une seule façon de montrer les deux sites, partout dans l'app.
// Mêmes pastilles, mêmes états (en ligne, en validation, plus en ligne, pas encore en vente), même carte.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// Les deux sites où un article se vend.
enum Plateforme: String, CaseIterable {
    case lbc, ebay
    var nom: String { self == .lbc ? "Le Bon Coin" : "eBay" }
    var court: String { self == .lbc ? "LBC" : "eBay" }
    var couleur: Color { Color(nsColor: NSColor(hex: self == .lbc ? 0xEC5A13 : 0x0064D2)) }
}

/// Pastille « LBC » ou « eBay », aux couleurs du site.
struct PastillePlateforme: View {
    let p: Plateforme
    var contour = false
    var body: some View {
        Text(p.court).font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(p.couleur, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(contour ? 0.9 : 0), lineWidth: 1.5))
            .fixedSize()
    }
}

/// Où en est l'annonce d'un site.
enum EtatVente {
    case enLigne, validation, plusEnLigne, pasEncore, vendu
    var libelle: String {
        switch self {
        case .enLigne: return "En ligne"
        case .validation: return "En validation"
        case .plusEnLigne: return "Plus en ligne"
        case .pasEncore: return "Pas encore en vente"
        case .vendu: return "Vendu"
        }
    }
    var symbole: String {
        switch self {
        case .enLigne: return "dot.radiowaves.left.and.right"
        case .validation: return "hourglass"
        case .plusEnLigne: return "exclamationmark.triangle.fill"
        case .pasEncore: return "circle.dashed"
        case .vendu: return "checkmark.seal.fill"
        }
    }
    var couleurs: (fond: Color, texte: Color) {
        switch self {
        case .enLigne: return Libelles.couleursStatut("en_vente")
        case .validation, .plusEnLigne: return (Color.rrAlerte.opacity(0.16), Color.rrDyn(0x8A4A00, 0xFFC07A))
        case .pasEncore: return (Color.rrTrait, Color.rrDoux)
        case .vendu: return (Color.rrAccent.opacity(0.14), Color.rrAccent)
        }
    }
}

/// Pastille d'état d'une annonce (« En ligne », « Pas encore en vente »…).
struct PastilleEtat: View {
    let etat: EtatVente
    var body: some View {
        let c = etat.couleurs
        Label { Text(etat.libelle) } icon: { Image(systemName: etat.symbole).font(.system(size: 9, weight: .bold)) }
            .labelStyle(StatsLabel())
            .font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(c.texte)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(c.fond, in: Capsule()).fixedSize()
    }
}

// MARK: Cartes de la fiche : une seule forme, pour que tous les bords s'alignent

enum Carte {
    /// Marge intérieure de toutes les cartes de la fiche (titres, champs et boutons alignés d'une carte à l'autre).
    static let marge: CGFloat = 16
    /// Arrondi de toutes les cartes.
    static let arrondi: CGFloat = 20
}

extension View {
    /// Fond plein d'une carte : blanc franc en clair, violet profond en sombre, trait pêche et ombre douce.
    /// (Le verre laissait un bord gauche flou et inégal d'une carte à l'autre.)
    func fondCarte(_ arrondi: CGFloat = Carte.arrondi) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: arrondi, style: .continuous).fill(Color.rrCarte)
                .shadow(color: Color.rrOmbre.opacity(0.07), radius: 10, y: 3))
            .overlay(RoundedRectangle(cornerRadius: arrondi, style: .continuous).strokeBorder(Color.rrTrait, lineWidth: 1))
    }
    /// Carte de couleur (chiffres, trophées gagnés) : pastel franc, un peu plus léger vers le bas.
    func fondTeinte(_ teinte: Teinte, _ arrondi: CGFloat = Carte.arrondi) -> some View {
        self
            .background(LinearGradient(colors: [teinte.pastel, teinte.pastel.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: arrondi, style: .continuous))
            .background(RoundedRectangle(cornerRadius: arrondi, style: .continuous).fill(Color.rrCarte)
                .shadow(color: Color.rrOmbre.opacity(0.10), radius: 10, y: 4))
            .overlay(RoundedRectangle(cornerRadius: arrondi, style: .continuous).strokeBorder(teinte.vif.opacity(0.22), lineWidth: 1))
    }
}

extension Text {
    /// Phrase d'explication sous un titre : prune, jamais coupée.
    func explication() -> some View { self.font(.callout).foregroundStyle(Color.rrDoux).fixedSize(horizontal: false, vertical: true) }
}

/// Carte de la fiche : en-tête (icône, titre, et à droite un bouton facultatif) puis le contenu.
func carteFiche<D: View, C: View>(_ titre: String, _ symbole: String, etire: Bool = false,
                                  @ViewBuilder droite: () -> D, @ViewBuilder _ contenu: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
            Image(systemName: symbole).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.rrAccent).frame(width: 20)
            Text(titre).font(.headline)
            Spacer(minLength: 8)
            droite()
        }
        .frame(minHeight: 22)
        contenu()
    }
    .padding(Carte.marge)
    .frame(maxWidth: .infinity, maxHeight: etire ? .infinity : nil, alignment: .topLeading)
    .fondCarte()
}
func carteFiche<C: View>(_ titre: String, _ symbole: String, etire: Bool = false, @ViewBuilder _ contenu: () -> C) -> some View {
    carteFiche(titre, symbole, etire: etire, droite: { EmptyView() }, contenu)
}

/// Tuile d'un site dans « Où c'est en vente » : pastille, nom, état, menu ; puis le contenu propre au site.
func tuileVente<M: View, C: View>(_ p: Plateforme, etat: EtatVente, @ViewBuilder menu: () -> M, @ViewBuilder _ contenu: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 8) {
            PastillePlateforme(p: p)
            Text(p.nom).font(.system(size: 15, weight: .bold, design: .rounded))
            PastilleEtat(etat: etat)
            Spacer(minLength: 0)
            menu()
        }
        .frame(minHeight: 24)
        contenu()
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(p.couleur.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.couleur.opacity(0.25), lineWidth: 1))
}

/// Boutons d'une tuile ou d'une carte, alignés à droite.
func rangeeBoutons<C: View>(@ViewBuilder _ c: () -> C) -> some View {
    HStack(spacing: 8) { Spacer(minLength: 0); c() }
}
