// Essai des messages pour relancer les acheteurs, sans app ni réseau :
//   mkdir -p /tmp/a && cp test/acheteurs.swift /tmp/a/main.swift && swiftc mac/Sources/ReglesAcheteurs.swift /tmp/a/main.swift -o /tmp/a/essai && /tmp/a/essai
import Foundation

func verifier(_ ok: Bool, _ quoi: String) { if !ok { print("❌ " + quoi); exit(1) } }
let cal = Calendar.current
let midi = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!, soir = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 20))!

let un = MessagesAcheteurs.memeColis(acheteur: "Lucas_R12", console: "Nintendo 64", jeux: [("Banjo-Kazooie", "45 €")], quand: midi)!
verifier(un == "Bonjour Lucas_R12 ! 😊\nMerci beaucoup pour votre achat ! J'ai aussi un autre jeu Nintendo 64 en vente : Banjo-Kazooie (45 €).\nS'il vous tente, dites-le-moi avant l'envoi : je peux le glisser dans le même colis !\nBelle journée à vous 🙂", un)
let trois = MessagesAcheteurs.memeColis(acheteur: "", console: "Nintendo 64", jeux: [("A", "1 €"), ("B", "2 €"), ("C", "3 €")], quand: soir)!
verifier(trois.hasPrefix("Bonsoir ! 😊\n") && trois.contains("A (1 €), B (2 €) et C (3 €).") && trois.hasSuffix("Belle soirée à vous 🙂"), trois)
verifier(MessagesAcheteurs.memeColis(acheteur: "X", console: "N", jeux: []) == nil, "aucun jeu : aucun message")
let dispo = MessagesAcheteurs.deNouveauDisponible(acheteur: "Paul", titre: "Super Mario 64", quand: midi)
verifier(dispo.contains("« Super Mario 64 » est de nouveau disponible"), dispo)
verifier(dispo.range(of: "prix|€|baisse|offre|négoci", options: [.regularExpression, .caseInsensitive]) == nil, "jamais un mot sur le prix")
verifier(MessagesAcheteurs.parleDuColis(un) && MessagesAcheteurs.parleDispo(dispo) && !MessagesAcheteurs.parleDispo(un), "propositions reconnues")

for t in ["Transaction annulée", "L’acheteur a annulé la commande", "Vente annulée"] { verifier(MessagesAcheteurs.venteAnnulee(t), t) }
for t in ["Offre refusée", "Offre expirée", "Vendu !", "J'ai annulé mon rendez-vous"] { verifier(!MessagesAcheteurs.venteAnnulee(t), t) }

var s = SuiviVentes()
s.relire([("a", "en_vente"), ("b", "vendu"), ("c", "reserve"), ("d", "retire")], maintenant: 0)
verifier(s.tombees.isEmpty && s.engages == ["b", "c"], "premier passage : aucune fausse alerte")
s.relire([("a", "en_vente"), ("b", "envoye"), ("c", "en_vente")], maintenant: 10)
verifier(s.tombees == ["c": 10] && s.engages.isEmpty, "réservé puis En vente : tombée à l'eau ; envoyé : non")
s.relire([("c", "en_vente")], maintenant: 20)
verifier(s.tombees == ["c": 10], "la date ne bouge plus")
var r = s; r.relire([("c", "vendu")], maintenant: 30)
verifier(r.tombees.isEmpty, "revendu : plus rien à annoncer")
s.relire([("c", "en_vente")], maintenant: 11 + SuiviVentes.duree)
verifier(s.tombees.isEmpty, "oubliée après 14 jours")
print("✓ relances des acheteurs")
