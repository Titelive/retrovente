// Essai du calcul « Je l'achète ou pas ? » (mac/Sources/ReglesAchat.swift), sans l'app :
//   mkdir -p /tmp/a && cp test/achat.swift /tmp/a/main.swift && swiftc mac/Sources/ReglesAchat.swift /tmp/a/main.swift -o /tmp/a/essai && /tmp/a/essai
import Foundation

var rates = 0
func verifier(_ nom: String, _ ok: Bool) { if !ok { rates += 1; print("RATÉ :", nom) } }
func b(_ prix: Double?, _ frais: Double? = nil, _ revente: Double = 50, _ objectif: Double = 0.3) -> BilanAchat {
    ReglesAchat.bilan(prix: prix, frais: frais, revente: revente, objectif: objectif)
}
verifier("prix maximum : revente moins 30 %", b(20).prixMax == 35)
verifier("la livraison baisse le prix maximum et le bénéfice", b(20, 6).prixMax == 29 && b(20, 6).benefice == 24)
verifier("sous le maximum : acheter", b(35).verdict == .acheter)
verifier("un peu au-dessus : négocier", b(45).verdict == .negocier && b(45).benefice == 5)
verifier("trop loin du maximum : laisser", b(60).verdict == .laisser && b(60).benefice == -10)
verifier("petit prix : au moins 5 € de bénéfice", b(3, nil, 8).prixMax == 3 && b(4.5, nil, 8).verdict == .laisser)
verifier("le port mange tout", b(1, 7, 10).prixMax == nil && b(1, 7, 10).verdict == .laisser)
verifier("donné : à prendre si le port le permet", b(0).verdict == .acheter)
verifier("sans prix : seulement le maximum", b(nil).verdict == .sansPrix && b(nil).benefice == nil && b(nil).prixMax == 35)
verifier("prix probable d'abord", ReglesAchat.revente(probable: 47, conseille: 55, bas: 30, haut: 60) == 47)
verifier("sinon le conseillé sans sa marge", ReglesAchat.revente(probable: nil, conseille: 55, bas: nil, haut: nil) == 50)
verifier("sinon le milieu de la fourchette", ReglesAchat.revente(probable: nil, conseille: nil, bas: 30, haut: 60) == 45)
verifier("aucun prix", ReglesAchat.revente(probable: nil, conseille: nil, bas: nil, haut: nil) == nil)
let p = ReglesAchat.parts(100, [30, 30, 30])
verifier("parts d'un lot : rien ne se perd", abs(p.reduce(0, +) - 100) < 0.001 && p[1] == 33.33)
func l(_ t: String) -> String? { ReglesAchat.lien(t)?.absoluteString }
verifier("lien Le Bon Coin nettoyé", l("Regarde ! https://www.leboncoin.fr/ad/jeux_video/2987654321?utm=x#a") == "https://www.leboncoin.fr/ad/jeux_video/2987654321")
verifier("lien eBay raccourci", l("https://www.ebay.de/itm/Super-Mario/123456789012?hash=1") == "https://www.ebay.fr/itm/123456789012")
verifier("faux site refusé", l("https://leboncoin.fr.exemple.com/ad/jeux_video/2987654321") == nil && l("https://exemple.fr/?u=https://www.leboncoin.fr/ad/x/2987654321") == nil)
verifier("page qui n'est pas une annonce", l("https://www.leboncoin.fr/recherche?text=n64") == nil)
verifier("nom d'un jeu", l("Conker's Bad Fur Day N64") == nil && !ReglesAchat.contientUnLien("Conker N64"))
print(rates == 0 ? "Achat : tout est bon" : "\(rates) règle(s) à revoir")
exit(rates == 0 ? 0 : 1)
