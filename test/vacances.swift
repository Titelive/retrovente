// Essai des règles des vacances (mac/Sources/ReglesVacances.swift), sans l'app :
//   mkdir -p /tmp/v && cp test/vacances.swift /tmp/v/main.swift && swiftc mac/Sources/ReglesVacances.swift /tmp/v/main.swift -o /tmp/v/essai && /tmp/v/essai
import Foundation

var rates = 0
func verifier(_ nom: String, _ ok: Bool) { if !ok { rates += 1; print("RATÉ :", nom) } }
let p = PeriodeVacances(debut: "2027-01-10", retour: "2027-01-20")
var e = EtatVacances(periode: p)
verifier("avant : on attend", ReglesVacances.etape(e, aujourdhui: "2027-01-09") == .attendre)
verifier("départ : pause", ReglesVacances.etape(e, aujourdhui: "2027-01-10") == .mettreEnPause)
verifier("Mac ouvert en retard : pause quand même", ReglesVacances.etape(e, aujourdhui: "2027-01-15") == .mettreEnPause)
verifier("Mac fermé tout du long : pas de pause au retour", ReglesVacances.etape(e, aujourdhui: "2027-01-20") == .reprendre)
e.pauseFaite = true
verifier("pendant : rien", ReglesVacances.etape(e, aujourdhui: "2027-01-19") == .absent)
verifier("retour, même en retard : reprise", ReglesVacances.etape(e, aujourdhui: "2027-02-03") == .reprendre)
let j = { (a: String, b: String, l: [PeriodeVacances]) in ReglesVacances.joursAbsents(depuis: a, jusqua: b, l) }
verifier("annonce d'avant les vacances", j("2027-01-01", "2027-01-30", [p]) == 10)
verifier("encore absent", j("2027-01-01", "2027-01-13", [p]) == 3)
verifier("déposée pendant", j("2027-01-15T10:00:00Z", "2027-01-30", [p]) == 5)
verifier("déposée après, ou vacances à venir", j("2027-01-21", "2027-01-30", [p]) == 0 && j("2027-01-01", "2027-01-05", [p]) == 0)
verifier("périodes qui se chevauchent : comptées une fois", j("2027-01-01", "2027-02-28", [p, PeriodeVacances(debut: "2027-01-15", retour: "2027-01-25")]) == 15)
verifier("changement d'heure", j("2027-03-01", "2027-04-30", [PeriodeVacances(debut: "2027-03-25", retour: "2027-04-04")]) == 10)
verifier("date vide", j("", "2027-01-30", [p]) == 0)
verifier("enregistré puis relu", (try? JSONDecoder().decode(EtatVacances.self, from: JSONEncoder().encode(e))) == e)
print(rates == 0 ? "Vacances : tout est bon." : "\(rates) essai(s) raté(s)"); exit(rates == 0 ? 0 : 1)
