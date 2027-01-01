import PkgDropCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A row dragged inside the queue.
    static let queueRow = UTType(exportedAs: "io.github.mbudzio.pkgdrop.row", conformingTo: .data)
}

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
    @State private var showSent = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.rule)
            if let u = model.update {
                updateBanner(u)
                Divider().overlay(Color.rule)
            }
            if !model.items.isEmpty {
                summaryBar
                Divider().overlay(Color.rule)
            }
            if let e = model.serverError {
                Text(e).foregroundColor(.bad).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.badSoft)
            }
            if model.items.isEmpty {
                EmptyQueue(model: model, over: over)
            } else {
                ScrollView {
                    let groups = QueueGroup.split(model.items)
                    LazyVStack(spacing: 0) {
                        ForEach(groups, id: \.group) { section($0.group, $0.items, alone: groups.count == 1) }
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

    private var summary: String {
        let left = model.items.filter { $0.state.isActive || ($0.state == .waiting && !$0.blocked) }
        guard !left.isEmpty else {
            let n = model.items.filter { $0.state != .done }.count
            return n > 0 ? tr("Wymaga uwagi: \(n)", "Needs attention: \(n)") : tr("Wszystko wysłane", "Everything is sent")
        }
        let bytes = left.reduce(Int64(0)) { $0 + max(0, $1.size - $1.bytes) }
        var p = [tr("Do wysłania: \(left.count)", "To send: \(left.count)")]
        if bytes > 0 { p.append(Texts.size(bytes)) }
        if let s = model.active?.speed, s > 1, bytes > 0 { p.append(Texts.left(Double(bytes) / s)) }
        return p.joined(separator: " · ")
    }

    private var summaryBar: some View {
        HStack(spacing: 10) {
            Text(summary).foregroundColor(.mute).monospacedDigit()
            Spacer(minLength: 8)
            if model.held {
                Button(tr("Wznów kolejkę", "Resume queue")) { model.act { $0.holdAll(false) } }.buttonStyle(Primary(height: 28))
            } else if model.active != nil || model.waiting > 0 {
                Button(tr("Wstrzymaj wszystko", "Pause all")) { model.act { $0.holdAll(true) } }.buttonStyle(Plain())
            }
        }
        .padding(.horizontal, 14).frame(height: 40).background(Color.page)
    }

    private func section(_ g: QueueGroup, _ items: [QueueItem], alone: Bool) -> some View {
        let open = g != .sent || showSent || alone
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if g == .sent, !alone {
                    Button { showSent.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .bold)).frame(width: 12)
                            Text("\(g.label) (\(items.count))").fontWeight(.semibold)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(g == .now ? g.label : "\(g.label) (\(items.count))").fontWeight(.semibold)
                }
                if g == .next, let n = waitNote { Text(n).foregroundColor(.bad) }
                Spacer(minLength: 8)
                if g == .next, !model.held, let a = model.active, a.canSkip {
                    Button(tr("Pomiń i wyślij następny", "Skip and send the next one")) { model.act { $0.skip(a.id) } }.buttonStyle(Plain())
                }
                if g == .sent { Button(tr("Wyczyść", "Clear")) { model.act { $0.clearFinished() } }.buttonStyle(Plain()) }
            }
            .font(.system(size: 13)).foregroundColor(.mute).padding(.horizontal, 14).frame(height: 34).background(Color.bar)
            if open {
                ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                    QueueRow(model: model, item: i, selected: i.id == model.selected?.id, number: g == .next ? n + 1 : nil)
                    if i.id != items.last?.id { Divider().overlay(Color.rule) }
                }
            }
        }
    }

    private var waitNote: String? {
        if model.held { return tr("Kolejka jest wstrzymana", "The queue is paused") }
        if model.active?.state == .paused { return tr("Kolejka czeka na wznowienie pliku powyżej", "Waiting for the package above to resume") }
        return nil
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

struct QueueRow: View {
    @ObservedObject var model: AppModel
    var item: QueueItem
    var selected: Bool
    var number: Int?
    @State private var fixing = false
    @State private var target = false
    @State private var address = ""

    private var line: String {
        var p = [item.info.kind == .other && item.isLink ? tr("Link", "Link") : item.info.kind.label]
        if item.info.kind == .patch, !item.info.version.isEmpty { p[0] += " " + item.info.version }
        if item.size > 0 { p.append(Texts.size(item.size)) }
        return p.joined(separator: ", ")
    }

    var body: some View {
        Group {
            if item.state.isActive { live } else if item.state == .waiting { movable } else { rest }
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

    private var movable: some View {
        rest
            .overlay(alignment: .top) { if target { Rectangle().fill(Color.act).frame(height: 2).offset(y: -12) } }
            .contentShape(Rectangle())
            .onDrag {
                model.dragging = item.id
                let p = NSItemProvider()
                p.registerDataRepresentation(forTypeIdentifier: UTType.queueRow.identifier, visibility: .ownProcess) { done in
                    done(Data(item.id.utf8), nil)
                    return nil
                }
                return p
            }
            .onDrop(of: [.queueRow], isTargeted: $target) { _ in
                guard let id = model.dragging else { return false }
                model.dragging = nil
                model.act { $0.move(id, to: item.id) }
                return true
            }
            .help(tr("Przeciągnij, aby zmienić kolejność.", "Drag to change the order."))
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
            if let number { Text("\(number)").foregroundColor(.mute).monospacedDigit().frame(width: 22, alignment: .trailing) }
            PkgIcon(data: item.info.icon, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                if item.blocked || item.state == .parked {
                    Text(Texts.status(item)).foregroundColor(item.blocked ? .bad : .mute)
                } else if let e = item.error ?? item.note {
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
                Text(item.finishedAt.map { tr("Wysłano ", "Sent ") + Texts.moment($0) } ?? tr("Wysłano", "Sent")).fontWeight(.medium).foregroundColor(.good)
                icon("xmark", tr("Usuń z listy", "Remove from list")) { $0.remove(item.id) }
            default:
                if item.state == .parked {
                    Button(tr("Wznów", "Resume")) { model.act { $0.resume(item.id) } }.buttonStyle(Secondary())
                } else if item.blocked {
                    Button(tr("Wyślij mimo to", "Send anyway")) { model.act { $0.sendAnyway(item.id) } }.buttonStyle(Secondary())
                }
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
