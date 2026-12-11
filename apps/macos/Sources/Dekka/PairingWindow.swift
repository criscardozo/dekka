import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Shows the two client URLs as QR codes: point the iPad and the phone camera at them.
struct PairingView: View {
    let dashboardURL: String
    let statusURL: String

    var body: some View {
        HStack(alignment: .top, spacing: 32) {
            card(title: "iPad · Dashboard", url: dashboardURL,
                 hint: "Abrilo en Safari → Compartir → Agregar a inicio")
            card(title: "Celular · ¿En reunión?", url: statusURL,
                 hint: "Abrilo en Chrome → menú → Agregar a pantalla principal")
        }
        .padding(28)
    }

    private func card(title: String, url: String, hint: String) -> some View {
        VStack(spacing: 12) {
            Text(title).font(.headline)
            if let image = Self.qr(url) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 220, height: 220)
            }
            Text(url)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .multilineTextAlignment(.center)
                .frame(width: 260)
            Text(hint).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: 260)
        }
    }

    static func qr(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

final class PairingWindowController {
    private var window: NSWindow?

    func show(dashboardURL: String, statusURL: String) {
        let view = PairingView(dashboardURL: dashboardURL, statusURL: statusURL)
        if let window {
            window.contentViewController = NSHostingController(rootView: view)
        } else {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Conectar dispositivos"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
