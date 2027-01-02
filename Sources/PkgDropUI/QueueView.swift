import PkgDropCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A row dragged inside the queue.
    static let queueRow = UTType(exportedAs: "io.github.mbudzio.pkgdrop.row", conformingTo: .data)
}

struct QueueView: View {
    @ObservedObject var model: AppModel
    @State private var over = false
    @State private var showSent = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                if model.showsSpace { SpaceCard(model: model) }
                if model.checked || model.console == nil, !model.online { ConnectionBanner(model: model) }
                DropZone(model: model, over: over).frame(maxHeight: model.items.isEmpty ? .infinity : 184)
            }
            .padding(16)
            if !model.items.isEmpty {
                title.padding(.horizontal, 18).padding(.bottom, 6)
                ScrollView {
                    let groups = QueueGroup.split(model.items)
                    VStack(spacing: 12) {
                        ForEach(groups, id: \.group) { section($0.group, $0.items, alone: groups.count == 1) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 14)
                }
            }
            Hairline()
            footer
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            let f = urls.filter(\.isFileURL)
            if !f.isEmpty { model.add(f) }
            urls.filter { !$0.isFileURL }.forEach { u in if let e = model.add(link: u.absoluteString) { model.message = e } }
            return true
        } isTargeted: { over = $0 }
    }

    private var title: some View {
        HStack(spacing: 10) {
            Text(tr("Kolejka transferów", "Transfer queue") + " (\(Texts.files(model.items.count)))").font(.system(size: 14, weight: .semibold)).monospacedDigit()
            Spacer(minLength: 8)
            if model.serverPort == 0, model.held {
                Text(tr("Włącz serwer lokalny, żeby wznowić", "Turn on the local server to resume")).foregroundColor(.warnText)
            } else if model.held {
                Button(tr("Wznów kolejkę", "Resume queue")) { model.act { $0.holdAll(false) } }.buttonStyle(Primary(height: 26))
            } else if model.active != nil || model.waiting > 0 {
                Button(tr("Wstrzymaj wszystko", "Pause all")) { model.act { $0.holdAll(true) } }.buttonStyle(Plain())
            }
        }
        .frame(height: 28)
    }

    private func section(_ g: QueueGroup, _ items: [QueueItem], alone: Bool) -> some View {
        let open = g != .sent || showSent || alone
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                if g == .sent, !alone {
                    Button { showSent.toggle() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold)).frame(width: 10)
                            Text("\(g.label) (\(items.count))").fontWeight(.medium)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(g == .now ? g.label : "\(g.label) (\(items.count))").fontWeight(.medium)
                }
                if g == .next, let n = waitNote { Text(n).foregroundColor(.warnText) }
                Spacer(minLength: 8)
                if g == .next, !model.held, let a = model.active, a.canSkip {
                    Button(tr("Pomiń i wyślij następny", "Skip and send the next one")) { model.act { $0.skip(a.id) } }.buttonStyle(Plain())
                }
                if g == .sent { Button(tr("Wyczyść", "Clear")) { model.act { $0.clearFinished() } }.buttonStyle(Plain()) }
            }
            .font(.system(size: 12)).foregroundColor(.mute).padding(.horizontal, 2).frame(minHeight: 20)
            if open {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                        QueueRow(model: model, item: i, number: g == .next ? n + 1 : nil)
                        if i.id != items.last?.id { Hairline() }
                    }
                }
                .card()
            }
        }
    }

    private var waitNote: String? {
        if model.held { return tr("Kolejka jest wstrzymana", "The queue is paused") }
        if model.active?.state == .paused { return tr("Kolejka czeka na wznowienie pliku powyżej", "Waiting for the package above to resume") }
        return nil
    }

    private var footer: some View {
        let left = model.items.filter { $0.state.isActive || ($0.state == .waiting && !$0.blocked) }
        let bytes = left.reduce(Int64(0)) { $0 + max(0, $1.size - $1.bytes) }
        let attention = model.items.filter { $0.group == .attention || $0.blocked }.count
        var p = [String]()
        if left.isEmpty {
            p.append(model.items.isEmpty ? tr("Kolejka jest pusta", "The queue is empty") : attention == 0 ? tr("Wszystko wysłane", "Everything is sent") : tr("Nic nie czeka na wysłanie", "Nothing is waiting to be sent"))
        } else {
            p.append(tr("Do wysłania: ", "To send: ") + Texts.files(left.count) + (bytes > 0 ? " (\(Texts.size(bytes)))" : ""))
            if let s = model.active?.speed, s > 1, bytes > 0 { p.append(Texts.left(Double(bytes) / s)) }
        }
        if attention > 0 { p.append(tr("Wymaga uwagi: \(attention)", "Needs attention: \(attention)")) }
        return HStack(spacing: 12) {
            Text(p.joined(separator: "  •  ")).monospacedDigit().foregroundColor(.mute).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 8)
            if model.console != nil, !model.showsSpace {
                Button(tr("Pokaż wolne miejsce na PS4", "Show PS4 free space")) { model.checkSpace() }.buttonStyle(Plain()).fixedSize().disabled(!model.canReadSpace)
                    .help(model.active == nil ? tr("Odczytuje wolne miejsce przez BinLoader w GoldHEN.", "Reads the free space through GoldHEN's BinLoader.")
                                              : tr("Dostępne po zakończeniu wysyłania.", "Available once the transfer has finished."))
            }
        }
        .font(.system(size: 12)).padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
    }
}

/// Free space on the console, at the top of the queue.
struct SpaceCard: View {
    @ObservedObject var model: AppModel

    private var drive: Storage.Volume? { model.storage?.main }
    private var free: Int64? { drive?.free ?? model.free }

    /// What is still waiting to be sent, when it won't all fit. With extended storage it isn't known which drive it goes to.
    private var lack: Int64? {
        guard let free, model.storage?.extended == nil else { return nil }
        let need = model.items.filter { $0.state == .waiting }.reduce(Int64(0)) { $0 + $1.size }
        return need > free ? need - free : nil
    }

    private var tight: Bool { lack != nil || drive.map { Double($0.free) < Double($0.total) * 0.1 } ?? false }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "internaldrive.fill").font(.system(size: 24)).foregroundColor(tight ? .warn : .act).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let free {
                        Text(Texts.size(free)).font(.system(size: 24, weight: .bold)).foregroundColor(tight ? .warnText : .ink).fixedSize()
                        Text(drive.map { tr("wolne z \(Texts.size($0.total)) na PS4", "free of \(Texts.size($0.total)) on the PS4") } ?? tr("wolne na PS4", "free on the PS4"))
                            .font(.system(size: 15)).foregroundColor(.mute).lineLimit(1)
                    } else {
                        Text(tr("Wolne miejsce na PS4", "Free space on the PS4")).font(.system(size: 17, weight: .semibold))
                        Text(model.readingSpace ? "" : tr("nie odczytano", "not read yet")).font(.system(size: 15)).foregroundColor(.mute)
                    }
                    Spacer(minLength: 8)
                    status
                }
                if let d = drive { meter(d) }
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 16).padding(.vertical, 11)
        .card(11)
    }

    @ViewBuilder private var status: some View {
        if model.readingSpace {
            ProgressView().controlSize(.small)
            Text(tr("Odczytuję…", "Reading…")).font(.system(size: 13)).foregroundColor(.mute).fixedSize()
        } else if let lack {
            Label(tr("Na kolejkę brakuje \(Texts.size(lack))", "The queue needs \(Texts.size(lack)) more"), systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .medium)).foregroundColor(.warnText).lineLimit(1)
        } else if let x = model.storage?.extended {
            Text(tr("Dysk zewnętrzny: \(Texts.size(x.free)) wolne", "Extended storage: \(Texts.size(x.free)) free")).font(.system(size: 14)).foregroundColor(.mute).lineLimit(1)
        } else if model.free == nil, !model.spaceIsFresh {
            if let s = model.storage { Text(tr("Stan z ", "As of ") + Texts.moment(s.date)).font(.system(size: 13)).foregroundColor(.mute).fixedSize() }
            Button(tr("Odczytaj", "Read")) { model.checkSpace() }.buttonStyle(Secondary(height: 26)).disabled(!model.canReadSpace)
                .help(model.active == nil ? "" : tr("Dostępne po zakończeniu wysyłania.", "Available once the transfer has finished."))
        }
    }

    private func meter(_ d: Storage.Volume) -> some View {
        let used = Double(d.total - d.free) / Double(d.total)
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.slot)
                Capsule().fill(tight ? Color.warn : Color.act).frame(width: max(8, g.size.width * min(1, used)))
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel(Text(tr("Zajęte miejsce", "Used space")))
        .accessibilityValue(Text("\(Int(used * 100))%"))
    }
}

/// Shown above the drop zone while the console doesn't answer.
struct ConnectionBanner: View {
    @ObservedObject var model: AppModel

    private var new: [String] { (model.found ?? []).filter { $0 != model.console?.ip || model.console?.port != nil } }

    private var text: String {
        if model.searching { return tr("Szukam konsoli w sieci…", "Looking for a console in the network…") }
        if let f = model.found {
            if f.isEmpty { return tr("Nie znaleziono konsoli. Otwórz Remote Package Installer na PS4 i sprawdź sieć.", "No console found. Open Remote Package Installer on the PS4 and check the network.") }
            if !new.isEmpty { return tr("Znaleziono konsolę pod innym adresem.", "A console was found at another address.") }
        }
        guard let c = model.console else { return tr("Nie dodano jeszcze konsoli.", "No console has been added yet.") }
        return tr("\(c.name) (\(c.address)) nie odpowiada. Otwórz na niej Remote Package Installer.", "\(c.name) (\(c.address)) isn't responding. Open Remote Package Installer on it.")
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.warn).accessibilityHidden(true)
            Text(text).monospacedDigit().foregroundColor(.warnText).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if model.searching { ProgressView().controlSize(.small) }
            else if let ip = new.first { Button(tr("Użyj \(ip)", "Use \(ip)")) { model.use(found: ip) }.buttonStyle(Primary(height: 26)) }
            Button(tr("Skanuj sieć", "Scan network")) { model.search() }.buttonStyle(Secondary(height: 26)).disabled(model.searching)
            if model.console != nil {
                Button(tr("Sprawdź IP", "Check IP")) { model.manageConsoles(); model.testConnection() }.buttonStyle(Secondary(height: 26))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 42)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.warnSoft)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.warn.opacity(0.45)))
    }
}

struct DropZone: View {
    @ObservedObject var model: AppModel
    var over: Bool
    @State private var link = ""
    @State private var error: String?
    @State private var typing = false

    var body: some View {
        let empty = model.items.isEmpty
        VStack(spacing: empty ? 10 : 5) {
            DropMark(over: over, size: empty ? 72 : 42)
            Text(tr("Upuść tutaj pliki .PKG", "Drop .PKG files here")).font(.system(size: empty ? 26 : 19, weight: .bold)).padding(.top, empty ? 4 : 2)
            Text(tr("Możesz dodać wiele plików naraz. Trafią do kolejki.", "You can add many files at once. They go to the queue.")).font(.system(size: empty ? 15 : 14)).foregroundColor(.mute)
            HStack(spacing: 10) {
                Button { model.pickFiles() } label: { Label(tr("Wybierz pliki", "Choose files"), systemImage: "folder").fontWeight(.medium) }.buttonStyle(Secondary(height: 40))
                LinkField(text: $link, typing: $typing, hint: tr("Link HTTP lub GitHub", "HTTP or GitHub link"),
                          label: tr("Link do pliku lub projektu na GitHubie", "Link to a file or a GitHub project"), size: 15, height: 40, send: send)
                    .frame(maxWidth: 520)
                // Always looks active; with no link yet it moves the cursor to the field.
                Button(action: send) { Text(tr("Dodaj link", "Add link")).fontWeight(.medium) }.buttonStyle(Secondary(height: 40))
            }
            .font(.system(size: 15))
            .padding(.top, empty ? 12 : 6)
            if let error { Text(error).foregroundColor(.bad).lineLimit(2) }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 11).fill(over ? Color.soft : Color.surface))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(over ? Color.act : Color.edge, style: StrokeStyle(lineWidth: over ? 2 : 1, dash: [6, 4])))
    }

    private func send() {
        guard !link.trimmingCharacters(in: .whitespaces).isEmpty else { error = nil; typing = true; return }
        error = model.add(link: link)
        if error == nil { link = "" }
    }
}

struct QueueRow: View {
    @ObservedObject var model: AppModel
    var item: QueueItem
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
        .padding(.horizontal, 12).padding(.vertical, 9)
                .contentShape(Rectangle())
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
            .overlay(alignment: .top) { if target { Rectangle().fill(Color.act).frame(height: 2).offset(y: -9) } }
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
                PkgIcon(data: item.info.icon, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    Text(line).foregroundColor(.mute).monospacedDigit()
                }
                Spacer(minLength: 8)
                if item.installing {
                    ProgressView().controlSize(.small)
                } else if item.state == .paused {
                    icon("play.fill", tr("Wznów", "Resume")) { $0.resume(item.id) }
                } else if item.state != .connecting {
                    icon("pause.fill", tr("Wstrzymaj", "Pause")) { $0.pause(item.id) }
                }
                if !item.installing { icon("xmark", tr("Przerwij", "Stop")) { $0.cancel(item.id) } }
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
            if let r = route {
                Text(r).foregroundColor(.mute).fixedSize(horizontal: false, vertical: true)
            }
            if item.background, item.note == nil {
                Text(tr("PS4 pobiera w tle. Instalator jest uśpiony, więc pauza i przerwanie zadziałają po powrocie do niego.",
                        "The PS4 is downloading in the background. The installer is asleep, so pause and stop work once you return to it."))
                    .foregroundColor(.mute).fixedSize(horizontal: false, vertical: true)
            }
            if let n = item.note { Text(n.text).foregroundColor(.bad).fixedSize(horizontal: false, vertical: true) }
        }
    }

    /// Whether closing the Mac's lid stops this transfer.
    private var route: String? {
        if item.installing || item.state == .connecting { return nil }
        if item.direct, item.state != .fetching {
            return tr("PS4 pobiera sama z internetu. Możesz zamknąć Maca.", "The PS4 downloads it from the internet itself. You can close the Mac.")
        }
        return tr("Plik idzie przez Maca. Nie zamykaj pokrywy.", "The file goes through the Mac. Keep the lid open.")
    }

    private var progress: String {
        let n = item.size > 0 ? tr("\(Texts.size(item.bytes)) z \(Texts.size(item.size))", "\(Texts.size(item.bytes)) of \(Texts.size(item.size))") : Texts.size(item.bytes)
        let p = "\(Int(item.fraction * 100))%, "
        if item.installing { return tr("Pobrano. PS4 instaluje pakiet.", "Downloaded. The PS4 is installing it.") }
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
            PkgIcon(data: item.info.icon, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                if item.blocked || item.state == .parked {
                    Text(Texts.status(item)).foregroundColor(item.blocked ? .bad : .mute)
                } else if let e = item.error ?? item.note {
                    Text(e.text).foregroundColor(item.error != nil ? .bad : .mute).fixedSize(horizontal: false, vertical: true)
                } else { Text(line).foregroundColor(.mute).monospacedDigit() }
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
                Text(Texts.status(item) + (item.finishedAt.map { " " + Texts.moment($0) } ?? "")).fontWeight(.medium).foregroundColor(item.installed ? .goodText : .mute).monospacedDigit()
                    .help(item.installed ? "" : tr("PS4 pobrała cały plik, ale nie potwierdziła instalacji. Sprawdź jej powiadomienia.", "The PS4 downloaded the whole file but didn't confirm the installation. Check its notifications."))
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
            Image(systemName: name).font(.system(size: 11, weight: .semibold)).foregroundColor(.ink).frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.surface)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.edge))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(Text("\(label): \(item.title)"))
    }
}
