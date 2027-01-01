import PkgDropCore
import SwiftUI
import UniformTypeIdentifiers

public struct RootView: View {
    @ObservedObject var model: AppModel
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        Group {
            if model.settings.ready { MainView(model: model) } else { StartView(model: model) }
        }
        .id(model.settings.language)
        .foregroundColor(.ink)
        .font(.system(size: 14))
        .background(Color.page)
        .frame(minWidth: 820, idealWidth: 960, maxWidth: .infinity, minHeight: 560, idealHeight: 640, maxHeight: .infinity)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .alert(tr("Nie dodano wszystkich plików", "Some files weren't added"), isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
        .alert(tr("Aktualizacja", "Update"), isPresented: Binding(get: { model.updateAlert != nil }, set: { if !$0 { model.updateAlert = nil } })) {
            Button("OK") {}
        } message: { Text(model.updateAlert ?? "") }
    }
}

struct MainView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    @State private var over = false
    @State private var pasting = false
    @State private var filter: Filt = .all

    enum Filt: CaseIterable {
        case all, active, done
        var label: String {
            switch self {
            case .all: return tr("Wszystkie", "All")
            case .active: return tr("Aktywne", "Active")
            case .done: return tr("Zakończone", "Done")
            }
        }
    }

    private var shown: [QueueItem] {
        switch filter {
        case .all: return model.items
        case .active: return model.items.filter { $0.state != .done }
        case .done: return model.items.filter { $0.state == .done }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.rule)
            if let u = model.update {
                updateBanner(u)
                Divider().overlay(Color.rule)
            }
            if !model.items.isEmpty {
                filterBar
                Divider().overlay(Color.rule)
            }
            if let e = model.serverError {
                Text(e).foregroundColor(.bad).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.badSoft)
            }
            if model.items.isEmpty {
                EmptyQueue(model: model, over: over)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { i in
                            QueueRow(model: model, item: i, selected: i.id == model.selected?.id)
                            if i.id != shown.last?.id { Divider().overlay(Color.rule) }
                        }
                    }
                }
                .overlay { if over { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.act, lineWidth: 3).padding(6) } }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let f = urls.filter(\.isFileURL)
            if !f.isEmpty { model.add(f) }
            urls.filter { !$0.isFileURL }.forEach { u in if let e = model.add(link: u.absoluteString) { model.message = e } }
            return true
        } isTargeted: { over = $0 }
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) { Brand(size: 26); Text("PkgDrop").font(.system(size: 16, weight: .bold)) }
            Divider().frame(height: 22).overlay(Color.edge)
            Button(tr("Dodaj", "Add")) { model.pickFiles() }.buttonStyle(Primary(height: 32))
            Button(tr("Wklej link", "Paste link")) { pasting = true }.buttonStyle(Secondary())
                .popover(isPresented: $pasting, arrowEdge: .bottom) { LinkForm(model: model) { pasting = false }.padding(20).frame(width: 440) }
            ConsoleMenu(model: model) { openWindow(id: "settings") }
            Spacer(minLength: 8)
            Button { openWindow(id: "settings") } label: {
                Image(systemName: "gearshape").font(.system(size: 16)).foregroundColor(.mute).frame(width: 36, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.surface)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.edge)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(tr("Ustawienia", "Settings")).accessibilityLabel(Text(tr("Ustawienia", "Settings")))
        }
        .padding(.leading, 88).padding(.trailing, 16).frame(height: 56).background(Color.bar)
    }

    private func updateBanner(_ u: Update) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").foregroundColor(.act)
            Text(tr("Dostępna aktualizacja \(u.version)", "Update \(u.version) is available")).fontWeight(.semibold)
            Spacer(minLength: 8)
            Button(tr("Zmiany", "Changes")) { openURL(u.page) }.buttonStyle(Secondary())
            if model.updating {
                ProgressView().controlSize(.small).padding(.leading, 4)
                Text(tr("Aktualizuję…", "Updating…")).foregroundColor(.mute)
            } else {
                Button(tr("Zaktualizuj", "Update")) { model.runUpdate() }.buttonStyle(Primary(height: 30))
            }
        }
        .padding(.horizontal, 14).frame(height: 46).background(Color.act.opacity(0.12))
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(Filt.allCases, id: \.self) { f in
                    Button { filter = f } label: {
                        Text(f.label).fontWeight(filter == f ? .semibold : .regular).foregroundColor(filter == f ? .ink : .mute)
                            .padding(.horizontal, 11).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 5).fill(filter == f ? Color.edge : .clear)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2).background(RoundedRectangle(cornerRadius: 7).fill(Color.fieldBack))
            if model.items.contains(where: { $0.state == .done }) {
                Button(tr("Usuń wysłane", "Clear sent")) { model.act { $0.clearFinished() } }.buttonStyle(Plain())
            }
            Spacer(minLength: 8)
            if let a = model.active, a.speed > 1 {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down").font(.system(size: 10, weight: .bold)).foregroundColor(.link)
                    Text(Texts.speed(a.speed) + " · " + tr("1 z \(model.items.count) w toku", "1 of \(model.items.count) active"))
                }
                .foregroundColor(.mute).monospacedDigit()
            } else if model.waiting > 0 {
                Text(tr("\(model.waiting) w kolejce", "\(model.waiting) queued")).foregroundColor(.mute)
            }
        }
        .padding(.horizontal, 14).frame(height: 38).background(Color.page)
    }
}

struct ConsoleMenu: View {
    @ObservedObject var model: AppModel
    var settings: () -> Void

    var body: some View {
        Menu {
            ForEach(model.settings.consoles) { c in
                Button { model.settings.selected = c.id } label: {
                    if c.id == model.console?.id { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                }
            }
            Divider()
            Button(tr("Ustawienia konsol", "Console settings"), action: settings)
        } label: {
            HStack(spacing: 8) {
                Dot(on: model.online)
                Text(model.console?.name ?? tr("Brak konsoli", "No console")).fontWeight(.semibold).lineLimit(1)
                if model.console != nil {
                    Text(model.online ? tr("połączona", "connected") : tr("nie odpowiada", "not responding")).foregroundColor(.mute).lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundColor(.mute)
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.page))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.edge))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(model.online ? "" : tr("Otwórz Remote Package Installer na PS4.", "Open Remote Package Installer on the PS4."))
    }
}

struct LinkForm: View {
    @ObservedObject var model: AppModel
    var done: () -> Void = {}
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Link do pliku lub projektu na GitHubie", "Link to a file or a GitHub project")).fontWeight(.medium)
            HStack(spacing: 8) {
                TextField("https://", text: $text).textFieldStyle(Field()).onSubmit(send)
                    .accessibilityLabel(Text(tr("Link do pliku lub projektu na GitHubie", "Link to a file or a GitHub project")))
                Button(tr("Dodaj link", "Add link"), action: send).buttonStyle(Secondary(height: 38)).disabled(text.isEmpty)
            }
            if let error { Text(error).foregroundColor(.bad).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func send() {
        error = model.add(link: text)
        if error == nil { text = ""; done() }
    }
}

struct EmptyQueue: View {
    @ObservedObject var model: AppModel
    var over: Bool

    var body: some View {
        VStack(spacing: 0) {
            SlotMark(over: over).padding(.bottom, 28)
            Text(tr("Upuść tutaj pliki PKG", "Drop PKG files here")).font(.system(size: 28, weight: .bold))
            Text(model.console.map { tr("Trafią na „\($0.name)”, jeden po drugim.", "They go to “\($0.name)”, one after another.") } ?? tr("Najpierw dodaj konsolę w ustawieniach.", "Add a console in settings first."))
                .font(.system(size: 16)).foregroundColor(.mute).padding(.top, 8).padding(.bottom, 24)
            Button(tr("Wybierz pliki", "Choose files")) { model.pickFiles() }.buttonStyle(Primary(height: 44))
            LinkForm(model: model).frame(width: 500).padding(.top, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.bar))
        .overlay { if over { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.act, lineWidth: 3) } }
        .padding(24)
    }
}

struct QueueList: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Text(tr("Kolejka", "Queue")).font(.system(size: 20, weight: .bold))
                Spacer()
                if model.items.contains(where: { $0.state == .done }) {
                    Button(tr("Usuń wysłane", "Clear sent")) { model.act { $0.clearFinished() } }.buttonStyle(Plain())
                }
                if model.held {
                    Button(tr("Wznów wszystko", "Resume all")) { model.act { $0.holdAll(false) } }.buttonStyle(Plain())
                } else if model.active != nil || model.waiting > 0 {
                    Button(tr("Wstrzymaj wszystko", "Pause all")) { model.act { $0.holdAll(true) } }.buttonStyle(Plain())
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.items) { i in
                        QueueRow(model: model, item: i, selected: i.id == model.selected?.id)
                        if i.id != model.items.last?.id, !i.state.isActive { Divider().overlay(Color.rule) }
                    }
                }
            }
            Divider().overlay(Color.rule)
            Text(tr("Upuść kolejne pliki w dowolnym miejscu okna.", "Drop more files anywhere in the window.")).foregroundColor(.mute).padding(.horizontal, 12).padding(.vertical, 14)
        }
        .padding(.top, 18).padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct QueueRow: View {
    @ObservedObject var model: AppModel
    var item: QueueItem
    var selected: Bool
    @State private var fixing = false
    @State private var address = ""

    private var line: String {
        var p = [item.info.kind == .other && item.isLink ? tr("Link", "Link") : item.info.kind.label]
        if item.info.kind == .patch, !item.info.version.isEmpty { p[0] += " " + item.info.version }
        if item.size > 0 { p.append(Texts.size(item.size)) }
        return p.joined(separator: ", ")
    }

    var body: some View {
        Group {
            if item.state.isActive { live } else { rest }
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(item.state.isActive ? Color.soft : selected ? Color.bar : .clear))
        .contentShape(Rectangle())
        .onTapGesture { model.selection = item.id }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if item.state == .waiting { Button(tr("Wyślij jako następny", "Send next")) { model.act { $0.moveUp(item.id) } } }
            Button(item.state.isActive ? tr("Przerwij", "Stop") : tr("Usuń z listy", "Remove from list")) { model.act { $0.cancel(item.id) } }
        }
        .alert(tr("Popraw link", "Fix link"), isPresented: $fixing) {
            TextField("https://", text: $address)
            Button(tr("Wyślij", "Send")) { do { try model.queue.retry(item.id, link: address) } catch { model.message = (error as? Problem)?.text } }
            Button(tr("Anuluj", "Cancel"), role: .cancel) {}
        }
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                PkgIcon(data: item.info.icon, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(line).foregroundColor(.mute)
                }
                Spacer(minLength: 8)
                if item.state == .paused {
                    icon("play.fill", tr("Wznów", "Resume")) { $0.resume(item.id) }
                } else if item.state != .connecting {
                    icon("pause.fill", tr("Wstrzymaj", "Pause")) { $0.pause(item.id) }
                }
                icon("xmark", tr("Przerwij", "Stop")) { $0.cancel(item.id) }
            }
            Bar(value: item.fraction)
            HStack(alignment: .firstTextBaseline) {
                Text(progress)
                Spacer(minLength: 12)
                if item.speed > 1, item.state != .paused {
                    Text(Texts.speed(item.speed) + (item.secondsLeft.map { tr(", zostało ", ", ") + Texts.left($0) + tr("", " left") } ?? ""))
                }
            }
            .foregroundColor(.mute).monospacedDigit()
            if let n = item.note { Text(n.text).foregroundColor(.bad).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var progress: String {
        let n = item.size > 0 ? tr("\(Texts.size(item.bytes)) z \(Texts.size(item.size))", "\(Texts.size(item.bytes)) of \(Texts.size(item.size))") : Texts.size(item.bytes)
        let p = "\(Int(item.fraction * 100))%, "
        switch item.state {
        case .connecting: return tr("Łączy z PS4", "Connecting to the PS4")
        case .fetching: return tr("Mac pobiera z internetu: ", "The Mac is downloading: ") + (item.size > 0 ? p : "") + n
        case .paused: return tr("Wstrzymane, ", "Paused, ") + p + n
        default: return p + n
        }
    }

    private var rest: some View {
        HStack(spacing: 12) {
            PkgIcon(data: item.info.icon, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                if let e = item.error ?? item.note {
                    Text(e.text).foregroundColor(item.error != nil ? .bad : .mute).fixedSize(horizontal: false, vertical: true)
                } else { Text(line).foregroundColor(.mute) }
            }
            Spacer(minLength: 8)
            switch item.state {
            case .failed:
                if item.isLink {
                    Button(tr("Popraw link", "Fix link")) { address = model.queue.link(item.id) ?? ""; fixing = true }.buttonStyle(Secondary())
                }
                Button(tr("Ponów", "Retry")) { model.act { try? $0.retry(item.id) } }.buttonStyle(Secondary())
                icon("xmark", tr("Usuń z listy", "Remove from list")) { $0.remove(item.id) }
            case .held:
                Button(tr("Wyślij mimo to", "Send anyway")) { model.act { $0.sendAnyway(item.id) } }.buttonStyle(Secondary())
                icon("xmark", tr("Usuń z listy", "Remove from list")) { $0.remove(item.id) }
            case .done:
                Text(tr("Wysłano", "Sent")).fontWeight(.medium).foregroundColor(.good)
                icon("xmark", tr("Usuń z listy", "Remove from list")) { $0.remove(item.id) }
            default:
                Text(model.held ? tr("Wstrzymany", "Held") : model.items.first { $0.state == .waiting }?.id == item.id ? tr("Następny", "Next") : tr("Czeka", "Waiting")).foregroundColor(.mute)
                icon("xmark", tr("Usuń z listy", "Remove from list")) { $0.remove(item.id) }
            }
        }
    }

    private func icon(_ name: String, _ label: String, _ f: @escaping (SendQueue) -> Void) -> some View {
        Button { model.act(f) } label: {
            Image(systemName: name).font(.system(size: 12, weight: .bold)).foregroundColor(.ink).frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.page)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.edge))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(Text("\(label): \(item.title)"))
    }
}

struct PackageCard: View {
    var item: QueueItem
    var console: Console?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PkgIcon(data: item.info.icon, size: 168).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.bar))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 20, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    if item.title != item.file { Text(item.file).foregroundColor(.mute).lineLimit(2).truncationMode(.middle) }
                }
                VStack(spacing: 9) {
                    row(tr("Rodzaj", "Type"), item.info.kind == .other && item.isLink ? "" : item.info.kind.label)
                    row(tr("Wersja", "Version"), item.info.version)
                    row(tr("Identyfikator", "Title ID"), item.info.titleID)
                    row(tr("Rozmiar", "Size"), item.size > 0 ? Texts.size(item.size) : "")
                    row(tr("Wymaga systemu", "Needs system"), item.info.firmware)
                }
                if let c = console, !item.info.firmware.isEmpty {
                    if c.firmware.isEmpty {
                        note(tr("Wpisz wersję systemu konsoli w ustawieniach, a PkgDrop sprawdzi zgodność.", "Enter the console's system version in settings and PkgDrop will check compatibility."), .mute, .bar)
                    } else if Firmware.tooOld(console: c.firmware, needs: item.info.firmware) {
                        note(tr("Ta konsola ma system \(c.firmware). Pakiet może się nie uruchomić.", "This console has system \(c.firmware). The package may not run."), .bad, .badSoft)
                    } else {
                        note(tr("Pasuje do tej konsoli. Jej system to \(c.firmware).", "Compatible with this console. Its system is \(c.firmware)."), .good, .goodSoft)
                    }
                }
            }
            .padding(20)
        }
        .frame(maxHeight: .infinity).background(Color.side)
    }

    @ViewBuilder private func row(_ k: String, _ v: String) -> some View {
        if !v.isEmpty {
            HStack(alignment: .firstTextBaseline) { Text(k).foregroundColor(.mute); Spacer(); Text(v).textSelection(.enabled).multilineTextAlignment(.trailing) }
        }
    }

    private func note(_ t: String, _ c: Color, _ b: Color) -> some View {
        Text(t).foregroundColor(c).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(12).background(RoundedRectangle(cornerRadius: 8).fill(b))
    }
}
