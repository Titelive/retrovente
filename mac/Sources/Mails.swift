import AppKit
import SwiftUI

// MARK: E-mails de vente (app Mail), lus avec ton accord

/// Les e-mails que Le Bon Coin et eBay envoient à chaque vente (« Vous avez vendu… », « Paiement reçu », « Offre
/// acceptée », « Vente annulée ») disent aussi où en est chaque article, y compris les ventes eBay. Avec l'accord de la
/// personne (demandé une fois, révocable dans Mon compte, et confirmé par macOS), l'app lit dans l'app Mail **seulement**
/// l'expéditeur, l'objet et le début des e-mails de Le Bon Coin et d'eBay des 14 derniers jours. Rien ne quitte le Mac :
/// seul le statut de l'article concerné change, comme avec la messagerie (Ventes.swift).
@MainActor
final class LectureMails {
    nonisolated static let cleAccord = "mailsAutorises"        // nil : jamais demandé ; true / false : réponse
    static var accord: Bool? {
        get { UserDefaults.standard.object(forKey: cleAccord) as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: cleAccord) }
    }
    weak var appli: Appli?
    private var minuterie: Timer?
    private var enCours = false
    var erreur = ""

    /// Une fois connecté : propose l'accès la première fois, puis lit toutes les 10 minutes.
    func demarrer() {
        guard ProcessInfo.processInfo.environment["RR_DEMO"] == nil, minuterie == nil else { return }
        if LectureMails.accord == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.proposer() }
        }
        minuterie = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in Task { @MainActor in self?.lire() } }
        lire()
    }

    /// La question, posée une seule fois. « Plus tard » ne lit rien ; on peut changer d'avis dans Mon compte.
    func proposer() {
        guard LectureMails.accord == nil, appli?.etat == .connecte else { return }
        let a = NSAlert()
        a.messageText = "Suivre tes ventes grâce à tes e-mails ?"
        a.informativeText = "RetroRevente peut lire dans l'app Mail les e-mails de Le Bon Coin et d'eBay (expéditeur, objet et début du message, 14 derniers jours) pour passer tout seul tes articles en Réservé ou Vendu, y compris tes ventes eBay.\n\nRien d'autre n'est lu, et rien ne quitte ton Mac. macOS te demandera de confirmer. Tu peux changer d'avis à tout moment dans Mon compte."
        a.addButton(withTitle: "Autoriser")
        a.addButton(withTitle: "Plus tard")
        let ok = a.runModal() == .alertFirstButtonReturn
        LectureMails.accord = ok
        if ok { lire() }
    }

    /// Lecture en tâche de fond (osascript), seulement si Mail est ouvert : l'app ne lance jamais Mail d'elle-même.
    func lire() {
        guard LectureMails.accord == true, !enCours, appli?.etat == .connecte,
              NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.mail" }) else { return }
        enCours = true
        Task.detached(priority: .utility) {
            let r = LectureMails.executer(LectureMails.script)
            await MainActor.run {
                self.enCours = false
                switch r {
                case .success(let t): self.erreur = ""; self.traiter(t)
                case .failure(let e):
                    self.erreur = e.localizedDescription
                    NSLog("RetroRevente : lecture des e-mails impossible (%@)", e.localizedDescription)
                }
            }
        }
    }

    private func traiter(_ sortie: String) {
        // une ligne par e-mail : identifiant ⇥ objet ⇥ début du message
        for l in sortie.components(separatedBy: "\u{1E}") where !l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let c = l.components(separatedBy: "\u{1F}")
            guard c.count >= 3 else { continue }
            let id = c[0].trimmingCharacters(in: .whitespacesAndNewlines), objet = c[1], debut = c[2]
            appli?.signalMail(cle: "mail:" + id, objet: objet, texte: objet + "\n" + debut)
        }
    }

    struct Echec: LocalizedError { let errorDescription: String? }
    nonisolated static func executer(_ script: String) -> Result<String, Error> {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", script]
        let sortie = Pipe(), err = Pipe(); p.standardOutput = sortie; p.standardError = err
        do { try p.run() } catch { return .failure(error) }
        let d = sortie.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let t = String(data: e, encoding: .utf8) ?? ""
            return .failure(Echec(errorDescription: t.contains("-1743") ? "Accès à Mail refusé dans Réglages Système > Confidentialité et sécurité > Automatisation." : t.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return .success(String(data: d, encoding: .utf8) ?? "")
    }

    /// Boîtes de réception de tous les comptes de Mail, e-mails de Le Bon Coin et d'eBay des 14 derniers jours (au plus 60).
    nonisolated static let script = """
    tell application "Mail"
      set limite to (current date) - 14 * days
      set out to ""
      set n to 0
      try
        set l to (messages of inbox whose date received > limite and (sender contains "leboncoin" or sender contains "ebay"))
      on error
        return ""
      end try
      repeat with m in l
        if n ≥ 60 then exit repeat
        set n to n + 1
        set debut to ""
        try
          set debut to content of m
          if (length of debut) > 600 then set debut to text 1 thru 600 of debut
        end try
        set out to out & (message id of m) & (ASCII character 31) & (subject of m) & (ASCII character 31) & debut & (ASCII character 30)
      end repeat
      return out
    end tell
    """
}

/// Carte « E-mails de vente » de Mon compte : l'accord, et le moyen de le retirer.
struct CarteMails: View {
    @ObservedObject var appli: Appli
    @AppStorage(LectureMails.cleAccord) private var accord = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Suivre mes ventes Le Bon Coin et eBay grâce à mes e-mails (app Mail)", isOn: $accord)
                .onChange(of: accord) { v in if v { appli.mails.lire() } }
            Text("L'app lit **seulement** les e-mails de Le Bon Coin et d'eBay des 14 derniers jours (expéditeur, objet, début du message), quand Mail est ouvert. **Rien ne quitte ton Mac** : seuls les statuts de tes articles changent (Réservé, Vendu).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !appli.mails.erreur.isEmpty { Text(appli.mails.erreur).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
