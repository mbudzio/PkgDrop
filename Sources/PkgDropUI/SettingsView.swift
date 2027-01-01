import CoreImage.CIFilterBuiltins
import PkgDropCore
import SwiftUI

public struct SettingsView: View {
    enum Page: CaseIterable { case general, consoles, phone, alerts, log, about }
    static let repo = "https://github.com/mbudzio/PkgDrop"
    @ObservedObject var model: AppModel
    @State var page = Page.consoles

    public init(model: AppModel) { self.model = model }
    init(model: AppModel, page: Page) { self.model = model; _page = State(initialValue: page) }

    private func name(_ p: Page) -> String {
        switch p {
        case .general: return tr("Ogólne", "General")
        case .consoles: return tr("Konsole", "Consoles")
        case .phone: return tr("Telefon", "Phone")
        case .alerts: return tr("Powiadomienia", "Notifications")
        case .log: return tr("Dziennik", "Log")
        case .about: return tr("O programie", "About")
        }
    }

    public var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                ForEach(Page.allCases, id: \.self) { p in
                    Button { page = p } label: {
                        Text(name(p)).fontWeight(p == page ? .semibold : .regular).foregroundColor(p == page ? .white : .ink)
                            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(p == page ? Color.act : .clear)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(p == page ? .isSelected : [])
                }
                Spacer()
            }
            .padding(.top, 56).padding(.horizontal, 16).frame(width: 210).background(Color.bar)
            Divider().overlay(Color.rule)
            VStack(alignment: .leading, spacing: 0) {
                Text(page == .phone ? tr("Wysyłanie z telefonu", "Sending from the phone") : name(page)).font(.system(size: 26, weight: .bold)).padding(.bottom, 24)
                switch page {
                case .general: general
                case .consoles: ConsolesPage(model: model)
                case .phone: phone
                case .alerts: alerts
                case .log: LogPage()
                case .about: about
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 40).padding(.top, 44).padding(.bottom, 28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .id(model.settings.language).font(.system(size: 14)).foregroundColor(.ink).background(Color.page)
        .frame(maxHeight: .infinity).background(Color.page).ignoresSafeArea().frame(width: 820, height: 552)
        .preferredColorScheme(.dark)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 20) {
            line(tr("Język", "Language"), "") { Picker("", selection: $model.settings.language) { LanguageOptions() }.labelsHidden().frame(width: 180) }
            Divider().overlay(Color.rule)
            line(tr("Pierwsza konfiguracja", "First setup"), tr("Pokaże w głównym oknie kroki łączenia z PS4.", "Shows the steps for connecting to the PS4 in the main window.")) {
                Button(tr("Uruchom ponownie", "Run again")) { model.settings.ready = false }.buttonStyle(Secondary())
            }
            Divider().overlay(Color.rule)
            Text("PkgDrop \(AppModel.version)").foregroundColor(.mute)
        }
    }

    private var alerts: some View {
        VStack(alignment: .leading, spacing: 20) {
            line(tr("Po wysłaniu pliku", "When a file is sent"), "") { switchView($model.settings.notifyDone, tr("Po wysłaniu pliku", "When a file is sent")) }
            line(tr("Po błędzie", "When something fails"), "") { switchView($model.settings.notifyError, tr("Po błędzie", "When something fails")) }
            Divider().overlay(Color.rule)
            line(tr("Zgoda macOS", "macOS permission"), tr("Bez niej powiadomienia się nie pojawią.", "Notifications won't appear without it.")) {
                Button(tr("Zezwól", "Allow")) { model.askForNotifications() }.buttonStyle(Secondary())
            }
        }
    }

    private func switchView(_ b: Binding<Bool>, _ label: String) -> some View {
        Toggle(label, isOn: b).labelsHidden().toggleStyle(.switch).tint(.act)
    }

    private func line<V: View>(_ t: String, _ s: String, @ViewBuilder _ v: () -> V) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).fontWeight(.semibold)
                if !s.isEmpty { Text(s).foregroundColor(.mute).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            v()
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Brand(size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("PkgDrop").font(.system(size: 22, weight: .semibold))
                    Text(tr("Wersja ", "Version ") + AppModel.version).foregroundColor(.mute)
                    Text(tr("Autor: BudziO", "By BudziO")).foregroundColor(.mute)
                }
            }
            Text(tr("Wysyła pliki .pkg na PS4 w sieci lokalnej. Do homebrew i kopii własnych gier.",
                    "Sends .pkg files to a PS4 on the local network. For homebrew and copies of your own games."))
                .foregroundColor(.mute).fixedSize(horizontal: false, vertical: true)
            Divider().overlay(Color.rule)
            line(tr("Kod źródłowy i wydania", "Source code and releases"), "") {
                Link(tr("Otwórz GitHub", "Open GitHub"), destination: URL(string: SettingsView.repo)!).buttonStyle(Plain())
            }
            line(tr("Zgłoś błąd lub pytanie", "Report a problem or question"), "") {
                Link(tr("GitHub Issues", "GitHub Issues"), destination: URL(string: SettingsView.repo + "/issues")!).buttonStyle(Plain())
            }
            line(tr("Licencja", "License"), "MIT") {
                Link(tr("Przeczytaj", "Read"), destination: URL(string: SettingsView.repo + "/blob/main/LICENSE")!).buttonStyle(Plain())
            }
        }
    }

    private var phone: some View {
        VStack(alignment: .leading, spacing: 24) {
            line(tr("Włącz stronę na telefon", "Turn on the phone page"), tr("Działa tylko w Twojej sieci domowej i gdy PkgDrop jest otwarty.", "Works only on your home network while PkgDrop is open.")) {
                switchView($model.settings.phone, tr("Włącz stronę na telefon", "Turn on the phone page"))
            }
            Divider().overlay(Color.rule)
            if model.settings.phone {
                if let url = model.phoneURL {
                    HStack(alignment: .top, spacing: 28) {
                        QRCode(text: url).frame(width: 172, height: 172)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Zeskanuj kod aparatem telefonu", "Scan the code with your phone's camera")).font(.system(size: 17, weight: .semibold))
                            Text(tr("Albo wpisz w przeglądarce:", "Or type this in a browser:")).foregroundColor(.mute)
                            Text(url).foregroundColor(.mute).textSelection(.enabled).padding(.bottom, 14)
                            Text(tr("PIN do podania na telefonie", "PIN to enter on the phone")).fontWeight(.semibold)
                            HStack(spacing: 20) {
                                Text(model.settings.pin.prefix(3) + " " + model.settings.pin.suffix(3)).font(.system(size: 34, weight: .bold)).monospacedDigit().kerning(3).textSelection(.enabled)
                                Button(tr("Zmień PIN", "Change PIN")) { model.newPIN() }.buttonStyle(Secondary())
                            }
                        }
                    }
                    Divider().overlay(Color.rule)
                    line(tr("Połączone telefony: \(model.settings.tokens.count)", "Connected phones: \(model.settings.tokens.count)"), tr("Nowy PIN wyloguje wszystkie.", "A new PIN signs them all out.")) {
                        Button(tr("Wyloguj", "Sign out")) { model.settings.tokens = [] }.buttonStyle(Secondary(danger: true)).disabled(model.settings.tokens.isEmpty)
                    }
                } else {
                    Text(tr("Mac nie jest połączony z siecią domową.", "The Mac isn't connected to a home network.")).foregroundColor(.bad)
                }
            }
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
                        Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 18)).foregroundColor(on ? .link : .field)
                    }
                    .buttonStyle(.plain).accessibilityLabel(Text(tr("Wysyłaj na \(c.name)", "Send to \(c.name)"))).accessibilityAddTraits(on ? .isSelected : [])
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).fontWeight(.semibold)
                        Text(c.ip + (c.firmware.isEmpty ? "" : tr(", system ", ", system ") + c.firmware)).foregroundColor(.mute)
                    }
                    Spacer()
                    Button(tr("Edytuj", "Edit")) { editing = c }.buttonStyle(Secondary())
                    Button(tr("Usuń", "Remove")) { model.removeConsole(c.id) }.buttonStyle(Secondary(danger: true))
                }
                .padding(12).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.act : Color.edge, lineWidth: on ? 2 : 1))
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
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Konsola", "Console")).font(.system(size: 20, weight: .bold))
            field(tr("Nazwa", "Name"), "PS4", $console.name)
            field(tr("Adres IP", "IP address"), "192.168.0.20", $console.ip)
            field(tr("Wersja systemu (opcjonalnie)", "System version (optional)"), "9.00", $console.firmware)
            if let error { Text(error).foregroundColor(.bad) }
            HStack {
                Button(tr("Anuluj", "Cancel")) { dismiss() }.buttonStyle(Secondary()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(tr("Zapisz", "Save"), action: save).buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .font(.system(size: 14)).foregroundColor(.ink).padding(24).frame(width: 380).background(Color.page)
    }

    private func field(_ t: String, _ hint: String, _ b: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(t).fontWeight(.medium); TextField(hint, text: b).textFieldStyle(Field()).accessibilityLabel(Text(t)) }
    }

    private func save() {
        var c = console
        c.ip = c.ip.trimmingCharacters(in: .whitespaces)
        c.name = c.name.trimmingCharacters(in: .whitespaces)
        if c.name.isEmpty { c.name = "PS4" }
        error = ConsoleCheck.problem(ip: c.ip, firmware: c.firmware)
        guard error == nil else { return }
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
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.bar))
            HStack(spacing: 10) {
                Button(tr("Odśwież", "Refresh")) { lines = Log.shared.recent }.buttonStyle(Secondary())
                Button(tr("Kopiuj", "Copy")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string) }.buttonStyle(Secondary())
                if let u = Log.shared.url { Button(tr("Pokaż w Finderze", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(Secondary()) }
            }
        }
    }
}
