// Les règles des vacances : quelles dates, quoi faire aujourd'hui, et combien de jours ne comptent pas.
// Aucun réseau, aucune interface. Essayé tout seul par test/vacances.swift.
import Foundation

/// Une absence, en jours entiers « AAAA-MM-JJ » : pause le jour du départ, reprise le jour du retour.
struct PeriodeVacances: Codable, Equatable {
    var debut: String, retour: String
}

/// Ce que l'app retient des vacances en cours ou à venir.
struct EtatVacances: Codable, Equatable {
    var periode: PeriodeVacances
    var pauseFaite = false
    /// Annonces mises en pause par l'app (numéro → titre) : les seules qu'elle réactivera.
    var enPause: [String: String] = [:]
    var erreur: String? = nil
    var essais = 0
    /// Ce qui a échoué en dernier : une pause ratée ne bloque pas la reprise du retour.
    var echec: String? = nil
}

enum ReglesVacances {
    enum Etape: Equatable { case attendre, mettreEnPause, absent, reprendre }

    private static let format: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func jour(_ d: Date) -> String { format.string(from: d) }
    static func date(_ s: String) -> Date? { s.count >= 10 ? format.date(from: String(s.prefix(10))) : nil }
    static func lisible(_ s: String) -> String {
        guard let d = date(s) else { return s }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM"; return f.string(from: d)
    }

    /// Quoi faire ce jour-là. Un départ manqué (Mac éteint tout du long) ne met rien en pause le jour du retour.
    static func etape(_ e: EtatVacances, aujourdhui: String) -> Etape {
        if aujourdhui >= e.periode.retour { return .reprendre }
        if aujourdhui < e.periode.debut { return .attendre }
        return e.pauseFaite ? .absent : .mettreEnPause
    }

    /// Jours d'absence entre deux dates : ils ne comptent pas dans l'ancienneté d'une annonce.
    static func joursAbsents(depuis: String, jusqua: String, _ periodes: [PeriodeVacances]) -> Int {
        guard !periodes.isEmpty, let a = date(depuis), let b = date(jusqua) else { return 0 }
        let cal = Calendar(identifier: .gregorian)
        var jours = Set<String>()
        for p in periodes {
            guard let d = date(p.debut), let r = date(p.retour) else { continue }
            var x = max(a, d)
            let fin = min(b, r)
            while x < fin { jours.insert(jour(x)); guard let n = cal.date(byAdding: .day, value: 1, to: x) else { break }; x = n }
        }
        return jours.count
    }
}
