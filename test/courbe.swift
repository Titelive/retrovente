// Essai de la courbe douce (mac/Sources/CourbeLisse.swift), sans l'app :
//   mkdir -p /tmp/k && cp test/courbe.swift /tmp/k/main.swift && swiftc mac/Sources/CourbeLisse.swift /tmp/k/main.swift -o /tmp/k/essai && /tmp/k/essai
import Foundation

var rates = 0
func verifier(_ nom: String, _ ok: Bool) { if !ok { rates += 1; print("RATÉ :", nom) } }
func courbe(_ l: [(Double, Double)], _ e: Bool = false) -> CourbeLisse { CourbeLisse(l.map { .init(x: $0.0, y: $0.1) }, escalier: e) }

let vues = courbe([(0, 2), (0.04, 15), (0.35, 19), (0.39, 22), (0.48, 26), (0.52, 26), (0.74, 29), (0.78, 31), (0.83, 36), (1, 47)])
verifier("passe par chaque relevé", vues.points.allSatisfy { abs(vues.valeur($0.x) - $0.y) < 1e-9 })
let e = vues.echantillons(400)
verifier("des vues qui montent ne redescendent jamais", zip(e, e.dropFirst()).allSatisfy { $1 >= $0 - 1e-9 })
let bosse = courbe([(0, 0), (0.3, 5), (0.6, 5), (1, 1)]).echantillons(400)
verifier("ne dépasse jamais les vraies valeurs", bosse.max()! <= 5 + 1e-9 && bosse.min()! >= -1e-9)
let prix = courbe([(0, 15), (0.9, 14), (1, 14)], true)
verifier("un prix change d'un coup", prix.valeur(0.89) == 15 && prix.valeur(0.9) == 14)
verifier("un seul relevé", courbe([(0.5, 3)]).valeur(0.1) == 3 && courbe([(0.5, 3)]).echantillons(5) == [3, 3, 3, 3, 3])
verifier("aucun relevé", courbe([]).valeur(0.5) == 0)
verifier("deux relevés au même endroit", courbe([(0, 1), (0, 2), (1, 3)]).points.count == 2)
print(rates == 0 ? "Courbe : tout est bon" : "\(rates) raté(s)")
exit(rates == 0 ? 0 : 1)
