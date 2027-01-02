import CoreImage.CIFilterBuiltins
import PkgDropCore
import SwiftUI

/// One setting: a name, an optional explanation and its control.
struct SettingLine<V: View>: View {
    var name: String
    var note: String
    var control: V
    init(_ name: String, _ note: String = "", @ViewBuilder _ control: () -> V) { self.name = name; self.note = note; self.control = control() }

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.medium)
                if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundColor(.mute).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 46)
    }
}

struct Switch: View {
    var label: String
    @Binding var on: Bool
    var body: some View { Toggle(label, isOn: $on).labelsHidden().toggleStyle(.switch).tint(.act) }
}

struct SettingsPage: View {
    @ObservedObject var model: AppModel

    private func name(_ t: SettingsTab) -> String {
        switch t {
        case .general: return tr("Ogólne", "General")
        case .consoles: return tr("Konsole", "Consoles")
        case .alerts: return tr("Powiadomienia", "Notifications")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("", selection: $model.tab) { ForEach(SettingsTab.allCases, id: \.self) { Text(name($0)).tag($0) } }
                .pickerStyle(.segmented).labelsHidden().frame(width: 380).accessibilityLabel(Text(tr("Kategoria ustawień", "Settings category")))
            switch model.tab {
            case .general: general
            case .consoles: ConsolesPage(model: model)
            case .alerts: alerts
            }
        }
        .onAppear { model.checkNotifications() }
    }

    private var general: some View {
        VStack(spacing: 0) {
            SettingLine(tr("Język", "Language")) { Picker("", selection: $model.settings.language) { LanguageOptions() }.labelsHidden().frame(width: 170) }
            Hairline()
            SettingLine(tr("Wygląd", "Appearance")) {
                Picker("", selection: $model.settings.theme) {
                    Text(tr("Jak w systemie", "Same as system")).tag(Theme.system)
                    Text(tr("Jasny", "Light")).tag(Theme.light)
                    Text(tr("Ciemny", "Dark")).tag(Theme.dark)
                }
                .labelsHidden().frame(width: 170)
            }
            Hairline()
            SettingLine(tr("Wolne miejsce na PS4", "Free space on the PS4"), tr("Mały program działa w pamięci PS4, gdy PkgDrop jest otwarty. Wymaga BinLoadera w GoldHEN.", "A small program runs in the PS4's memory while PkgDrop is open. Needs GoldHEN's BinLoader.")) {
                Switch(label: tr("Wolne miejsce na PS4", "Free space on the PS4"),
                       on: Binding(get: { model.settings.readsSpace }, set: { if $0 { model.askSpace = true } else { model.settings.readsSpace = false } }))
            }
            Hairline()
            SettingLine(tr("Pierwsza konfiguracja", "First setup"), tr("Pokazuje kroki łączenia z PS4.", "Shows the steps for connecting to the PS4.")) {
                Button(tr("Uruchom ponownie", "Run again")) { model.settings.ready = false }.buttonStyle(Secondary())
            }
        }
        .card()
    }

    private var alerts: some View {
        VStack(spacing: 0) {
            SettingLine(tr("Po wysłaniu pliku", "When a file is sent")) { Switch(label: tr("Po wysłaniu pliku", "When a file is sent"), on: $model.settings.notifyDone) }
            Hairline()
            SettingLine(tr("Po błędzie", "When something fails")) { Switch(label: tr("Po błędzie", "When something fails"), on: $model.settings.notifyError) }
            Hairline()
            switch model.notifications {
            case .authorized, .provisional:
                SettingLine(tr("Zgoda macOS", "macOS permission")) { Label(tr("Udzielona", "Granted"), systemImage: "checkmark.circle.fill").foregroundColor(.goodText) }
            case .denied:
                SettingLine(tr("Zgoda macOS", "macOS permission"), tr("Powiadomienia są wyłączone w ustawieniach Maca.", "Notifications are turned off in the Mac's settings.")) {
                    Button(tr("Otwórz ustawienia macOS", "Open macOS settings")) { model.openNotificationSettings() }.buttonStyle(Secondary())
                }
            default:
                SettingLine(tr("Zgoda macOS", "macOS permission"), tr("Bez niej powiadomienia się nie pojawią.", "Notifications won't appear without it.")) {
                    Button(tr("Zezwól", "Allow")) { model.askForNotifications() }.buttonStyle(Secondary())
                }
            }
        }
        .card()
    }
}

struct AboutPage: View {
    @ObservedObject var model: AppModel
    static let repo = "https://github.com/mbudzio/PkgDrop"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                Brand(size: 88)
                VStack(alignment: .leading, spacing: 3) {
                    Text("PkgDrop").font(.system(size: 22, weight: .semibold))
                    Text(tr("Wersja ", "Version ") + AppModel.version).monospacedDigit().foregroundColor(.mute)
                    Text(tr("Autor: BudziO", "By BudziO")).foregroundColor(.mute)
                }
            }
            Text(tr("Wysyła pliki .pkg na PS4 w sieci lokalnej. Do homebrew i kopii własnych gier.",
                    "Sends .pkg files to a PS4 on the local network. For homebrew and copies of your own games."))
                .foregroundColor(.mute).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                SettingLine(tr("Aktualizacje", "Updates"), tr("PkgDrop sprawdza je też sam przy każdym uruchomieniu.", "PkgDrop also checks by itself every time it opens.")) {
                    UpdateButton(model: model, prominent: true)
                }
                Hairline()
                link(tr("Kod źródłowy i wydania", "Source code and releases"), "", tr("Otwórz GitHub", "Open GitHub"), "")
                Hairline()
                link(tr("Zgłoś błąd lub pytanie", "Report a problem or question"), "", "GitHub Issues", "/issues")
                Hairline()
                link(tr("Licencja", "License"), "MIT", tr("Przeczytaj", "Read"), "/blob/main/LICENSE")
            }
            .card()
        }
    }

    private func link(_ name: String, _ note: String, _ label: String, _ path: String) -> some View {
        SettingLine(name, note) { Link(label, destination: URL(string: AboutPage.repo + path)!).buttonStyle(Plain()) }
    }
}

struct PhoneSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingLine(tr("Strona na telefon", "Phone page"), tr("Działa tylko w Twojej sieci domowej i gdy PkgDrop jest otwarty.", "Works only on your home network while PkgDrop is open.")) {
                Switch(label: tr("Strona na telefon", "Phone page"), on: $model.settings.phone)
            }
            .card()
            if model.settings.phone {
                if let url = model.phoneURL { access(url) } else {
                    Text(model.serverPort == 0 ? tr("Serwer lokalny jest wyłączony. Włącz go na dole panelu bocznego.", "The local server is off. Turn it on at the bottom of the sidebar.")
                         : tr("Mac nie jest połączony z siecią domową.", "The Mac isn't connected to a home network.")).foregroundColor(.bad)
                }
                files
            }
        }
    }

    private func access(_ url: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 22) {
                QRCode(text: url).frame(width: 156, height: 156)
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Zeskanuj kod aparatem telefonu", "Scan the code with your phone's camera")).font(.system(size: 15, weight: .semibold))
                    Text(tr("Albo wpisz w przeglądarce:", "Or type this in a browser:")).foregroundColor(.mute)
                    HStack(spacing: 8) {
                        Text(url).font(.system(size: 13, design: .monospaced)).textSelection(.enabled).padding(.horizontal, 10).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.elevated))
                        Button(tr("Kopiuj", "Copy")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url, forType: .string) }.buttonStyle(Secondary())
                    }
                    .padding(.bottom, 8)
                    Text(tr("PIN do podania na telefonie", "PIN to enter on the phone")).foregroundColor(.mute)
                    HStack(spacing: 16) {
                        Text(model.settings.pin.prefix(3) + " " + model.settings.pin.suffix(3)).font(.system(size: 28, weight: .bold)).monospacedDigit().kerning(2).textSelection(.enabled)
                        Button(tr("Zmień PIN", "Change PIN")) { model.newPIN() }.buttonStyle(Secondary())
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            Hairline()
            SettingLine(tr("Połączone telefony: \(model.settings.tokens.count)", "Connected phones: \(model.settings.tokens.count)"), tr("Nowy PIN wyloguje wszystkie.", "A new PIN signs them all out.")) {
                Button(tr("Wyloguj", "Sign out")) { model.settings.tokens = [] }.buttonStyle(Secondary(danger: true)).disabled(model.settings.tokens.isEmpty)
            }
        }
        .card()
    }

    private var files: some View {
        let all = model.items.filter(\.fromPhone)
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("Pliki z telefonu", "Files from the phone")).font(.system(size: 14, weight: .semibold))
            VStack(spacing: 0) {
                if all.isEmpty {
                    Text(tr("Tu pojawią się pliki wysłane z telefonu.", "Files sent from the phone will appear here.")).foregroundColor(.mute).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(all) { i in
                    HStack(spacing: 12) {
                        PkgIcon(data: i.info.icon, size: 30)
                        Text(i.title).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(i.size > 0 ? Texts.size(i.size) : "").monospacedDigit().foregroundColor(.mute)
                        Text(Texts.status(i)).monospacedDigit().foregroundColor(i.error != nil ? .bad : i.state == .done ? .goodText : .mute).lineLimit(1)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    if i.id != all.last?.id { Hairline() }
                }
            }
            .card()
        }
    }
}

struct QRCode: View {
    var text: String
    var body: some View {
        if let i = image {
            Image(nsImage: i).interpolation(.none).resizable().padding(10).background(RoundedRectangle(cornerRadius: 10).fill(.white)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.rule))
                .accessibilityLabel(Text(tr("Kod QR z adresem \(text)", "QR code for \(text)")))
        }
    }

    private var image: NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let o = f.outputImage, let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: c, size: o.extent.size)
    }
}

struct ConsolesPage: View {
    @ObservedObject var model: AppModel
    @State private var editing: Console?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.settings.consoles.isEmpty { Text(tr("Nie dodano jeszcze żadnej konsoli.", "No consoles added yet.")).foregroundColor(.mute) }
            ForEach(model.settings.consoles) { c in
                let on = c.id == model.console?.id
                HStack(spacing: 14) {
                    Button { model.settings.selected = c.id } label: {
                        Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 18)).foregroundColor(on ? .act : .mute)
                    }
                    .buttonStyle(.plain).accessibilityLabel(Text(tr("Wysyłaj na \(c.name)", "Send to \(c.name)"))).accessibilityAddTraits(on ? .isSelected : [])
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).fontWeight(.semibold)
                        Text(c.address + (c.firmware.isEmpty ? "" : tr(", system ", ", system ") + c.firmware)).monospacedDigit().foregroundColor(.mute)
                    }
                    Spacer()
                    Button(tr("Edytuj", "Edit")) { editing = c }.buttonStyle(Secondary())
                    Button(tr("Usuń", "Remove")) { model.removeConsole(c.id) }.buttonStyle(Secondary(danger: true))
                }
                .padding(12).background(RoundedRectangle(cornerRadius: 10).fill(Color.surface)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.act : Color.edge, lineWidth: on ? 2 : 1))
            }
            HStack(spacing: 10) {
                Button(tr("Dodaj konsolę", "Add console")) { editing = Console(name: "PS4", ip: "") }.buttonStyle(Primary())
                Button(model.searching ? tr("Szukam", "Searching") : tr("Szukaj w sieci", "Search the network")) { model.search() }.buttonStyle(Secondary()).disabled(model.searching)
                Button(tr("Sprawdź połączenie", "Test connection")) { model.testConnection() }.buttonStyle(Secondary()).disabled(model.console == nil)
            }
            .padding(.top, 4)
            if let r = model.testResult {
                Text(r).font(.system(size: 12)).foregroundColor(.mute).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.surface))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.edge))
            }
            if let f = model.found, !model.searching {
                let new = f.filter { ip in !model.settings.consoles.contains { $0.ip == ip } }
                if new.isEmpty {
                    Text(f.isEmpty ? tr("Nie znaleziono konsoli. Otwórz na niej Remote Package Installer.", "No console found. Open Remote Package Installer on it.") : tr("Nie ma nowych konsol.", "No new consoles.")).foregroundColor(.mute)
                }
                ForEach(new, id: \.self) { ip in
                    HStack { Text(ip); Button(tr("Dodaj", "Add")) { editing = Console(name: "PS4", ip: ip) }.buttonStyle(Plain()) }
                }
            }
        }
        .sheet(item: $editing) { c in ConsoleForm(model: model, console: c) }
    }
}

struct ConsoleForm: View {
    @ObservedObject var model: AppModel
    @State var console: Console
    @State private var address: String
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, console: Console) {
        self.model = model
        _console = State(initialValue: console)
        _address = State(initialValue: console.ip.isEmpty ? "" : console.address)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Konsola", "Console")).font(.system(size: 20, weight: .bold))
            field(tr("Nazwa", "Name"), "PS4", $console.name)
            field(tr("Adres IP", "IP address"), "192.168.0.20", $address)
            Text(tr("Jeśli instalator używa innego portu niż 12800, dopisz go: 192.168.0.20:1234", "If the installer uses a port other than 12800, add it: 192.168.0.20:1234")).font(.system(size: 12)).foregroundColor(.mute).fixedSize(horizontal: false, vertical: true)
            field(tr("Wersja systemu (opcjonalnie)", "System version (optional)"), "9.00", $console.firmware)
            if let error { Text(error).foregroundColor(.bad) }
            HStack {
                Button(tr("Anuluj", "Cancel")) { dismiss() }.buttonStyle(Secondary()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(tr("Zapisz", "Save"), action: save).buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .font(.system(size: 13)).foregroundColor(.ink).padding(24).frame(width: 380).background(Color.page)
    }

    private func field(_ t: String, _ hint: String, _ b: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(t).fontWeight(.medium); TextField(hint, text: b).textFieldStyle(Field()).accessibilityLabel(Text(t)) }
    }

    private func save() {
        var c = console
        c.name = c.name.trimmingCharacters(in: .whitespaces)
        if c.name.isEmpty { c.name = "PS4" }
        error = ConsoleCheck.problem(ip: address, firmware: c.firmware)
        guard error == nil, let a = Console.parse(address: address) else { return }
        c.ip = a.ip; c.port = a.port
        c.firmware = ConsoleCheck.clean(c.firmware)
        model.save(c, select: false)
        dismiss()
    }
}

struct LogPage: View {
    @State private var lines = Log.shared.recent
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                Text(lines.isEmpty ? tr("Dziennik jest pusty.", "The log is empty.") : lines.reversed().joined(separator: "\n")).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .frame(maxHeight: .infinity).card()
            HStack(spacing: 8) {
                Button { lines = Log.shared.recent } label: { Label(tr("Odśwież", "Refresh"), systemImage: "arrow.clockwise") }.buttonStyle(Secondary())
                Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string) } label: { Label(tr("Kopiuj", "Copy"), systemImage: "doc.on.doc") }.buttonStyle(Secondary())
                if let u = Log.shared.url { Button { NSWorkspace.shared.activateFileViewerSelecting([u]) } label: { Label(tr("Pokaż w Finderze", "Show in Finder"), systemImage: "folder") }.buttonStyle(Secondary()) }
            }
        }
    }
}
