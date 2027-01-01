// Banc de fluidité de l'app Mac : joue les gestes courants et mesure combien de temps le fil principal est bloqué.
// Jamais compilé dans l'app publiée (construire.sh ne prend que mac/Sources). Pour l'utiliser, voir test/banc/mesurer.sh.
// Le même fichier se compile avec une ancienne version de l'app : c'est ce qui permet un avant / après honnête.
import AppKit
import SwiftUI

/// Photos dessinées ici, servies à la place du serveur : le banc ne touche ni au réseau ni aux vraies photos.
final class PhotosEssai: URLProtocol {
    private static let verrou = NSLock()
    private static var faites: [String: Data] = [:]
    override class func canInit(with r: URLRequest) -> Bool { r.url?.path.hasPrefix("/api/") == true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func stopLoading() {}
    override func startLoading() {
        guard let u = request.url else { return }
        let photo = u.path.hasPrefix("/api/photo/")
        let d = photo ? PhotosEssai.dessiner(u.path, petite: u.query?.contains("t=v") == true) : Data("{}".utf8)
        let rep = HTTPURLResponse(url: u, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": photo ? "image/jpeg" : "application/json"])!
        client?.urlProtocol(self, didReceive: rep, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: d)
        client?.urlProtocolDidFinishLoading(self)
    }
    private static func dessiner(_ cle: String, petite: Bool) -> Data {
        verrou.lock(); defer { verrou.unlock() }
        let k = cle + (petite ? "v" : "")
        if let d = faites[k] { return d }
        let w = petite ? 640 : 2000, h = petite ? 480 : 1500
        let n = cle.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let t = CGFloat(n % 360) / 360
        func couleur(_ x: CGFloat, _ s: CGFloat, _ b: CGFloat) -> CGColor { NSColor(hue: x.truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: 1).cgColor }
        let g = CGGradient(colorsSpace: nil, colors: [couleur(t, 0.25, 0.95), couleur(t + 0.08, 0.5, 0.7)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: w, y: h), options: [])
        // Un boîtier de jeu posé au milieu, avec des détails : une vraie photo n'est jamais un aplat.
        c.setFillColor(couleur(t + 0.5, 0.7, 0.45)); c.fill(CGRect(x: w * 3 / 10, y: h / 8, width: w * 4 / 10, height: h * 3 / 4))
        for i in 0..<60 { c.setFillColor(couleur(t + CGFloat(i) / 60, 0.6, 0.9)); c.fill(CGRect(x: w * 3 / 10 + (i * 97 + n) % (w * 4 / 10 - w / 20), y: h / 8 + (i * 61 + n) % (h * 3 / 4 - h / 16), width: w / 30, height: h / 40)) }
        let d = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
        faites[k] = d; return d
    }
}

@MainActor
enum Banc {
    private static var debut: CFTimeInterval = 0, blocs: [Double] = [], mesure = false
    private static var resultats: [[String: Any]] = []

    /// À appeler juste avant app.run(). Sans RR_BANC ni RR_PHOTOS, ne fait rien.
    static func preparer() {
        let env = ProcessInfo.processInfo.environment
        guard env["RR_BANC"] != nil || env["RR_PHOTOS"] != nil, env["RR_DEMO"] != nil else { return }
        URLProtocol.registerClass(PhotosEssai.self)
        guard let sortie = env["RR_BANC"] else { return }
        // Durée de chaque tour de la boucle principale : au-delà d'une image (16,7 ms à 60 Hz), l'œil voit une saccade.
        let actif: CFRunLoopActivity = [.afterWaiting, .beforeWaiting]
        let o = CFRunLoopObserverCreateWithHandler(nil, actif.rawValue, true, CFIndex.max) { _, a in
            MainActor.assumeIsolated {
                let t = CACurrentMediaTime()
                if a == .afterWaiting { debut = t } else if mesure, debut > 0 { blocs.append((t - debut) * 1000); debut = 0 }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
        Task { @MainActor in await jouer(sortie) }
    }

    private static func attendre(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    private static func scene(_ nom: String, _ fois: Int, pause: Double, _ geste: (Int) -> Void) async {
        await attendre(0.8)
        blocs = []; mesure = true
        let t0 = CACurrentMediaTime()
        for i in 0..<fois { geste(i); await attendre(pause) }
        mesure = false
        let l = blocs.sorted(), total = l.reduce(0, +), duree = (CACurrentMediaTime() - t0) * 1000
        func r(_ x: Double) -> Double { (x * 10).rounded() / 10 }
        // « perdues » : images de 1/60 s avalées par des blocages. C'est le chiffre qui dit si ça saccade.
        let perdues = l.reduce(0) { $0 + max(0, Int($1 / 16.7)) }
        resultats.append(["scene": nom, "gestes": fois, "pire_ms": r(l.last ?? 0), "par_geste_ms": r(total / Double(fois)), "images_perdues": perdues,
                          "occupation_pct": r(total / duree * 100)])
    }

    private static func defilable(_ v: NSView?) -> NSScrollView? {
        guard let v else { return nil }
        var mieux: NSScrollView? = nil
        func chercher(_ x: NSView) {
            guard !x.isHidden else { return }
            if let s = x as? NSScrollView, let d = s.documentView, d.frame.height > s.contentView.bounds.height + 40,
               s.frame.width * s.frame.height > (mieux.map { $0.frame.width * $0.frame.height } ?? 0) { mieux = s }
            x.subviews.forEach(chercher)
        }
        chercher(v); return mieux
    }

    private static func jouer(_ sortie: String) async {
        await attendre(5)
        guard let f = delegue.fenetre else { return }
        let m = f.modele
        func chemin(_ id: String?) { m.allerA(id) }
        let ids = m.articles.filter { !$0.estLot }.map(\.id)
        func aller(_ id: String?) async { chemin(id); await attendre(1.5) }

        // RR_BANC_IMAGES=dossier : l'app dessine elle-même ses écrans dans des images (sert à contrôler la mise en page,
        // écran verrouillé compris ; le verre et les ombres n'y sont pas fidèles).
        if let d = ProcessInfo.processInfo.environment["RR_BANC_IMAGES"] {
            func image(_ nom: String) {
                guard let v = f.fenetre.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: r)
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d + "/" + nom + ".png"))
            }
            for (mode, ap) in [("clair", NSAppearance.Name.aqua), ("sombre", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: ap)
                for (nom, id) in [("accueil", "@accueil"), ("tous", nil), ("en-vente", "en_vente"), ("bilan", "@bilan"), ("trophees", "@trophees")] as [(String, String?)] {
                    await aller(id); image(nom + "-" + mode)
                }
                m.affichage = "liste"; await aller(nil); image("liste-" + mode); m.affichage = "tuiles"
                m.selection = ids.first; await attendre(1.5); image("fiche-" + mode); m.selection = nil
            }
            exit(0)
        }
        if let p = ProcessInfo.processInfo.environment["RR_BANC_PROFIL"] {
            for i in 0..<66 {
                if p == "fiches" { m.selection = i % 2 == 0 ? ids[(i / 2) % ids.count] : nil } else { chemin(["en_vente", "@bilan", nil, "@trophees", "vendu", "@accueil"][i % 6]) }
                await attendre(0.3)
            }
            exit(0)
        }
        // Chaque rubrique à part : c'est là qu'on voit laquelle coûte cher.
        for (nom, id) in [("Accueil", "@accueil"), ("En vente", "en_vente"), ("Tous", nil), ("Bilan", "@bilan"), ("Trophées", "@trophees")] as [(String, String?)] {
            await aller("retire"); await scene("Aller à \(nom)", 6, pause: 0.5) { i in chemin(i % 2 == 0 ? id : "retire") }
        }
        await aller("@accueil")
        await scene("Changer de rubrique", 12, pause: 0.6) { i in chemin(["en_vente", "@bilan", nil, "@trophees", "vendu", "@accueil"][i % 6]) }
        await aller(nil)
        await scene("Ouvrir puis fermer une fiche", 12, pause: 0.7) { i in m.selection = i % 2 == 0 ? ids[(i / 2) % ids.count] : nil }
        await aller(nil)
        await scene("Petit message en bas (liste)", 10, pause: 0.25) { i in m.message = "Essai \(i)" }
        m.message = nil
        await scene("Petit message en bas, sans rien d'autre (accueil)", 1, pause: 0.3) { _ in chemin("@accueil") }
        await aller("@accueil")
        await scene("Petit message en bas (accueil)", 10, pause: 0.25) { i in m.message = "Essai \(i)" }
        m.message = nil
        await aller(nil)
        let l = m.rangees.flatMap { $0 }
        if !l.isEmpty { await scene("Flèches du clavier dans la liste", 20, pause: 0.12) { i in m.curseur = l[i % l.count] } }
        m.curseur = nil
        await aller("@accueil")
        await scene("Messagerie relue (accueil)", 10, pause: 0.25) { _ in m.messagerie.etat = .pret }
        for (nom, mode) in [("tuiles", "tuiles"), ("liste", "liste")] {
            m.affichage = mode; await aller(nil)
            if let s = defilable(f.fenetre.contentView), let d = s.documentView {
                let fin = d.frame.height - s.contentView.bounds.height
                await scene("Défiler (\(nom))", 150, pause: 0.014) { i in
                    let y = min(fin, CGFloat(i) * 18)
                    s.contentView.scroll(to: NSPoint(x: 0, y: d.isFlipped ? y : fin - y)); s.reflectScrolledClipView(s.contentView)
                }
            } else { resultats.append(["scene": "Défiler (\(nom))", "note": "tout tient à l'écran"]) }
        }
        m.affichage = "tuiles"
        m.selection = ids.first; await attendre(1.5)
        for champ in [CommandeClavier.Champ.annonce, .titre] {
            m.commandes.send(.ecrire(champ)); await attendre(0.8)
            let nom = champ == .annonce ? "Écrire dans l'annonce" : "Écrire le titre"
            if let t = f.fenetre.firstResponder as? NSTextView {
                let mot = Array("Bonjour tout le monde, voici un essai. ")
                await scene(nom, 38, pause: 0.06) { i in t.insertText(String(mot[i % mot.count]), replacementRange: NSRange(location: NSNotFound, length: 0)) }
            } else { resultats.append(["scene": nom, "note": "champ non trouvé"]) }
        }
        let o: [String: Any] = ["articles": m.articles.count, "ecran_hz": f.fenetre.screen?.maximumFramesPerSecond ?? 0, "fenetre": "\(Int(f.fenetre.frame.width))x\(Int(f.fenetre.frame.height))", "scenes": resultats]
        if let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: URL(fileURLWithPath: sortie)) }
        exit(0)
    }
}
