// iPhone : la « fenêtre » de l'app. Même rôle que mac/Sources/Fenetre.swift, avec les mêmes noms pour que le code
// partagé (Coulisses, Gestion, Annonce, Messagerie, Stats, Verif) marche tel quel :
// - les écrans natifs (SwiftUI) devant ;
// - derrière, Le Bon Coin dans des navigateurs cachés (dépôt en coulisses, messagerie, relevés), avec lbc.js ;
// - Le Bon Coin montré à l'écran seulement quand il a besoin de toi (connexion, vérification) ou si tu le demandes.
import UIKit
import WebKit
import SwiftUI

@MainActor
final class Fenetre: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let actions = Actions()
    private lazy var pont = Pont(actions: actions)
    private let ressources = Ressources()
    let modele = Appli()
    var lbc: WKWebView!
    /// Ce qui est à l'écran : l'app native ou Le Bon Coin.
    @Published private(set) var visible: Vue = .appli
    @Published var progression: Double = 1
    var lbcCharge = false
    /// Dépôt en coulisses : Le Bon Coin travaille derrière la vue native (voir Coulisses.swift).
    var enCoulisses = false
    var veilleCoulisses: Timer?
    var debutCoulisses = Date(), etapeDepuis = Date()
    var reglageAuto: Any? = nil, autoSuspendu = false
    var annonceAVerifier: String? = nil
    /// Le support des navigateurs : posé tout au fond de l'écran, sous l'app.
    let fond = UIView()
    private var observations: [NSKeyValueObservation] = []

    /// Le Bon Coin voit un Safari de Mac : lbc.js et les relevés sont écrits pour la version ordinateur du site.
    static let agentMac = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    /// Utilisé par Stats.swift et Verif.swift (sur iPhone, l'identité complète est posée par `accueillirEnFond`).
    static let identiteSafari = "Version/26.0 Safari/605.1.15"

    override init() {
        super.init()
        actions.fenetre = self
        modele.fenetre = self
        fond.backgroundColor = .clear
        fond.clipsToBounds = true
        lbc = creerNavigateur()
        lbc.translatesAutoresizingMaskIntoConstraints = false
        fond.addSubview(lbc)
        NSLayoutConstraint.activate([
            lbc.leadingAnchor.constraint(equalTo: fond.leadingAnchor), lbc.trailingAnchor.constraint(equalTo: fond.trailingAnchor),
            lbc.topAnchor.constraint(equalTo: fond.topAnchor), lbc.bottomAnchor.constraint(equalTo: fond.bottomAnchor),
        ])
        observations.append(lbc.observe(\.estimatedProgress, options: [.new]) { [weak self] v, _ in
            let p = v.isLoading ? v.estimatedProgress : 1
            Task { @MainActor in self?.progression = p }
        })
        // Données à jour : au retour dans l'app, et toutes les 90 s pendant qu'elle est à l'écran.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.modele.rafraichir() }
        }
        Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
            Task { @MainActor in if NSApp.isActive { self?.modele.rafraichir(apres: 80) } }
        }
        Bloqueur.preparer { [weak self] liste in
            if let l = liste { self?.lbc.configuration.userContentController.add(l) }
        }
    }

    // MARK: Navigateurs

    private func creerNavigateur(_ conf: WKWebViewConfiguration? = nil) -> WKWebView {
        let conf = conf ?? configuration()
        let v = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 900), configuration: conf)
        v.navigationDelegate = self
        v.uiDelegate = self
        v.allowsBackForwardNavigationGestures = true
        v.customUserAgent = Fenetre.agentMac
        v.isInspectable = true
        return v
    }

    /// Navigateur caché de la messagerie native : mêmes cookies et scripts, sans panneau ni automatismes (__rrNatif).
    func navigateurCache() -> WKWebView {
        let conf = configuration()
        conf.userContentController.addUserScript(WKUserScript(source: "window.__rrNatif = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Scripts.monde))
        let v = creerNavigateur(conf)
        v.uiDelegate = DelegueWebCrypto.partage
        return v
    }

    /// Mêmes réglages pour tous les navigateurs : cookies gardés, version ordinateur, scripts RetroRevente.
    private func configuration() -> WKWebViewConfiguration {
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .default()
        conf.defaultWebpagePreferences.preferredContentMode = .desktop
        conf.preferences.javaScriptCanOpenWindowsAutomatically = true
        conf.allowsInlineMediaPlayback = true
        conf.setURLSchemeHandler(ressources, forURLScheme: "rrext")
        conf.userContentController.addScriptMessageHandler(pont, contentWorld: Scripts.monde, name: "rr")
        Scripts.pages().forEach(conf.userContentController.addUserScript)
        conf.userContentController.addUserScript(Scripts.cookies())
        return conf
    }

    /// Vue de travail (messagerie, relevés, vérification) posée tout au fond, sous l'app, jamais visible :
    /// dans la fenêtre, Le Bon Coin la traite comme une vraie page. `taille` : assez large pour la version ordinateur.
    func accueillirEnFond(_ v: UIView, taille: CGSize? = nil) {
        guard v.superview !== fond else { return }
        if let w = v as? WKWebView, w.customUserAgent?.isEmpty != false { w.customUserAgent = Fenetre.agentMac }
        let t = taille ?? CGSize(width: 1280, height: 900)
        v.frame = CGRect(origin: .zero, size: t)
        v.autoresizingMask = []
        fond.insertSubview(v, at: 0)   // sous Le Bon Coin, qui reste au-dessus quand il est montré
    }

    // MARK: Affichage

    func montrerFenetre() {}

    func montrer(_ vue: Vue) {
        visible = vue
        if vue == .lbc { fond.bringSubviewToFront(lbc) }
    }

    func estVisible(_ v: WKWebView) -> Bool { NSApp.isActive && visible == .lbc && v === lbc }

    func aller(_ r: Rubrique) {
        if r == .appli { montrer(.appli); return }
        // Déposer : dans l'app, on choisit l'article ; Le Bon Coin travaille en coulisses.
        if r == .deposer, modele.etat == .connecte { montrer(.appli); modele.selection = nil; modele.choixDepot = true; return }
        allerSurLeSite(r)
    }
    /// Le Bon Coin à l'écran (Messages, Mes annonces, ou le dépôt quand tu le demandes).
    func allerSurLeSite(_ r: Rubrique) {
        if !lbcCharge || Rubrique.de(lbc.url) != r { lbc.load(URLRequest(url: r.adresse)); lbcCharge = true }
        montrer(.lbc)
    }
    /// Retour aux écrans de l'app (bouton « RetroRevente » au-dessus du Bon Coin).
    func revenirALApp() { montrer(.appli) }
    func precedente() { if lbc.canGoBack { lbc.goBack() } }
    func rechargerPage() { lbc.reload() }

    /// Ferme la feuille ouverte comme son bouton « Annuler ». Renvoie false si elle doit rester (action en cours).
    @discardableResult func fermerFeuille() -> Bool {
        if let d = modele.depot { if d.etape == .publication { return false }; annulerCoulisses(); return true }
        if let g = modele.gestion { if g.etape == .envoi { return false }; modele.gestion = nil; return true }
        if modele.nouveauOuvert { modele.nouveauOuvert = false; return true }
        if modele.achatOuvert { modele.achatOuvert = false; return true }
        if modele.choixDepot { modele.choixDepot = false; return true }
        return false
    }

    func ouvrir(_ url: URL) {
        switch Fenetre.destination(url) {
        case .appli?:
            guard url.path.hasPrefix("/app") else { NSWorkspace.shared.open(url); return }
            montrer(.appli)
            if url.query?.contains("compte") == true { modele.compteOuvert = modele.etat == .connecte }
        case .lbc?: lbc.load(URLRequest(url: url)); lbcCharge = true; montrer(.lbc)
        case nil: NSWorkspace.shared.open(url)
        }
    }
    static func destination(_ url: URL) -> Vue? {
        let h = url.host?.lowercased() ?? ""
        if h == "retrorevente.fr" || h == "www.retrorevente.fr" { return .appli }
        if h == "leboncoin.fr" || h.hasSuffix(".leboncoin.fr") { return .lbc }
        return nil
    }

    func majActualisation() {}

    // MARK: Après une publication : retour dans l'app, qui fait la fête (confettis)

    func publiee(id: String, titre: String, url: String, site: String = "lbc") {
        modele.deposee(id: id)
        let ids = [id] + (modele.parId(id).map { modele.membres($0).map(\.id) } ?? [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Task { await Phototheque.apresPublication(ids) } }
        if enCoulisses || modele.depot != nil {
            modele.depot = nil
            montrer(.appli); modele.publiee(titre: titre)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self = self else { return }
            self.montrer(.appli); self.modele.publiee(titre: titre)
        }
    }

    // MARK: Alertes (à la place des feuilles du Mac)

    /// Le contrôleur tout en haut, pour y présenter une alerte.
    private var dessus: UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var c = scene?.keyWindow?.rootViewController
        while let p = c?.presentedViewController { c = p }
        return c
    }
    /// Une alerte avec ses boutons ; `fini` reçoit le numéro du bouton touché (0 pour le premier).
    func alerte(titre: String, texte: String, boutons: [String], fini: @escaping (Int) -> Void) {
        let a = UIAlertController(title: titre, message: texte, preferredStyle: .alert)
        for (i, b) in boutons.enumerated() {
            let style: UIAlertAction.Style = (i == boutons.count - 1 && boutons.count > 1) ? .cancel : .default
            a.addAction(UIAlertAction(title: b, style: style) { _ in fini(i) })
        }
        guard let c = dessus else { fini(boutons.count - 1); return }
        c.present(a, animated: true)
    }

    // MARK: Navigation

    func webView(_ v: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let schema = url.scheme?.lowercased() else { decisionHandler(.allow); return }
        if !["http", "https", "about", "data", "blob", "rrext"].contains(schema) {
            NSWorkspace.shared.open(url); decisionHandler(.cancel); return   // mailto:, tel:…
        }
        decisionHandler(.allow)
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { if v === lbc { verifierCoulisses(); verifierAnnonce() } }
    func webView(_ v: WKWebView, didCommit n: WKNavigation!) { if v === lbc { verifierCoulisses() } }
    func webViewWebContentProcessDidTerminate(_ v: WKWebView) { v.reload() }

    /// Fenêtre surgissante (connexion Apple ou Google du Bon Coin…) : ouverte dans Le Bon Coin, à l'écran.
    func webView(_ v: WKWebView, createWebViewWith conf: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, url.absoluteString != "about:blank" { ouvrir(url) }
        return nil
    }

    func webView(_ v: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        alerte(titre: "Le Bon Coin", texte: message, boutons: ["OK"]) { _ in completionHandler() }
    }
    func webView(_ v: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        alerte(titre: "Le Bon Coin", texte: message, boutons: ["OK", "Annuler"]) { completionHandler($0 == 0) }
    }
}

/// Le support des navigateurs, posé sous les écrans de l'app.
struct FondNavigateurs: UIViewRepresentable {
    let fenetre: Fenetre
    func makeUIView(context: Context) -> UIView { fenetre.fond }
    func updateUIView(_ v: UIView, context: Context) {}
}
