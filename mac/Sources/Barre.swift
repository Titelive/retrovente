// La barre du haut : verre neutre, icônes au trait bleues (accent du système), onglet actif en pastille bleue.
import AppKit
import QuartzCore
import Combine

enum Charte {
    static func rvb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    static let nuit = rvb(0x1F1235)
    // « or » : historique, c'est désormais l'orange brocante de retrorevente.fr sur toute l'app.
    static let or = dyn(rvb(0xD63F00), rvb(0xFF7A45))
    /// Fond de l'onglet affiché, texte blanc dessus : plus profond que `or` en sombre.
    static let orFond = dyn(rvb(0xCC3A00), rvb(0xC93F06))
    static let orClair = rvb(0xFFF3EA)
    static let encre = rvb(0xF3ECFF)
    static let gris = rvb(0xC9B6FF)
    /// Liquid Glass (macOS 26) : la barre devient du verre posé sur la page.
    static var verre: Bool { if #available(macOS 26.0, *) { return true }; return false }
    /// Texte de la barre : blanc sur la barre nuit ; sur le verre, la couleur du système (lisible en clair et en sombre).
    static var texte: NSColor { verre ? .labelColor : encre }
    /// Or des icônes : plus soutenu sur verre clair pour rester lisible.
    static let orIcone = dyn(rvb(0xD63F00), rvb(0xFF7A45))
    /// Une couleur pour le clair, une pour le sombre.
    static func dyn(_ clair: NSColor, _ sombre: NSColor) -> NSColor {
        NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? sombre : clair }
    }
    /// Texte des onglets sur le verre : noir encre en clair, blanc en sombre (jamais de gris, contraste fort).
    static let texteVerre = dyn(rvb(0x1F1235), .white)
    /// Icônes des onglets non choisis : bleu soutenu en clair, bleu ciel en sombre.
    static let iconeVerre = dyn(rvb(0xC43A00), rvb(0xFF9A70))
    /// Voile du verre de la barre : il garde le texte lisible quel que soit ce qui défile dessous.
    static let voileVerre = dyn(NSColor.white.withAlphaComponent(0.45), rvb(0x150F26, 0.62))

    static func police(_ taille: CGFloat, _ graisse: NSFont.Weight = .semibold) -> NSFont {
        let f = NSFont.systemFont(ofSize: taille, weight: graisse)
        if let d = f.fontDescriptor.withDesign(.rounded) { return NSFont(descriptor: d, size: taille) ?? f }
        return f
    }
    static func symbole(_ nom: String, _ taille: CGFloat = 15) -> NSImage? {
        let i = NSImage(systemSymbolName: nom, accessibilityDescription: nil)
        return i?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: taille, weight: .medium))
    }
}

/// Bouton de la barre : icône au trait dorée, texte facultatif. `actif` : pastille dorée (onglet affiché).
final class Bouton: NSView {
    private let action: () -> Void
    private let icone = NSImageView()
    private let texte: NSTextField?
    private var pile: NSStackView!
    /// Menu du bouton (clic droit, ⌃clic ou clic sur le petit chevron), par ex. Automatique / Clair / Sombre.
    private var fabriqueMenu: (() -> NSMenu)?
    private var chevron: NSImageView?
    private var survol = false { didSet { needsDisplay = true } }
    private var appui = false { didSet { needsDisplay = true } }
    var actif = false { didSet { majCouleurs(); needsDisplay = true } }
    var disponible = true { didSet { alphaValue = disponible ? 1 : 0.35 } }
    /// Pastille dorée en haut à droite (notifications non lues) ; 0 : rien.
    var pastille = 0 { didSet { if pastille != oldValue { needsDisplay = true } } }
    /// Icône qui tourne en bleu (↻ pendant une actualisation) : on voit que ça travaille.
    var tourne = false { didSet { if tourne != oldValue { majRotation() } } }
    private var rotation: CALayer?

    init(symbole: String, titre: String?, aide: String, action: @escaping () -> Void) {
        self.action = action
        texte = titre.map { NSTextField(labelWithString: $0) }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        icone.image = Charte.symbole(symbole)
        icone.imageScaling = .scaleProportionallyDown
        pile = NSStackView(views: [icone] + (texte.map { [$0] } ?? []))
        pile.orientation = .horizontal; pile.spacing = 7
        pile.edgeInsets = NSEdgeInsets(top: 0, left: texte == nil ? 7 : 12, bottom: 0, right: texte == nil ? 7 : 14)
        pile.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pile)
        texte?.font = Charte.police(13)
        NSLayoutConstraint.activate([
            pile.leadingAnchor.constraint(equalTo: leadingAnchor), pile.trailingAnchor.constraint(equalTo: trailingAnchor),
            pile.centerYAnchor.constraint(equalTo: centerYAnchor), heightAnchor.constraint(equalToConstant: 30),
            icone.widthAnchor.constraint(equalToConstant: 18),
        ])
        toolTip = aide
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(titre ?? aide)
        majCouleurs()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func majCouleurs() {
        chevron?.contentTintColor = bulle ? Charte.texte : .secondaryLabelColor
        if Charte.verre {
            // Onglet affiché : pastille bleue pleine, texte et icône blancs. Les autres : texte encre (blanc en sombre), icône bleue.
            icone.contentTintColor = actif ? .white : bulle ? Charte.texte : Charte.iconeVerre
            texte?.textColor = actif ? .white : Charte.texteVerre
            texte?.font = Charte.police(13, actif ? .bold : .semibold)
        } else {
            icone.contentTintColor = actif ? Charte.orClair : bulle ? Charte.texte : Charte.or
            texte?.textColor = actif ? Charte.orClair : Charte.encre
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        dessinerFond()
        if pastille > 0 {
            let r = NSRect(x: bounds.maxX - 11, y: isFlipped ? 3 : bounds.maxY - 11, width: 8, height: 8)
            Charte.or.setFill(); NSBezierPath(ovalIn: r).fill()
            Charte.nuit.withAlphaComponent(Charte.verre ? 0.25 : 0.9).setStroke()
            let c = NSBezierPath(ovalIn: r.insetBy(dx: -0.75, dy: -0.75)); c.lineWidth = 1.5; c.stroke()
        }
    }
    /// Bulle permanente du bouton clair / sombre : capsule en verre « icône | chevron », fine bordure claire,
    /// icône et chevron à la couleur du texte (modèle choisi par Titelive le 15/12/2026, commun à toutes les apps).
    var bulle = false { didSet { if bulle { pile.spacing = 13; pile.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 11) }; majCouleurs(); needsDisplay = true } }
    private func dessinerFond() {
        if bulle && !actif {
            let r = bounds.insetBy(dx: 0.5, dy: 0.5)
            let forme = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
            let verre = Charte.verre ? Charte.voileVerre : NSColor.white.withAlphaComponent(0.06)
            verre.setFill(); forme.fill()
            if appui || (survol && disponible) { Bouton.voile.withAlphaComponent(appui ? 0.12 : 0.06).setFill(); forme.fill() }
            Bouton.voile.withAlphaComponent(Charte.verre ? 0.16 : 0.2).setStroke(); forme.lineWidth = 1; forme.stroke()
            // Fine barre verticale entre l'icône et le chevron
            if let c = chevron {
                let x = (pile.frame.minX + c.frame.minX - pile.spacing / 2).rounded() + 0.5
                let trait = NSBezierPath(); trait.move(to: NSPoint(x: x, y: bounds.midY - 8)); trait.line(to: NSPoint(x: x, y: bounds.midY + 8))
                Bouton.voile.withAlphaComponent(0.3).setStroke(); trait.lineWidth = 1; trait.stroke()
            }
            return
        }
        let fond: NSColor? = actif ? (Charte.verre ? Charte.orFond.withAlphaComponent(appui ? 0.85 : 1) : Charte.or.withAlphaComponent(appui ? 0.26 : 0.18))
            : appui ? Bouton.voile.withAlphaComponent(0.14) : survol && disponible ? Bouton.voile.withAlphaComponent(0.08) : nil
        guard let f = fond else { return }
        f.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        if actif && !Charte.verre {
            Charte.or.withAlphaComponent(0.55).setStroke()
            let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2 - 0.5, yRadius: bounds.height / 2 - 0.5)
            p.lineWidth = 1; p.stroke()
        }
    }
    private static var voile: NSColor { Charte.verre ? .labelColor : .white }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    private func majRotation() {
        rotation?.removeFromSuperlayer(); rotation = nil
        icone.alphaValue = 1
        guard tourne, let image = icone.image else { return }
        wantsLayer = true
        let echelle = window?.backingScaleFactor ?? 2
        var r = CGRect(x: 0, y: 0, width: image.size.width * echelle, height: image.size.height * echelle)
        guard let racine = layer, let cg = image.cgImage(forProposedRect: &r, context: nil, hints: nil) else { return }
        // Calque à part (pas celui de l'NSImageView, qu'AppKit replace) : la forme du symbole, peinte en bleu.
        let masque = CALayer(); masque.contents = cg; masque.contentsGravity = .resizeAspect
        let l = CALayer(); l.mask = masque
        var bleu = Charte.orIcone.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { bleu = Charte.orIcone.cgColor }
        l.backgroundColor = bleu
        racine.addSublayer(l); rotation = l
        icone.alphaValue = 0
        placerRotation()
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0; a.toValue = -2 * Double.pi   // sens des aiguilles d'une montre
        a.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 2 : 0.9
        a.repeatCount = .infinity
        l.add(a, forKey: "tour")
    }
    private func placerRotation() {
        guard let l = rotation, let image = icone.image else { return }
        let f = icone.convert(icone.bounds, to: self)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        l.bounds = CGRect(origin: .zero, size: image.size)
        l.position = CGPoint(x: f.midX, y: f.midY)
        l.mask?.frame = l.bounds
        CATransaction.commit()
    }
    override func layout() { super.layout(); placerRotation() }
    /// Change l'icône (bouton clair / sombre), avec un petit fondu enchaîné du symbole.
    func changerSymbole(_ nom: String, aide: String) {
        if icone.image != nil, window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            icone.wantsLayer = true
            let t = CATransition(); t.type = .fade; t.duration = 0.25
            icone.layer?.add(t, forKey: "symbole")
        }
        icone.image = Charte.symbole(nom); toolTip = aide; majCouleurs()
    }
    /// Ajoute un menu au bouton : petit chevron à droite de l'icône, clic droit ou ⌃clic.
    func ajouterMenu(_ fabrique: @escaping () -> NSMenu) {
        fabriqueMenu = fabrique
        let c = NSImageView()
        c.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 8, weight: .bold))
        c.contentTintColor = .secondaryLabelColor
        c.translatesAutoresizingMaskIntoConstraints = false
        c.widthAnchor.constraint(equalToConstant: 9).isActive = true
        pile.spacing = 3
        pile.addArrangedSubview(c)
        chevron = c
        majCouleurs()
    }
    private func ouvrirMenu() {
        guard let m = fabriqueMenu?() else { return }
        _ = m.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), in: self)
    }
    override func rightMouseDown(with event: NSEvent) { if fabriqueMenu != nil { ouvrirMenu() } else { super.rightMouseDown(with: event) } }
    override func accessibilityPerformShowMenu() -> Bool { if fabriqueMenu != nil { ouvrirMenu(); return true }; return false }
    /// Appelé quand la souris arrive sur le bouton (barre latérale : elle s'aperçoit au survol).
    var auSurvol: (() -> Void)?
    override func mouseEntered(with event: NSEvent) { survol = true; auSurvol?() }
    override func mouseExited(with event: NSEvent) { survol = false; appui = false }
    override func mouseDown(with event: NSEvent) { if disponible { appui = true } }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let dedans = bounds.contains(p)
        if appui && dedans {
            // Le chevron (ou ⌃clic) ouvre le menu ; ailleurs, le clic fait l'action en un geste.
            if fabriqueMenu != nil, event.modifierFlags.contains(.control) || (chevron.map { p.x >= $0.frame.minX + pile.frame.minX - 3 } ?? false) {
                appui = false; ouvrirMenu(); return
            }
            action()
        }
        appui = false
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override func accessibilityPerformPress() -> Bool { if disponible { action() }; return true }
}

/// Champ de recherche de la barre du haut : cherche dans tous les articles pendant la frappe. ⌘K y place le curseur, Échap l'efface.
final class ChampRecherche: NSView, NSTextFieldDelegate {
    /// Un clic dans le champ écrit, il ne déplace pas la fenêtre.
    private final class Champ: NSTextField { override var mouseDownCanMoveWindow: Bool { false } }
    private let modele: Appli
    private let champ = Champ()
    private var suivi: AnyCancellable?

    init(modele: Appli) {
        self.modele = modele
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let loupe = NSImageView(); loupe.image = Charte.symbole("magnifyingglass", 13); loupe.contentTintColor = Charte.verre ? Charte.iconeVerre : Charte.or
        champ.isBordered = false; champ.drawsBackground = false; champ.focusRingType = .none
        champ.font = Charte.police(13, .medium); champ.textColor = Charte.verre ? Charte.texteVerre : Charte.encre
        champ.usesSingleLineMode = true; champ.lineBreakMode = .byTruncatingTail; champ.cell?.isScrollable = true
        champ.placeholderAttributedString = NSAttributedString(string: "Chercher un article (⌘K)", attributes: [
            .font: Charte.police(13, .medium), .foregroundColor: Charte.verre ? Charte.dyn(Charte.rvb(0x553285), Charte.rvb(0xC9B6FF)) : Charte.gris])
        champ.delegate = self
        champ.setAccessibilityLabel("Chercher un article")
        for v in [loupe, champ] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        champ.setContentHuggingPriority(.defaultLow, for: .horizontal)
        champ.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            loupe.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), loupe.centerYAnchor.constraint(equalTo: centerYAnchor), loupe.widthAnchor.constraint(equalToConstant: 16),
            champ.leadingAnchor.constraint(equalTo: loupe.trailingAnchor, constant: 7), champ.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            champ.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        // Effacée ailleurs (changement de rubrique) : le champ suit.
        suivi = modele.$recherche.receive(on: DispatchQueue.main).sink { [weak self] t in
            guard let c = self?.champ, c.stringValue != t else { return }
            c.stringValue = t
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func saisir() { window?.makeFirstResponder(champ); champ.currentEditor()?.selectAll(nil) }
    override func mouseDown(with event: NSEvent) { saisir() }
    override var mouseDownCanMoveWindow: Bool { false }
    func controlTextDidChange(_ n: Notification) { modele.recherche = champ.stringValue.trimmingCharacters(in: .whitespaces) }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.cancelOperation(_:)) {
            champ.stringValue = ""; modele.recherche = ""; window?.makeFirstResponder(nil); return true
        }
        // ↓ : dans les résultats, avec les flèches ; Entrée : ouvre le premier.
        let premier = modele.rangees.first?.first
        if s == #selector(NSResponder.moveDown(_:)), modele.selection == nil, let a = premier {
            window?.makeFirstResponder(nil); modele.curseur = a; return true
        }
        if s == #selector(NSResponder.insertNewline(_:)), !modele.recherche.isEmpty, modele.selection == nil, let a = premier {
            window?.makeFirstResponder(nil)
            if modele.choix == nil { modele.selection = a } else { modele.curseur = a }
            return true
        }
        return false
    }
}

/// Fond de la barre du haut : nuit, avec un filet en bas. Les zones vides déplacent la fenêtre (comme une barre de titre).
final class BarreHaut: NSView {
    override func draw(_ dirtyRect: NSRect) {
        if Charte.verre { return }   // macOS 26 : rien derrière, la page passe sous le verre
        Charte.nuit.setFill(); bounds.fill()
        NSColor.white.withAlphaComponent(0.07).setFill()
        NSRect(x: 0, y: isFlipped ? bounds.height - 1 : 0, width: bounds.width, height: 1).fill()
    }
    override var mouseDownCanMoveWindow: Bool { true }
}

/// Logo à gauche de la barre : l'icône de l'app et le nom.
final class Logo: NSView {
    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let image = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        image.imageScaling = .scaleProportionallyUpOrDown
        let nom = NSTextField(labelWithAttributedString: {
            let a = NSMutableAttributedString(string: "Retro", attributes: [.font: Charte.police(15, .bold), .foregroundColor: Charte.texte])
            a.append(NSAttributedString(string: "Revente", attributes: [.font: Charte.police(15, .bold), .foregroundColor: Charte.verre ? Charte.orIcone : Charte.or]))
            return a
        }())
        nom.maximumNumberOfLines = 1; nom.lineBreakMode = .byClipping
        nom.setContentCompressionResistancePriority(.required, for: .horizontal)
        let pile = NSStackView(views: [image, nom])
        pile.setContentCompressionResistancePriority(.required, for: .horizontal)
        pile.spacing = 7; pile.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pile)
        NSLayoutConstraint.activate([
            image.widthAnchor.constraint(equalToConstant: 24), image.heightAnchor.constraint(equalToConstant: 24),
            pile.leadingAnchor.constraint(equalTo: leadingAnchor), pile.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            pile.centerYAnchor.constraint(equalTo: centerYAnchor), heightAnchor.constraint(equalToConstant: 30),
        ])
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { true }
}

/// Fine ligne bleue de chargement, sous la barre. Pourcentage connu (page Le Bon Coin) : elle se remplit ;
/// sinon (RetroRevente qui actualise, `indetermine`) : un trait bleu glisse de gauche à droite, en boucle.
final class Chargement: NSView {
    var progression: Double = 1 { didSet { maj() } }
    var indetermine = false { didSet { if indetermine != oldValue { maj() } } }
    private var trait: CAGradientLayer?

    private func maj() {
        isHidden = !indetermine && progression >= 1
        needsDisplay = true
        if indetermine, trait == nil, !isHidden { demarrerTrait() }
        if !indetermine, let t = trait { t.removeFromSuperlayer(); trait = nil }
    }
    override func draw(_ dirtyRect: NSRect) {
        if indetermine {
            // Rail très léger, le trait passe dessus.
            Charte.or.withAlphaComponent(0.15).setFill(); bounds.fill()
            return
        }
        Charte.or.setFill()
        NSRect(x: 0, y: 0, width: bounds.width * CGFloat(max(0.08, progression)), height: bounds.height).fill()
    }
    private func demarrerTrait() {
        wantsLayer = true
        guard let racine = layer else { return }
        let t = CAGradientLayer()
        var bleu = Charte.or.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { bleu = Charte.or.cgColor }
        t.colors = [Charte.or.withAlphaComponent(0).cgColor, bleu, bleu, Charte.or.withAlphaComponent(0).cgColor]
        t.locations = [0, 0.3, 0.7, 1]
        t.startPoint = CGPoint(x: 0, y: 0.5); t.endPoint = CGPoint(x: 1, y: 0.5)
        racine.addSublayer(t); trait = t
        placerTrait()
    }
    private func placerTrait() {
        guard let t = trait else { return }
        let l = max(120, bounds.width * 0.35)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        t.bounds = CGRect(x: 0, y: 0, width: l, height: bounds.height)
        t.position = CGPoint(x: -l / 2, y: bounds.midY)
        CATransaction.commit()
        t.removeAnimation(forKey: "glisse")
        let a = CABasicAnimation(keyPath: "position.x")
        a.fromValue = -l / 2; a.toValue = bounds.width + l / 2
        a.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 2.4 : 1.2
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.repeatCount = .infinity
        t.add(a, forKey: "glisse")
    }
    override func layout() { super.layout(); placerTrait() }
}

#if compiler(>=6.2)
/// Une capsule de verre Liquid Glass autour de `vue` (macOS 26).
@available(macOS 26.0, *)
func capsuleDeVerre(_ vue: NSView, marge: CGFloat = 4) -> NSView {
    let dedans = NSView()
    vue.translatesAutoresizingMaskIntoConstraints = false
    dedans.addSubview(vue)
    NSLayoutConstraint.activate([
        vue.leadingAnchor.constraint(equalTo: dedans.leadingAnchor, constant: marge),
        vue.trailingAnchor.constraint(equalTo: dedans.trailingAnchor, constant: -marge),
        vue.topAnchor.constraint(equalTo: dedans.topAnchor, constant: marge),
        vue.bottomAnchor.constraint(equalTo: dedans.bottomAnchor, constant: -marge),
    ])
    let verre = NSGlassEffectView()
    verre.contentView = dedans
    verre.cornerRadius = 19
    verre.tintColor = Charte.voileVerre
    return verre
}
#endif
