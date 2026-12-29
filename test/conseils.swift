// Essai des règles de conseils (mac/Sources/ReglesConseils.swift), sans l'app :
//   mkdir -p /tmp/c && cp test/conseils.swift /tmp/c/main.swift && swiftc mac/Sources/ReglesConseils.swift /tmp/c/main.swift -o /tmp/c/essai && /tmp/c/essai
import Foundation

var rates = 0
func verifier(_ nom: String, _ ok: Bool) { if !ok { rates += 1; print("RATÉ :", nom) } }
func faits(_ f: (inout FaitsArticle) -> Void) -> [RegleConseil] {
    var a = FaitsArticle(); a.surLbc = true; a.surEbay = true; a.prix = 45; a.conseille = 45; a.photos = 4; a.jours = 5
    f(&a); return ReglesConseils.pour(a)
}

verifier("tout va bien : aucun conseil", faits { _ in }.isEmpty)
verifier("vues sans message, prix au-dessus de la cote : baisser à la cote", {
    let c = faits { $0.prix = 55; $0.vues = 128; $0.favoris = 7; $0.jours = 20 }.first
    return c?.genre == .baisser && c?.prix == 45 && c?.raison.contains("128 vues") == true
}())
verifier("on discute déjà : pas de conseil de prix", !faits { $0.prix = 55; $0.vues = 128; $0.jours = 20; $0.conversations = 1; $0.conversationsRecentes = 1 }.contains { $0.prix != nil })
verifier("prix changé il y a 3 jours : on attend", !faits { $0.prix = 55; $0.vues = 128; $0.jours = 20; $0.joursDepuisPrix = 3 }.contains { $0.prix != nil })
verifier("prix ferme : jamais de baisse", !faits { $0.prix = 55; $0.vues = 128; $0.jours = 20; $0.prixFerme = true }.contains { $0.genre == .baisser })
verifier("en favori, pas de message : petite baisse", faits { $0.favoris = 6; $0.jours = 9; $0.rapide = 38 }.first?.prix == 43)
verifier("la petite baisse ne passe pas sous le prix rapide", !faits { $0.favoris = 6; $0.jours = 9; $0.rapide = 45 }.contains { $0.genre == .baisser })
verifier("annonce récente sous la cote : monter", { let c = faits { $0.prix = 30; $0.favoris = 4; $0.jours = 6 }.first; return c?.genre == .monter && c?.prix == 45 }())
// 29/12/2026, Titelive : « si ça ne part pas, il faut descendre légèrement au bout d'un certain temps » (Banjo-Tooie, 50 €, 8 favoris, cote 60 €).
verifier("ça ne part pas : légère baisse, même sous la cote", { let c = faits { $0.prix = 50; $0.conseille = 60; $0.rapide = 52; $0.favoris = 8; $0.jours = 20 }.first; return c?.genre == .baisser && c?.prix == 48 }())
verifier("plus jamais de hausse après deux semaines", [14, 30, 200].allSatisfy { j in !faits { $0.prix = 30; $0.favoris = 9; $0.jours = j }.contains { $0.genre == .monter } })
verifier("deux semaines entre deux baisses", !faits { $0.jours = 40; $0.joursDepuisPrix = 10 }.contains { $0.prix != nil } && faits { $0.jours = 40; $0.joursDepuisPrix = 14 }.first?.genre == .baisser)
verifier("la baisse s'arrête à 75 % de la cote", !faits { $0.prix = 45; $0.conseille = 60; $0.jours = 60 }.contains { $0.prix != nil })
verifier("vieille discussion : baisse possible ; discussion en cours : non", faits { $0.jours = 30; $0.conversations = 2 }.first?.genre == .baisser && !faits { $0.jours = 30; $0.conversations = 2; $0.conversationsRecentes = 1 }.contains { $0.prix != nil })
verifier("prix ferme : ni hausse ni baisse après deux semaines", !faits { $0.prix = 30; $0.jours = 30; $0.prixFerme = true }.contains { $0.prix != nil })
verifier("légère : entre 1 € et 10 %", [5, 12, 45, 50, 99, 100, 110, 205, 480].allSatisfy { x in faits { $0.prix = x; $0.conseille = x; $0.jours = 30 }.first { $0.genre == .baisser }?.prix.map { $0 <= x - 1 && $0 >= min(x * 0.9, x - 1) } ?? false })
verifier("vieille cote : ne fixe plus un prix", !faits { $0.prix = 30; $0.favoris = 4; $0.ageCote = 200 }.contains { $0.prix != nil })
verifier("prix d'achat signalé", faits { $0.prix = 60; $0.jours = 20; $0.prixAchat = 50 }.first?.raison.contains("prix d'achat") == true)
verifier("sans prix, avec cote", faits { $0.prix = nil }.first?.prix == 45)
verifier("sans prix ni cote", faits { $0.prix = nil; $0.conseille = nil }.first?.genre == .coter)
verifier("annonce disparue : elle passe devant tout", faits { $0.morte = true; $0.prix = 90; $0.jours = 40 }.map(\.genre) == [.redeposer])
verifier("en pause : aucun conseil, ni prix ni relance", faits { $0.pause = true; $0.prix = 90; $0.vues = 200; $0.favoris = 9; $0.jours = 60 }.isEmpty)
verifier("en validation : on attend", faits { $0.attente = true; $0.prix = nil }.isEmpty)
verifier("pas en ligne", faits { $0.surLbc = false; $0.surEbay = false }.first?.genre == .deposer)
verifier("dans un lot en ligne : rien à déposer", faits { $0.surLbc = false; $0.surEbay = false; $0.dansUnLotEnLigne = true }.isEmpty)
verifier("eBay après deux semaines", faits { $0.surEbay = false; $0.jours = 15 }.map(\.genre) == [.baisser, .ebay])
verifier("vues inconnues : aucune phrase sur les vues", !faits { $0.jours = 40 }.contains { $0.raison.contains("vue") })
verifier("vendu : colis à envoyer", faits { $0.enVente = false; $0.aEnvoyerDepuis = 2 }.first?.genre == .envoyer)
verifier("vendu : rappelle où il est rangé et les photos à prendre", faits { $0.enVente = false; $0.aEnvoyerDepuis = 0; $0.rangement = "boîte 3" }.first?.raison == "**Vendu aujourd'hui**, rangé : **boîte 3**. Prends-le en **photo** avant l'envoi.")
verifier("vendu, déjà photographié, rangement inconnu", faits { $0.enVente = false; $0.aEnvoyerDepuis = 0; $0.preuvesFaites = true }.first?.raison == "**Vendu aujourd'hui**. Passe-le en **Envoyé** une fois le colis parti.")
verifier("en vente : le rangement ne se montre pas dans les conseils", !faits { $0.rangement = "boîte 3" }.contains { $0.raison.contains("boîte 3") })
verifier("vendu depuis longtemps : on n'insiste pas", faits { $0.enVente = false; $0.aEnvoyerDepuis = 30 }.isEmpty)
verifier("retiré ou réservé : rien", faits { $0.enVente = false }.isEmpty)
verifier("remise en ligne : à la cote si on est au-dessus", ReglesConseils.prixRelance(60, conseille: 49, rapide: 42) == 49)
verifier("remise en ligne : sinon 10 % de moins", ReglesConseils.prixRelance(110, conseille: 110, rapide: 80) == 100)
verifier("remise en ligne : pas sous le prix rapide", ReglesConseils.prixRelance(45, conseille: 45, rapide: 43) == 43)
verifier("remise en ligne : toujours moins cher, jamais zéro", [2, 3, 12, 45, 205, 999].allSatisfy { p in
    [nil, 1, p, p * 2].allSatisfy { r in ReglesConseils.prixRelance(p, conseille: nil, rapide: r).map { $0 >= 1 && $0 <= p - 1 } ?? false } })
verifier("remise en ligne : rien à baisser à 1 €", ReglesConseils.prixRelance(1, conseille: nil, rapide: nil) == nil)
func avec(_ b: ReglesBaisse, _ f: (inout FaitsArticle) -> Void) -> [RegleConseil] {
    var a = FaitsArticle(); a.surLbc = true; a.surEbay = true; a.prix = 50; a.conseille = 60; a.photos = 4; f(&a); return ReglesConseils.pour(a, b)
}
verifier("réglages : délai choisi", avec(ReglesBaisse(jours: 30)) { $0.jours = 29 }.first?.genre == .monter && avec(ReglesBaisse(jours: 30)) { $0.jours = 30 }.first?.genre == .baisser)
verifier("réglages : délai court entre deux baisses", avec(ReglesBaisse(jours: 4)) { $0.jours = 20; $0.joursDepuisPrix = 4 }.first?.genre == .baisser)
verifier("réglages : montant choisi", avec(ReglesBaisse(pourcent: 10)) { $0.jours = 20 }.first?.prix == 45)
verifier("réglages : plancher choisi", !avec(ReglesBaisse(plancher: 85)) { $0.jours = 20 }.contains { $0.prix != nil })
verifier("réglages : la baisse s'arrête au minimum au lieu de disparaître", { let c = avec(ReglesBaisse(jours: 3, pourcent: 20)) { $0.prix = 45; $0.conseille = 49; $0.jours = 39 }.first; return c?.prix == 37 && c?.raison.contains("légère") == false }())
verifier("arrondis", [47.4, 63, 214].map(ReglesConseils.arrondi) == [47, 65, 210])
print(rates == 0 ? "Conseils : tout est bon" : "\(rates) règle(s) à revoir")
exit(rates == 0 ? 0 : 1)
