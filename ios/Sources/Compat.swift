// iPhone : les noms d'AppKit utilisés par le code partagé avec l'app Mac (mac/Sources), traduits pour iOS.
// Le code commun reste écrit une seule fois : NSImage devient UIImage, NSColor devient UIColor, et les quelques
// services du Mac (sons, dock, ouverture de liens, choix de fichier) ont ici leur équivalent iPhone.
import UIKit
import SwiftUI
import AudioToolbox
import AVFoundation
import UserNotifications

typealias NSImage = UIImage
typealias NSColor = UIColor
typealias NSView = UIView
typealias NSSize = CGSize
typealias NSRect = CGRect

// MARK: Images

extension UIImage {
    convenience init?(contentsOf url: URL) { self.init(contentsOfFile: url.path) }
    convenience init(cgImage: CGImage, size: CGSize) { self.init(cgImage: cgImage) }
    /// Comme sur le Mac : les pixels dans le bon sens (une photo de l'appareil est souvent stockée couchée).
    func cgImage(forProposedRect r: UnsafeMutablePointer<CGRect>?, context: Any?, hints: [AnyHashable: Any]?) -> CGImage? {
        if imageOrientation == .up, let cg = cgImage { return cg }
        let f = UIGraphicsImageRendererFormat.default(); f.scale = scale
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in draw(at: .zero) }.cgImage
    }
}

/// JPEG d'une image (NSBitmapImageRep sur le Mac).
struct NSBitmapImageRep {
    enum FileType { case jpeg }
    struct PropertyKey: Hashable { let nom: String; static let compressionFactor = PropertyKey(nom: "qualite") }
    let cg: CGImage
    init(cgImage: CGImage) { cg = cgImage }
    func representation(using t: FileType, properties: [PropertyKey: Any]) -> Data? {
        UIImage(cgImage: cg).jpegData(compressionQuality: (properties[.compressionFactor] as? CGFloat) ?? (properties[.compressionFactor] as? Double).map { CGFloat($0) } ?? 0.85)
    }
}

// MARK: Couleurs (claires ou sombres selon l'apparence)

enum NSAppearance {
    struct Name: Equatable { let sombre: Bool; static let darkAqua = Name(sombre: true); static let aqua = Name(sombre: false) }
}
struct ApparenceIOS {
    let sombre: Bool
    func bestMatch(from noms: [NSAppearance.Name]) -> NSAppearance.Name? { noms.first { $0.sombre == sombre } }
}
extension UIColor {
    convenience init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init(red: r, green: g, blue: b, alpha: a) }
    convenience init(name: String?, dynamicProvider: @escaping (ApparenceIOS) -> UIColor) {
        self.init { t in dynamicProvider(ApparenceIOS(sombre: t.userInterfaceStyle == .dark)) }
    }
}
extension Color { init(nsColor c: UIColor) { self.init(uiColor: c) } }
extension Image { init(nsImage i: UIImage) { self.init(uiImage: i) } }

// MARK: Ouvrir un lien (Safari, Mail, téléphone…)

final class NSWorkspace: @unchecked Sendable {
    static let shared = NSWorkspace()
    @discardableResult func open(_ url: URL) -> Bool { Task { @MainActor in UIApplication.shared.open(url) }; return true }
    func activateFileViewerSelecting(_ urls: [URL]) {}
}

// MARK: Sons

/// Les sons de l'app (pièce, power-up, nouveau message) : joués avec AVAudioPlayer ; « Glass » et « Hero » du Mac
/// deviennent des sons du système iPhone, et le bip une petite vibration.
final class NSSound {
    typealias Name = String
    private var lecteur: AVAudioPlayer?
    private var systeme: SystemSoundID = 0
    var volume: Float = 1 { didSet { lecteur?.volume = volume } }
    init?(data: Data) {
        guard let l = try? AVAudioPlayer(data: data) else { return nil }
        lecteur = l
    }
    init?(named nom: Name) { systeme = nom == "Hero" ? 1025 : 1007 }
    @discardableResult func play() -> Bool {
        if let l = lecteur {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            l.volume = volume; return l.play()
        }
        AudioServicesPlaySystemSound(systeme); return true
    }
    static func beep() { Task { @MainActor in UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
}

// MARK: L'app (NSApp)

enum DemandeAttention { case criticalRequest, informationalRequest }

@MainActor
final class ApplicationIOS {
    static let shared = ApplicationIOS()
    /// Au premier plan : l'app est à l'écran (pas en arrière-plan ni verrouillée).
    var isActive: Bool { UIApplication.shared.applicationState == .active }
    /// Sur le Mac, l'icône rebondit dans le Dock ; sur iPhone, une vibration si l'app est à l'écran.
    @discardableResult func requestUserAttention(_ t: DemandeAttention) -> Int {
        if isActive { UINotificationFeedbackGenerator().notificationOccurred(t == .criticalRequest ? .warning : .success) }
        return 0
    }
    func activate(ignoringOtherApps: Bool) {}
    /// La pastille du Dock devient celle de l'icône de l'app sur l'écran d'accueil.
    final class Pastille {
        var badgeLabel: String? {
            didSet { UNUserNotificationCenter.current().setBadgeCount(Int(badgeLabel ?? "") ?? 0) }
        }
    }
    let dockTile = Pastille()
    var applicationIconImage: UIImage { UIImage(named: "Logo") ?? UIImage() }
}
@MainActor var NSApp: ApplicationIOS { ApplicationIOS.shared }

// MARK: Choix de fichiers (le Mac ouvre une fenêtre ; sur iPhone, les photos viennent de Photos ou de l'appareil)

enum ReponseModale { case OK, cancel }
@MainActor
final class NSOpenPanel {
    var canChooseDirectories = false, canChooseFiles = true, canCreateDirectories = false, allowsMultipleSelection = false
    var prompt = "", message = ""
    var allowedContentTypes: [UTType] = []
    var url: URL? { urls.first }
    var urls: [URL] = []
    func runModal() -> ReponseModale { .cancel }
}

// MARK: Styles SwiftUI propres au Mac

/// Bouton « lien » du Mac : texte à la couleur d'accent, sans fond.
struct StyleLien: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundStyle(Color.rrAccent).opacity(c.isPressed ? 0.6 : 1)
    }
}
extension ButtonStyle where Self == StyleLien { static var link: StyleLien { StyleLien() } }
extension View {
    /// Échap n'existe pas sur iPhone.
    func onExitCommand(perform: (() -> Void)?) -> some View { self }
}

// MARK: Bouton principal (orange)

/// Le bouton principal de l'iPhone : pilule orange. Désactivé, il reste orange pâle (le style du système passe au gris).
struct BoutonPrincipalIOS: ButtonStyle {
    @Environment(\.isEnabled) private var actif
    @Environment(\.controlSize) private var taille
    func makeBody(configuration c: Configuration) -> some View {
        let grand = taille == .large || taille == .extraLarge, petit = taille == .small || taille == .mini
        c.label
            .font(grand ? .body.weight(.semibold) : petit ? .subheadline.weight(.semibold) : .callout.weight(.semibold))
            .foregroundStyle(actif ? Color.white : Color.rrAccent)
            .padding(.horizontal, grand ? 20 : petit ? 12 : 16).padding(.vertical, grand ? 14 : petit ? 6 : 10)
            .background(Capsule().fill(actif ? Color.rrAccent : Color.rrAccent.opacity(0.14)))
            .overlay(Capsule().strokeBorder(Color.rrAccent.opacity(actif ? 0 : 0.45), lineWidth: 1))
            .opacity(c.isPressed ? 0.75 : 1)
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: c.isPressed)
    }
}
