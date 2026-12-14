// iPhone : pas de lecture des e-mails de vente (sur le Mac, l'app lit l'app Mail avec ton accord).
// Mêmes noms que mac/Sources/Mails.swift : le code partagé les appelle sans rien changer.
import SwiftUI

@MainActor
final class LectureMails {
    nonisolated static let cleAccord = "mailsAutorises"
    weak var appli: Appli?
    var erreur = ""
    func demarrer() {}
    func lire() {}
}

struct CarteMails: View {
    @ObservedObject var appli: Appli
    var body: some View {
        Text("Le suivi des ventes par **e-mail** se fait depuis **l'app Mac** : l'iPhone ne peut pas lire l'app Mail. Les statuts mis à jour sur le Mac apparaissent ici tout seuls.")
            .font(.caption).foregroundStyle(Color.rrDoux).fixedSize(horizontal: false, vertical: true)
    }
}
