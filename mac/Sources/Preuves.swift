// Avant l'envoi d'un article vendu : où il est rangé, et les photos de preuve (le jeu, son numéro de série, le colis),
// gardées avec la vente si l'acheteur conteste. Rien de tout ça ne va dans une annonce : ces photos ont leur propre
// adresse (/api/objets/<id>/preuves) et ne passent jamais par la galerie de l'article.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum GenrePreuve: String, CaseIterable, Identifiable {
    case jeu, serie, colis
    var id: String { rawValue }
    var nom: String { self == .jeu ? "L'article" : self == .serie ? "N° de série" : "Le colis" }
    var symbole: String { self == .jeu ? "camera" : self == .serie ? "number" : "shippingbox" }
    var aide: String {
        switch self {
        case .jeu: return "Photographie ce que tu envoies, avec son état bien visible"
        case .serie: return "Photographie son numéro de série, s'il en a un : il prouve que c'est bien le tien"
        case .colis: return "Photographie le colis fermé, avec son étiquette"
        }
    }
}

/// Une photo de preuve, datée par le serveur quand elle est ajoutée.
struct Preuve: Identifiable, Hashable {
    let id: String, genre: GenrePreuve, le: String
    init?(_ d: [String: Any]) {
        guard let i = d["id"] as? String, let g = (d["genre"] as? String).flatMap(GenrePreuve.init) else { return nil }
        id = i; genre = g; le = d["le"] as? String ?? ""
    }
    private var quand: Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: le) ?? ISO8601DateFormatter().date(from: le)
    }
    var date: String { quand.map { $0.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Locale(identifier: "fr_FR"))) } ?? "" }
    var jour: String { String(le.prefix(10)) }
}

extension Article {
    /// L'essentiel est photographié : l'article et le colis (tout n'a pas de numéro de série).
    var preuvesFaites: Bool { let g = Set(preuves.map(\.genre)); return g.contains(.jeu) && g.contains(.colis) }
}

extension Appli {
    /// Où aller chercher l'article ; pour un lot, les endroits de ses articles. Vide si rien n'est noté.
    func rangementDe(_ a: Article) -> String {
        if !a.rangement.isEmpty || !a.estLot { return a.rangement }
        var vus: [String] = []
        for m in membres(a) where !m.rangement.isEmpty && !vus.contains(where: { $0.localizedCaseInsensitiveCompare(m.rangement) == .orderedSame }) { vus.append(m.rangement) }
        return vus.joined(separator: ", ")
    }
    /// « Rangé : boîte 3. », à la suite du message « Vendu ! ».
    func rappelRangement(_ l: [Article]) -> String {
        let lieux = l.compactMap { a -> String? in
            let r = rangementDe(a)
            return r.isEmpty ? nil : l.count > 1 ? "\(a.titre), \(r)" : r
        }
        return lieux.isEmpty ? "" : " Rangé : \(lieux.joined(separator: " ; "))."
    }
    /// Les endroits déjà notés, les plus utilisés d'abord : on les reprend d'un clic.
    var rangementsConnus: [String] {
        var n: [String: Int] = [:]
        for a in articles where !a.rangement.isEmpty { n[a.rangement, default: 0] += 1 }
        return n.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.localizedStandardCompare($1.key) == .orderedAscending }.map(\.key)
    }

    func ajouterPreuve(_ id: String, _ genre: GenrePreuve, _ data: String) async -> Bool {
        do {
            let j = try await API.json("POST", "/api/objets/\(id)/preuves", ["genre": genre.rawValue, "photo": data])
            reprendre(Article(j["objet"] as? [String: Any] ?? [:])); return true
        } catch { signaler(error); return false }
    }
    func retirerPreuve(_ id: String, _ p: Preuve) async {
        do {
            let j = try await API.json("DELETE", "/api/objets/\(id)/preuves/\(p.id)")
            Images.oublier(API.urlPreuve(id, p.id)); reprendre(Article(j["objet"] as? [String: Any] ?? [:]))
        } catch { signaler(error) }
    }
    private func reprendre(_ n: Article) { if let i = articles.firstIndex(where: { $0.id == n.id }) { articles[i] = n } }

    #if os(macOS)
    /// Pour un litige : les photos telles qu'elles sont gardées, nommées et datées, dans un dossier.
    func exporterPreuves(_ a: Article) async {
        let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.canCreateDirectories = true; o.prompt = "Enregistrer ici"
        o.message = "Choisis où enregistrer les preuves d'envoi de « \(a.titre) »"
        guard o.runModal() == .OK, let dossier = o.url else { return }
        let nom = a.titre.replacingOccurrences(of: "[/:\\\\]", with: "-", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        var faits: [URL] = []
        for (i, p) in a.preuves.enumerated() {
            guard let d = try? await API.brut("GET", "/api/objets/\(a.id)/preuves/\(p.id)") else { continue }
            let u = dossier.appendingPathComponent("\(nom) \(i + 1) \(p.genre.nom) \(p.jour).jpg")
            if (try? d.write(to: u)) != nil { faits.append(u) }
        }
        message = faits.count == a.preuves.count ? "Preuves enregistrées dans « \(dossier.lastPathComponent) »." : "⚠️ \(faits.count) photo\(faits.count > 1 ? "s" : "") sur \(a.preuves.count) enregistrée\(faits.count > 1 ? "s" : "")."
        if !faits.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(faits) }
    }
    #endif
}

extension API {
    static func urlPreuve(_ article: String, _ preuve: String) -> URL { URL(string: "\(serveur)/api/objets/\(article)/preuves/\(preuve)")! }
}

// MARK: Affichage

/// Champ « Il est rangé où ? », avec les endroits déjà utilisés à portée de clic.
struct ChampRangement: View {
    let appli: Appli
    @Binding var texte: String
    var body: some View {
        let connus = appli.rangementsConnus.filter { $0 != texte }.prefix(12)
        HStack(spacing: 8) {
            TextField(invite: "Boîte 3, étagère du haut…", text: $texte)
            if !connus.isEmpty {
                Menu { ForEach(Array(connus), id: \.self) { r in Button(r) { texte = r } } } label: { Image(systemName: "archivebox").font(.system(size: 14, weight: .semibold)) }
                    .menuStyle(.button).buttonStyle(.borderless).foregroundStyle(Color.rrIcone).tint(Color.rrIcone).fixedSize()
                    .help("Reprendre un endroit déjà noté").accessibilityLabel("Endroits déjà notés")
            }
        }
    }
}

/// La carte « Avant l'envoi » d'un article vendu : où il est, et trois cases photo.
struct CartePreuves: View {
    @ObservedObject var appli: Appli
    let id: String
    /// Augmente quand le menu ou le clavier demande une photo : la prochaine qui manque.
    var demande = 0
    @State private var choisi: GenrePreuve = .jeu
    @State private var photosOuvert = false
    @State private var choix: [PhotosPickerItem] = []
    @State private var envoi: Set<GenrePreuve> = []
    @State private var survol: GenrePreuve? = nil
    @State private var ouvert: GenrePreuve? = nil
    @State private var aSupprimer: String? = nil   // une preuve perdue ne se refait pas : deux clics
    #if os(iOS)
    @State private var camera = false
    #endif

    var body: some View {
        if let a = appli.parId(id) {
            if let lot = appli.lotDe(a), lot.vendu {
                carteFiche("Avant l'envoi", "shippingbox") {
                    if !a.rangement.isEmpty { lieu(a.rangement) }
                    Text("Parti avec un **lot** : les photos de preuve se gardent avec lui.").explication()
                    rangeeBoutons { Button("Voir le lot") { appli.selection = lot.id }.boutonVerre() }
                }
            } else { carte(a) }
        }
    }

    private func carte(_ a: Article) -> some View {
        carteFiche(a.statut == "vendu" ? "Avant l'envoi" : "Preuves d'envoi", "shippingbox", droite: {
            #if os(macOS)
            if !a.preuves.isEmpty {
                Button { Task { await appli.exporterPreuves(a) } } label: { Image(systemName: "square.and.arrow.down").font(.system(size: 14, weight: .semibold)) }
                    .auClavier().buttonStyle(.borderless).foregroundStyle(Color.rrIcone).help("Enregistrer les preuves dans un dossier, pour un litige").accessibilityLabel("Enregistrer les preuves")
            }
            #endif
        }) {
            if a.statut == "vendu" { rangement(a) }
            Text("Des photos **pour toi**, si l'acheteur conteste. **Jamais dans l'annonce.**").explication()
            HStack(alignment: .top, spacing: 10) { ForEach(GenrePreuve.allCases) { g in tuile(a, g) } }
        }
        .photosPicker(isPresented: $photosOuvert, selection: $choix, maxSelectionCount: 4, matching: .images, photoLibrary: .shared())
        .onChange(of: choix) { l in
            guard !l.isEmpty else { return }
            choix = []; let g = choisi
            // Ces photos restent dans Photos : seules celles de l'annonce en sont retirées après publication.
            Task { for x in l { if let d = try? await x.loadTransferable(type: Data.self), let i = NSImage(data: d) { await ajouter(i, g) } else { appli.message = "⚠️ Photo illisible." } } }
        }
        .onChange(of: demande) { _ in
            choisi = GenrePreuve.allCases.first { g in !a.preuves.contains { $0.genre == g } } ?? .colis
            photosOuvert = true
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $camera) { Camera { i in let g = choisi; Task { await ajouter(i, g) } }.ignoresSafeArea() }
        #endif
    }

    /// Un lot : l'endroit de chaque article, puisqu'il faut tous les réunir.
    @ViewBuilder private func rangement(_ a: Article) -> some View {
        let l = a.estLot && a.rangement.isEmpty ? appli.membres(a).filter { !$0.rangement.isEmpty } : []
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 6) { ForEach(l) { m in lieu(m.rangement, m.titre) } }
        } else if !a.rangement.isEmpty { lieu(a.rangement) }
    }
    private func lieu(_ r: String, _ titre: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "archivebox").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.rrIcone)
            Text(r).font(.system(size: 15, weight: .bold)).foregroundStyle(Color.rrTexteFort).fixedSize(horizontal: false, vertical: true)
            if let titre { Text(titre).font(.callout).foregroundStyle(Color.rrDoux).lineLimit(1) }
        }
        .accessibilityElement(children: .combine).accessibilityLabel("Rangé : \(r)" + (titre.map { ", " + $0 } ?? ""))
    }

    private func tuile(_ a: Article, _ g: GenrePreuve) -> some View {
        let l = a.preuves.filter { $0.genre == g }
        return VStack(spacing: 6) {
            Group {
                if let p = l.last {
                    Button { ouvert = g } label: {
                        ImagePreuve(article: a.id, preuve: p, taille: .carte).frame(maxWidth: .infinity).frame(height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .bottomTrailing) {
                                if l.count > 1 { Text("\(l.count)").font(.caption.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3).background(Color.rrVoile, in: Capsule()).padding(6) }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .auClavier().buttonStyle(.plain).help("Voir la photo").accessibilityLabel("Voir la preuve : \(g.nom)")
                } else { caseVide(g) }
            }
            .overlay { if envoi.contains(g) { RoundedRectangle(cornerRadius: 14).fill(Color.rrVoile); ProgressView().controlSize(.small) } }
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.rrAccent, lineWidth: survol == g ? 3 : 0))
            HStack(spacing: 4) {
                if !l.isEmpty { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Teinte.vert.vif) }
                Text(g.nom).font(.system(size: 12, weight: .semibold)).foregroundStyle(l.isEmpty ? Color.rrDoux : Color.rrTexteFort).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .onDrop(of: [.image, .fileURL], isTargeted: Binding(get: { survol == g }, set: { survol = $0 ? g : survol == g ? nil : survol })) { f in
            Task { for x in f { if let i = await imageDe(x) { await ajouter(i, g) } } }
            return !f.isEmpty
        }
        .popover(isPresented: Binding(get: { ouvert == g && !l.isEmpty }, set: { if !$0, ouvert == g { ouvert = nil; aSupprimer = nil } }), arrowEdge: .bottom) { apercu(a.id, g) }
    }

    private func caseVide(_ g: GenrePreuve) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.rrCreux).frame(height: 84)
            .overlay { Image(systemName: g.symbole).font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.rrIcone) }
            .overlay { source(g) }
            .help(g.aide)
    }

    /// Le clic sur une case : l'iPhone à côté du Mac, l'app Photos ou un fichier.
    @ViewBuilder private func source(_ g: GenrePreuve) -> some View {
        #if os(macOS)
        SourcePhoto(nom: "Ajouter une photo : \(g.nom)", photos: { choisi = g; photosOuvert = true }, recue: { i in Task { await ajouter(i, g) } })
        #else
        Menu {
            Button { choisi = g; camera = true } label: { Label("Prendre une photo", systemImage: "camera") }
            Button { choisi = g; photosOuvert = true } label: { Label("Choisir dans Photos", systemImage: "photo.on.rectangle") }
        } label: { Color.clear.contentShape(Rectangle()) }.accessibilityLabel("Ajouter une photo : \(g.nom)")
        #endif
    }

    /// Les photos d'une case en grand, avec leur date.
    private func apercu(_ article: String, _ g: GenrePreuve) -> some View {
        let l = (appli.parId(article)?.preuves ?? []).filter { $0.genre == g }
        return VStack(alignment: .leading, spacing: 12) {
            Text(g.nom).font(.system(size: 18, weight: .bold)).foregroundStyle(Color.rrTexteFort)
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(l) { p in
                        VStack(spacing: 6) {
                            ImagePreuve(article: article, preuve: p, taille: .grande, entiere: true).frame(maxWidth: .infinity).frame(height: l.count > 1 ? 300 : 380).clipShape(RoundedRectangle(cornerRadius: 14))
                            HStack {
                                Text(p.date).font(.callout).foregroundStyle(Color.rrDoux)
                                Spacer()
                                Button(role: .destructive) {
                                    if aSupprimer == p.id { aSupprimer = nil; Task { await appli.retirerPreuve(article, p) } } else { aSupprimer = p.id }
                                } label: { Label(aSupprimer == p.id ? "Supprimer pour de bon ?" : "Supprimer", systemImage: "trash").foregroundStyle(Color.rrDanger) }
                                    .auClavier().buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            Button { ouvert = nil; choisi = g; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { photosOuvert = true } } label: { Label("Ajouter une autre photo", systemImage: "photo.badge.plus").frame(maxWidth: .infinity) }.boutonVerre()
        }
        .padding(18).frame(minWidth: 320, idealWidth: 460).frame(height: 540).background(Color.rrFond)
    }

    private func ajouter(_ i: NSImage, _ g: GenrePreuve) async {
        guard let j = jpegData(i, max: 2400) else { appli.message = "⚠️ Photo illisible."; return }
        envoi.insert(g); defer { envoi.remove(g) }
        if await appli.ajouterPreuve(id, g, j) { appli.message = "Preuve gardée avec la vente : \(g.nom.lowercased())." }
    }
}

/// Une photo de preuve, chargée par son adresse privée.
private struct ImagePreuve: View {
    let article: String, preuve: Preuve, taille: Images.Taille
    var entiere = false
    @State private var image: NSImage?
    var body: some View {
        Rectangle().fill(Color.rrCreux)
            .overlay {
                if let i = image { Image(nsImage: i).resizable().interpolation(.medium).aspectRatio(contentMode: entiere ? .fit : .fill) }
                else { Image(systemName: preuve.genre.symbole).font(.system(size: 20, weight: .light)).foregroundStyle(Color.rrDoux) }
            }
            .clipped()
            .task(id: preuve.id) {
                let i = await Images.charger(API.urlPreuve(article, preuve.id), taille)
                if !Task.isCancelled { image = i }
            }
    }
}

#if os(macOS)
/// Zone cliquable qui ouvre un menu : « Prendre une photo » avec l'iPhone ou l'iPad (macOS remplit lui-même ces lignes
/// quand un appareil est à portée), l'app Photos ou un fichier. SwiftUI ne sait pas proposer l'iPhone dans un de ses menus.
private struct SourcePhoto: NSViewRepresentable {
    let nom: String, photos: () -> Void, recue: (NSImage) -> Void
    func makeNSView(context: Context) -> Zone { Zone() }
    func updateNSView(_ v: Zone, context: Context) {
        v.photos = photos; v.recue = recue
        v.setAccessibilityElement(true); v.setAccessibilityRole(.menuButton); v.setAccessibilityLabel(nom)
    }

    final class Zone: NSView, NSServicesMenuRequestor {
        var photos: () -> Void = {}, recue: (NSImage) -> Void = { _ in }
        override var acceptsFirstResponder: Bool { true }
        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill() }
        override func mouseDown(with e: NSEvent) { ouvrir() }
        override func keyDown(with e: NSEvent) { [36, 49, 76].contains(e.keyCode) ? ouvrir() : super.keyDown(with: e) }
        override func accessibilityPerformPress() -> Bool { DispatchQueue.main.async { self.ouvrir() }; return true }

        private func ouvrir() {
            window?.makeFirstResponder(self)   // c'est la vue active qui dit à macOS qu'elle accepte une image
            let m = NSMenu()
            m.addItem(ligne("Choisir dans Photos…", #selector(dansPhotos)))
            m.addItem(ligne("Choisir un fichier…", #selector(unFichier)))
            // Menu contextuel, et non popUp(positioning:) : c'est le seul où macOS ajoute lui-même « iPhone de … : Prendre une
            // photo » quand un appareil est à portée (et rien sinon). L'événement est fabriqué : même place au clic, au clavier et avec VoiceOver.
            let sous = convert(NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), to: nil)
            guard let w = window, let e = NSEvent.mouseEvent(with: .rightMouseDown, location: sous, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSMenu.popUpContextMenu(m, with: e, for: self)
        }
        private func ligne(_ t: String, _ a: Selector) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; return i }
        @objc private func dansPhotos() { photos() }
        @objc private func unFichier() {
            let o = NSOpenPanel(); o.allowedContentTypes = [.image]; o.allowsMultipleSelection = true
            guard o.runModal() == .OK else { return }
            for u in o.urls { if let i = NSImage(contentsOf: u) { recue(i) } }
        }
        override func validRequestor(forSendType s: NSPasteboard.PasteboardType?, returnType r: NSPasteboard.PasteboardType?) -> Any? {
            if let r, NSImage.imageTypes.contains(r.rawValue) { return self }
            return super.validRequestor(forSendType: s, returnType: r)
        }
        nonisolated func readSelection(from p: NSPasteboard) -> Bool {
            MainActor.assumeIsolated {
                guard let i = NSImage(pasteboard: p) else { return false }
                recue(i); return true
            }
        }
    }
}
#endif
