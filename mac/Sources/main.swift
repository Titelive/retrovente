// RetroRevente pour Mac : l'appli RetroRevente et Le Bon Coin dans une seule fenêtre, avec ce que faisait l'extension
// (remplissage du dépôt, réponses IA aux acheteurs, sons, confettis, synchro des prix et liens), sans Safari ni extension.
import AppKit
import UserNotifications

@MainActor
final class Delegue: NSObject, NSApplicationDelegate, NSMenuItemValidation, UNUserNotificationCenterDelegate {
    var fenetre: Fenetre!

    func applicationDidFinishLaunching(_ n: Notification) {
        fenetre = Fenetre()
        NSApp.mainMenu = Menus.principal(cible: fenetre)
        UNUserNotificationCenter.current().delegate = self
        fenetre.montrerFenetre()
        MiseAJour.shared.demarrer()
        // macOS 27.3 : une fois, l'explication « Autoriser sans tout ouvrir » (cliquer Annuler sur l'écran d'accès complet).
        Autorisations.montrerUneFoisSiBesoin()
    }
    // Mise à jour téléchargée mais pas encore installée (« Plus tard ») : elle s'installe à la fermeture.
    func applicationWillTerminate(_ n: Notification) { MiseAJour.shared.installer(relancer: false) }
    @objc func chercherMiseAJour(_ s: Any?) { Task { await MiseAJour.shared.verifier(manuel: true) } }
    @objc func basculerRechercheAuto(_ s: Any?) { MiseAJour.shared.rechercheAuto.toggle() }
    @objc func basculerInstallationAuto(_ s: Any?) { MiseAJour.shared.installationAuto.toggle() }
    /// Tickets publics (bugs, idées, questions) sur titelive.me, comme pour les autres apps de Titelive.
    @objc func ouvrirTickets(_ s: Any?) { NSWorkspace.shared.open(URL(string: "https://titelive.me/retrorevente/tickets/")!) }
    @objc func ouvrirSiteRetroRevente(_ s: Any?) { NSWorkspace.shared.open(URL(string: "https://retrorevente.fr")!) }
    @objc func ouvrirTitelive(_ s: Any?) { NSWorkspace.shared.open(URL(string: "https://titelive.me")!) }
    @objc func montrerAutorisations(_ s: Any?) { Autorisations.montrer() }

    // Coches des réglages de mise à jour dans le menu RetroRevente.
    @objc func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(basculerRechercheAuto(_:))?: i.state = MiseAJour.shared.rechercheAuto ? .on : .off
        case #selector(basculerInstallationAuto(_:))?:
            i.state = MiseAJour.shared.installationAuto ? .on : .off
            return MiseAJour.shared.rechercheAuto
        default: break
        }
        return true
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { fenetre.montrerFenetre(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }

    // Clic sur une notification : retour dans l'app.
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler fini: @escaping () -> Void) {
        let info = r.notification.request.content.userInfo
        let cle = info["conversation"] as? String, article = (info["article"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.fenetre.montrerFenetre()
                // Nouveau message ou nouvelle offre : la fiche de l'article s'ouvre sur la conversation.
                if cle != nil { self.fenetre.modele.ouvrirConversation(cle, article: article) }
            }
            fini()
        }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler fini: @escaping (UNNotificationPresentationOptions) -> Void) {
        fini([.banner, .list])
    }

    @objc func aPropos(_ s: Any?) {
        let verif = MiseAJour.shared.derniereVerification.map { "Dernière recherche de mise à jour : " + $0.formatted(date: .abbreviated, time: .shortened) + "." } ?? ""
        let credits = NSAttributedString(string: "L'appli RetroRevente et Le Bon Coin réunis.\nExtension intégrée : version \(Extension.version).\n\(verif)\nCréé par Titelive · titelive.me",
                                         attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
enum Menus {
    static func principal(cible f: Fenetre) -> NSMenu {
        let barre = NSMenu()
        func menu(_ titre: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: titre); items.forEach(m.addItem)
            let i = NSMenuItem(title: titre, action: nil, keyEquivalent: ""); i.submenu = m; barre.addItem(i)
            return m
        }
        func item(_ titre: String, _ action: Selector?, _ touche: String = "", _ mod: NSEvent.ModifierFlags = .command, _ cible: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: titre, action: action, keyEquivalent: touche)
            i.keyEquivalentModifierMask = mod; i.target = cible
            return i
        }
        let sep = { NSMenuItem.separator() }
        _ = menu("RetroRevente", [
            item("À propos de RetroRevente", #selector(Delegue.aPropos(_:)), "", [], NSApp.delegate as AnyObject),
            item("Rechercher les mises à jour…", #selector(Delegue.chercherMiseAJour(_:)), "", [], NSApp.delegate as AnyObject),
            item("Rechercher automatiquement les mises à jour", #selector(Delegue.basculerRechercheAuto(_:)), "", [], NSApp.delegate as AnyObject),
            item("Installer automatiquement les mises à jour", #selector(Delegue.basculerInstallationAuto(_:)), "", [], NSApp.delegate as AnyObject), sep(),
            item("Masquer RetroRevente", #selector(NSApplication.hide(_:)), "h"),
            item("Masquer les autres", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Tout afficher", #selector(NSApplication.unhideAllApplications(_:))), sep(),
            item("Quitter RetroRevente", #selector(NSApplication.terminate(_:)), "q"),
        ])
        _ = menu("Édition", [
            item("Annuler", Selector(("undo:")), "z"), item("Rétablir", Selector(("redo:")), "z", [.command, .shift]), sep(),
            item("Couper", #selector(NSText.cut(_:)), "x"), item("Copier", #selector(NSText.copy(_:)), "c"),
            item("Coller", #selector(NSText.paste(_:)), "v"),
            item("Coller sans mise en forme", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
            item("Tout sélectionner", #selector(NSText.selectAll(_:)), "a"),
        ])
        _ = menu("Présentation", [
            item("Cacher ou montrer la barre latérale", #selector(Fenetre.basculerBarre(_:)), "s", [.command, .control], f),
            item("Mode clair / sombre", #selector(Fenetre.basculerApparence(_:)), "l", [.command, .shift], f),
            item("Suivre l'apparence de macOS", #selector(Fenetre.suivreApparenceSysteme(_:)), "", [], f), sep(),
            item("Recharger la page", #selector(Fenetre.rechargerPage(_:)), "r", .command, f), sep(),
            item("Taille réelle", #selector(Fenetre.tailleReelle(_:)), "0", .command, f),
            item("Agrandir", #selector(Fenetre.agrandir(_:)), "+", .command, f),
            item("Réduire", #selector(Fenetre.reduire(_:)), "-", .command, f), sep(),
            item("Plein écran", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        _ = menu("Fichier", [
            item("Nouvel article", #selector(Fenetre.nouvelArticle(_:)), "n", .command, f),
            item("Enregistrer la fiche", #selector(Fenetre.enregistrerFiche(_:)), "\r", .command, f), sep(),
            item("Ouvrir RetroRevente sur le site", #selector(Fenetre.siteWeb(_:)), "", .command, f),
        ])
        _ = menu("Aller", [
            item("RetroRevente", #selector(Fenetre.allerAppli(_:)), "1", .command, f),
            item("Déposer une annonce", #selector(Fenetre.allerDeposer(_:)), "2", .command, f),
            sep(),
            item("Chercher un article", #selector(Fenetre.chercherArticle(_:)), "k", .command, f),
            item("Chercher l'article à déposer", #selector(Fenetre.ouvrirRecherche(_:)), "r", [.command, .option], f),
            item("Mon compte RetroRevente", #selector(Fenetre.afficherCompte(_:)), "k", [.command, .shift], f), sep(),
            item("Page précédente", #selector(Fenetre.precedente(_:)), "[", .command, f),
            item("Page suivante", #selector(Fenetre.suivante(_:)), "]", .command, f),
        ])
        let fen = menu("Fenêtre", [
            item("Réduire dans le Dock", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Réduire / agrandir", #selector(NSWindow.performZoom(_:))), sep(),
            item("RetroRevente", #selector(Fenetre.afficherFenetre(_:)), "0", [.command, .option], f),
        ])
        NSApp.windowsMenu = fen
        let aide = menu("Aide", [
            item("Signaler un bug ou proposer une idée…", #selector(Delegue.ouvrirTickets(_:)), "", [], NSApp.delegate as AnyObject),
            item("Autoriser sans tout ouvrir (macOS 27.3)…", #selector(Delegue.montrerAutorisations(_:)), "", [], NSApp.delegate as AnyObject), sep(),
            item("Site de RetroRevente", #selector(Delegue.ouvrirSiteRetroRevente(_:)), "", [], NSApp.delegate as AnyObject),
            item("Les apps de Titelive (titelive.me)", #selector(Delegue.ouvrirTitelive(_:)), "", [], NSApp.delegate as AnyObject),
        ])
        NSApp.helpMenu = aide
        return barre
    }
}

let app = NSApplication.shared
let delegue = MainActor.assumeIsolated { Delegue() }
app.delegate = delegue
app.setActivationPolicy(.regular)
app.run()
