// Courbe douce passant par les relevés, sans jamais dépasser (interpolation cubique monotone de Fritsch et Carlson) :
// entre deux relevés, elle ne monte jamais plus haut ni ne descend plus bas que les vraies valeurs.
// Rien que des nombres : essayé sans l'app par test/courbe.swift.
import Foundation

struct CourbeLisse: Equatable {
    struct Point: Equatable { let x: Double, y: Double }
    let points: [Point]
    /// Un prix change d'un coup : pas de pente entre deux valeurs.
    let escalier: Bool
    private let pentes: [Double]

    init(_ l: [Point], escalier: Bool = false) {
        var p: [Point] = []
        for q in l where p.last.map({ q.x > $0.x }) ?? true { p.append(q) }
        points = p; self.escalier = escalier
        guard p.count > 1, !escalier else { pentes = Array(repeating: 0, count: p.count); return }
        let d = zip(p, p.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }
        var m = [d[0]]
        for i in 1..<p.count { m.append(i == p.count - 1 ? d[i - 1] : d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2) }
        for i in d.indices {
            if d[i] == 0 { m[i] = 0; m[i + 1] = 0; continue }
            let a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b
            if s > 9 { let t = 3 / s.squareRoot(); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i] }
        }
        pentes = m
    }

    var debut: Double { points.first?.x ?? 0 }
    var fin: Double { points.last?.x ?? 0 }

    /// Valeur à cet endroit ; avant le premier relevé ou après le dernier, la valeur du bout.
    func valeur(_ x: Double) -> Double {
        guard let a = points.first, let z = points.last else { return 0 }
        if x <= a.x { return a.y }
        if x >= z.x { return z.y }
        let i = (points.lastIndex { $0.x <= x }) ?? 0
        let p = points[i], q = points[i + 1]
        if escalier { return p.y }
        let h = q.x - p.x, t = (x - p.x) / h, t2 = t * t, t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * p.y + (t3 - 2 * t2 + t) * h * pentes[i] + (3 * t2 - 2 * t3) * q.y + (t3 - t2) * h * pentes[i + 1]
    }
    /// La courbe en `n` valeurs régulières, du premier au dernier relevé.
    func echantillons(_ n: Int) -> [Double] {
        (0..<n).map { valeur(debut + (fin - debut) * Double($0) / Double(max(1, n - 1))) }
    }
}
