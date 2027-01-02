import PkgDropCore
import SwiftUI

public struct RootView: View {
    @ObservedObject var model: AppModel
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        Group {
            if model.settings.ready { MainView(model: model) } else { StartView(model: model) }
        }
        .id(model.settings.language)
        .foregroundColor(.ink)
        .font(.system(size: 13))
        .background(Color.page)
        .frame(minWidth: 960, idealWidth: 1080, maxWidth: .infinity, minHeight: 620, idealHeight: 720, maxHeight: .infinity)
        .ignoresSafeArea()
        .alert(tr("Nie dodano wszystkich plików", "Some files weren't added"), isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
        .alert(tr("Aktualizacja", "Update"), isPresented: Binding(get: { model.updateAlert != nil }, set: { if !$0 { model.updateAlert = nil } })) {
            Button("OK") {}
        } message: { Text(model.updateAlert ?? "") }
        .alert(tr("Pokazywać wolne miejsce na PS4?", "Show free space on the PS4?"), isPresented: $model.askSpace) {
            Button(tr("Włącz", "Turn on")) { model.allowSpace() }
            Button(tr("Anuluj", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("PkgDrop uruchomi na PS4 mały program przez BinLoader w GoldHEN. Program działa w pamięci konsoli i tylko odczytuje stan dysków. Niczego nie instaluje ani nie zapisuje, a minutę po zamknięciu PkgDrop sam się wyłącza.\n\nW rzadkich przypadkach taki program może zawiesić konsolę. Włącz go, gdy nikt nie gra. Możesz go wyłączyć w Ustawieniach.",
                    "PkgDrop will start a small program on the PS4 through GoldHEN's BinLoader. It runs in the console's memory and only reads the drives. It doesn't install or save anything, and ends by itself a minute after PkgDrop closes.\n\nIn rare cases a program like this can freeze the console. Turn it on when nobody is playing. You can turn it off in Settings."))
        }
        .alert(tr("Nie odczytano wolnego miejsca", "Free space wasn't read"), isPresented: Binding(get: { model.spaceProblem != nil }, set: { if !$0 { model.spaceProblem = nil } })) {
            Button("OK") {}
        } message: { Text(model.spaceProblem ?? "") }
    }
}

struct MainView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model).frame(width: 230)
            Rectangle().fill(Color.rule).frame(width: 1)
            VStack(spacing: 0) {
                TopBar(model: model)
                Hairline()
                if let u = model.update { UpdateBanner(model: model, update: u); Hairline() }
                if let e = model.serverError {
                    Text(e).foregroundColor(.bad).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.badSoft)
                }
                switch model.page {
                case .queue: QueueView(model: model)
                case .phone: PageFrame(tr("Wysyłanie z telefonu", "Sending from the phone")) { PhoneSection(model: model) }
                case .log: PageFrame(tr("Dziennik zdarzeń", "Event log"), scrolls: false) { LogPage() }
                case .settings: PageFrame(tr("Ustawienia", "Settings")) { SettingsPage(model: model) }
                case .about: PageFrame(tr("O programie", "About")) { AboutPage(model: model) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Color.rule).frame(height: 1) }
}

/// Title and margins shared by every page except the queue.
struct PageFrame<V: View>: View {
    var title: String
    var scrolls: Bool
    var content: V
    init(_ title: String, scrolls: Bool = true, @ViewBuilder _ content: () -> V) { self.title = title; self.scrolls = scrolls; self.content = content() }

    var body: some View {
        if scrolls { ScrollView { inside } } else { inside }
    }

    private var inside: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: scrolls ? nil : .infinity, alignment: .topLeading)
    }
}

struct Sidebar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: Art.tray).resizable().scaledToFit().frame(width: 20, height: 20).foregroundColor(.act).accessibilityHidden(true)
                Text("PkgDrop").font(.system(size: 16, weight: .bold))
                Text("v" + AppModel.version).font(.system(size: 12)).monospacedDigit().foregroundColor(.mute)
            }
            .padding(.top, 48).padding(.horizontal, 4)
            UpdateButton(model: model, prominent: false).padding(.leading, 32).padding(.top, 3).padding(.bottom, 16)
            Text(tr("KONSOLE", "CONSOLES")).font(.system(size: 11, weight: .semibold)).foregroundColor(.mute).padding(.horizontal, 4).padding(.bottom, 6)
            console
            Hairline().padding(.vertical, 14)
            VStack(spacing: 2) { ForEach(Page.allCases, id: \.self, content: link) }
            Spacer(minLength: 12)
            Hairline().padding(.bottom, 12)
            server
        }
        .padding(.horizontal, 12).padding(.bottom, 14)
        .frame(maxHeight: .infinity, alignment: .top).background(Color.elevated)
    }

    private var console: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if model.console != nil { Dot(on: model.online) }
            VStack(alignment: .leading, spacing: 0) {
                Text(model.console?.name ?? tr("Brak konsoli", "No console")).fontWeight(.semibold).lineLimit(1)
                HStack(spacing: 6) {
                    if let c = model.console { Text(c.address).monospacedDigit().foregroundColor(.mute).lineLimit(1) }
                    Spacer(minLength: 0)
                    Button(tr("Zarządzaj", "Manage")) { model.manageConsoles() }.buttonStyle(Plain())
                }
                .font(.system(size: 12))
            }
        }
        .padding(.horizontal, 10).padding(.top, 7).padding(.bottom, 3).card(9)
    }

    private func name(_ p: Page) -> (String, String) {
        switch p {
        case .queue: return (tr("Kolejka plików", "File queue"), "list.bullet")
        case .phone: return (tr("Wysyłanie z telefonu", "Sending from the phone"), "iphone")
        case .log: return (tr("Dziennik zdarzeń", "Event log"), "doc.text")
        case .settings: return (tr("Ustawienia", "Settings"), "gearshape")
        case .about: return (tr("O programie", "About"), "info.circle")
        }
    }

    private func link(_ p: Page) -> some View {
        let on = p == model.page, n = name(p), phones = p == .phone && model.settings.phone ? model.settings.tokens.count : 0
        return Button { model.page = p } label: {
            HStack(spacing: 9) {
                Image(systemName: n.1).font(.system(size: 14)).foregroundColor(.act).frame(width: 20)
                Text(n.0).fontWeight(on ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if phones > 0 {
                    Text("\(phones)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(.mute).fixedSize().padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.slot)).help(tr("Połączone telefony", "Connected phones"))
                }
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.slot : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var server: some View {
        let on = model.serverPort > 0
        return HStack(spacing: 8) {
            Circle().fill(on ? Color.good : Color.faint).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("Serwer lokalny:", "Local server:")).font(.system(size: 12, weight: .semibold))
                Text(on ? tr("Aktywny (port \(String(model.serverPort)))", "Active (port \(String(model.serverPort)))") : tr("Wyłączony", "Off")).font(.system(size: 12)).monospacedDigit().foregroundColor(.mute)
            }
            Spacer(minLength: 4)
            Toggle(tr("Serwer lokalny", "Local server"), isOn: Binding(get: { model.serverPort > 0 }, set: { model.setServer($0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(.act).disabled(model.active != nil)
        }
        .padding(.horizontal, 4)
        .help(model.active != nil ? tr("Serwera nie można wyłączyć, gdy PS4 pobiera plik.", "The server can't be turned off while the PS4 is downloading.")
              : tr("PS4 pobiera pliki z tego serwera. Wyłączenie wstrzymuje kolejkę.", "The PS4 downloads files from this server. Turning it off pauses the queue."))
    }
}

struct TopBar: View {
    @ObservedObject var model: AppModel
    @State private var pasting = false

    var body: some View {
        // In a narrow window "Reconnect" shrinks to its icon, so the console's status stays readable.
        ViewThatFits(in: .horizontal) { bar(short: false); bar(short: true) }
            .frame(maxWidth: .infinity).frame(height: 52).background(Color.page)
    }

    private func bar(short: Bool) -> some View {
        HStack(spacing: 8) {
            ConsoleMenu(model: model)
            if model.console != nil, !model.online {
                Button { model.reconnect() } label: {
                    if short { Image(systemName: "arrow.clockwise") } else { Label(tr("Połącz ponownie", "Reconnect"), systemImage: "arrow.clockwise") }
                }
                .buttonStyle(Secondary()).disabled(!model.checked).help(tr("Połącz ponownie", "Reconnect")).accessibilityLabel(Text(tr("Połącz ponownie", "Reconnect")))
            }
            Spacer(minLength: 4)
            Button { model.page = .queue; model.pickFiles() } label: { Label(tr("Dodaj plik PKG", "Add PKG file"), systemImage: "plus") }.buttonStyle(Primary())
            Button { pasting = true } label: { Label(tr("Wklej link", "Paste link"), systemImage: "link") }.buttonStyle(Secondary())
                .popover(isPresented: $pasting, arrowEdge: .bottom) { LinkForm(model: model) { pasting = false; model.page = .queue }.padding(18).frame(width: 440) }
            Button { model.showSettings() } label: { Image(systemName: "gearshape") }.buttonStyle(Secondary())
                .help(tr("Ustawienia (⌘,)", "Settings (⌘,)")).accessibilityLabel(Text(tr("Ustawienia", "Settings")))
        }
        .padding(.horizontal, 16)
    }
}

/// Looks for a new version, and installs it once one is found.
struct UpdateButton: View {
    @ObservedObject var model: AppModel
    /// A bordered button instead of a text link.
    var prominent: Bool

    var body: some View {
        if model.updating || model.checkingUpdate {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(model.updating ? tr("Aktualizuję…", "Updating…") : tr("Sprawdzam…", "Checking…")).foregroundColor(.mute)
            }
            .frame(height: 26)
        } else if let u = model.update {
            Button(tr("Zaktualizuj do \(u.version)", "Update to \(u.version)")) { model.runUpdate() }.buttonStyle(Primary(height: 26))
        } else if prominent {
            Button(tr("Sprawdź aktualizacje", "Check for updates")) { model.checkUpdate(manual: true) }.buttonStyle(Secondary())
        } else {
            Button(tr("Sprawdź aktualizacje", "Check for updates")) { model.checkUpdate(manual: true) }.buttonStyle(Plain())
        }
    }
}

struct UpdateBanner: View {
    @ObservedObject var model: AppModel
    var update: Update
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").foregroundColor(.act)
            Text(tr("Dostępna aktualizacja \(update.version)", "Update \(update.version) is available")).fontWeight(.semibold)
            Spacer(minLength: 8)
            Button(tr("Zmiany", "Changes")) { openURL(update.page) }.buttonStyle(Secondary())
            if model.updating {
                ProgressView().controlSize(.small).padding(.leading, 4)
                Text(tr("Aktualizuję…", "Updating…")).foregroundColor(.mute)
            } else {
                Button(tr("Zaktualizuj", "Update")) { model.runUpdate() }.buttonStyle(Primary())
            }
        }
        .padding(.horizontal, 16).frame(height: 46).background(Color.soft)
    }
}

struct ConsoleMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            ForEach(model.settings.consoles) { c in
                Button { model.settings.selected = c.id } label: {
                    if c.id == model.console?.id { Label("\(c.name) (\(c.address))", systemImage: "checkmark") } else { Text("\(c.name) (\(c.address))") }
                }
            }
            Divider()
            Button(tr("Zarządzaj konsolami", "Manage consoles")) { model.manageConsoles() }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "gamecontroller.fill").foregroundColor(.mute)
                if let c = model.console {
                    Text("\(c.name) (\(c.address))").fontWeight(.medium).monospacedDigit().lineLimit(1).truncationMode(.middle)
                    Text("•").foregroundColor(.mute)
                    Text(model.online ? tr("połączona", "connected") : model.checked ? tr("nie odpowiada", "not responding") : tr("sprawdzam…", "checking…"))
                        .foregroundColor(model.online ? .goodText : model.checked ? .warnText : .mute).fixedSize()
                } else {
                    Text(tr("Brak konsoli", "No console")).fontWeight(.medium)
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundColor(.mute)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.surface)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.edge))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help(model.online ? "" : tr("Otwórz Remote Package Installer na PS4.", "Open Remote Package Installer on the PS4."))
    }
}

struct LinkForm: View {
    @ObservedObject var model: AppModel
    var done: () -> Void = {}
    @State private var text = ""
    @State private var typing = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Link do pliku lub projektu na GitHubie", "Link to a file or a GitHub project")).fontWeight(.medium)
            HStack(spacing: 8) {
                LinkField(text: $text, typing: $typing, hint: "https://", label: tr("Link do pliku lub projektu na GitHubie", "Link to a file or a GitHub project"),
                          ready: true, send: send)
                Button(tr("Dodaj link", "Add link"), action: send).buttonStyle(Secondary()).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error { Text(error).foregroundColor(.bad).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func send() {
        error = model.add(link: text)
        if error == nil { text = ""; done() }
    }
}
