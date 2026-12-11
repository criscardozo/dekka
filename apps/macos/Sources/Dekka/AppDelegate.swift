import AppKit
import ServiceManagement
import DekkaCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var hub: Hub!
    private var statusItem: NSStatusItem!
    private let pairing = PairingWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setIcon(for: .free)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        do {
            hub = try Hub(configStore: ConfigStore())
        } catch {
            let alert = NSAlert()
            alert.messageText = "No pude leer la configuración"
            alert.informativeText = "\(ConfigStore().url.path)\n\n\(error)"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        hub.onStateChange = { [weak self] state in self?.setIcon(for: state.meeting.status) }
        hub.start()
        enableLoginItemOnce()

        if hub.calendar.status == .notDetermined {
            hub.calendar.requestAccess { [weak self] _ in self?.hub.refreshCalendar() }
        }
    }

    /// A hub that is not running leaves the iPad on "Sin conexión" after every
    /// restart, so start at login is on by default. Only once: if the user turns
    /// it off from the menu afterwards, that choice stays.
    private func enableLoginItemOnce() {
        let key = "loginItemDefaulted"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if SMAppService.mainApp.status != .enabled {
            do { try SMAppService.mainApp.register() } catch { NSLog("Dekka: login item: \(error)") }
        }
    }

    private func setIcon(for status: MeetingStatus) {
        let glyph = DekatronArt.glyph(for: status)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            DekatronArt.drawGlyph(in: ctx, size: rect.width, lit: glyph.lit, center: glyph.center)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Dekka"
        statusItem.button?.image = image
    }

    // MARK: URLs

    private var dashboardURL: String {
        "http://\(NetworkInfo.bonjourHost ?? NetworkInfo.lanIPv4 ?? "localhost"):\(hub.port)/?token=\(hub.token)"
    }

    private var statusURL: String {
        "http://\(NetworkInfo.lanIPv4 ?? NetworkInfo.bonjourHost ?? "localhost"):\(hub.port)/status?token=\(hub.token)"
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard hub != nil else { return }

        if let error = hub.serverError {
            menu.addItem(disabled("⚠️ \(error)"))
        } else {
            menu.addItem(disabled("Dekka en el puerto \(hub.port) · \(hub.subscriberCount) conectado(s)"))
        }
        if hub.isKeepingAwake {
            menu.addItem(disabled("☕︎ Manteniendo la Mac despierta"))
        }
        menu.addItem(.separator())

        menu.addItem(item("Conectar iPad y celular (QR)…", #selector(showPairing)))
        menu.addItem(item("Copiar URL del iPad", #selector(copyDashboardURL)))
        menu.addItem(item("Copiar URL del celular", #selector(copyStatusURL)))
        menu.addItem(item("Abrir dashboard en el navegador", #selector(openDashboard)))
        menu.addItem(.separator())

        menu.addItem(disabled("Permisos"))
        let calendarOK = hub.calendar.isAuthorized
        menu.addItem(item("\(calendarOK ? "✅" : "❌") Calendario", #selector(fixCalendar)))
        let disk = hub.notifications.hasAccess
        menu.addItem(item("\(disk ? "✅" : "❌") Acceso total al disco (notificaciones y foco)", #selector(openFullDiskAccess)))
        menu.addItem(.separator())

        menu.addItem(item("Editar configuración…", #selector(openConfig)))
        menu.addItem(item("Recargar configuración", #selector(reloadConfig)))
        let login = item("Abrir al iniciar sesión", #selector(toggleLoginItem))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("Salir", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: Actions

    @objc private func showPairing() {
        pairing.show(dashboardURL: dashboardURL, statusURL: statusURL)
    }

    @objc private func copyDashboardURL() { copy(dashboardURL) }
    @objc private func copyStatusURL() { copy(statusURL) }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func openDashboard() {
        if let url = URL(string: "http://localhost:\(hub.port)/?token=\(hub.token)") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func fixCalendar() {
        if hub.calendar.status == .notDetermined {
            hub.calendar.requestAccess { [weak self] _ in self?.hub.refreshCalendar() }
        } else {
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        }
    }

    @objc private func openFullDiskAccess() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }

    private func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }

    @objc private func openConfig() {
        NSWorkspace.shared.open(hub.configStore.url)
    }

    @objc private func reloadConfig() {
        do {
            try hub.reloadConfig()
        } catch {
            let alert = NSAlert()
            alert.messageText = "La configuración tiene un error"
            alert.informativeText = "\(error)"
            alert.runModal()
        }
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "No pude cambiar el inicio automático"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
