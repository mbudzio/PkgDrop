import PkgDropCore
import SwiftUI

/// Pierwsze uruchomienie krok po kroku.
struct StartView: View {
    @ObservedObject var model: AppModel
    @State var step = 0
    @State private var chosen = ""
    @State private var names: [String: String] = [:]
    @State private var manual = false
    @State private var address = ""
    @State private var firmware = ""
    @State private var error: String?
    @State private var over = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) { Brand(size: 30); Text("PkgDrop").font(.system(size: 22, weight: .semibold)) }.padding(.top, 72).padding(.bottom, 12)
                ForEach(0..<3, id: \.self) { i in
                    Text("\(i + 1). " + [tr("Przygotuj PS4", "Prepare the PS4"), tr("Połącz konsolę", "Connect the console"), tr("Wyślij pierwszy plik", "Send the first file")][i])
                        .fontWeight(i == step ? .semibold : .regular).foregroundColor(i == step ? .ink : .mute)
                        .accessibilityAddTraits(i == step ? .isSelected : [])
                }
                Spacer()
                Picker(tr("Język", "Language"), selection: $model.settings.language) { LanguageOptions() }.labelsHidden().frame(width: 180)
            }
            .font(.system(size: 15)).foregroundColor(.ink).padding(24).frame(width: 280, alignment: .leading).frame(maxHeight: .infinity).background(Color.elevated)
            Divider().overlay(Color.rule)
            VStack(alignment: .leading, spacing: 0) {
                switch step {
                case 0: prepare
                case 1: connect
                default: first
                }
            }
            .font(.system(size: 15)).padding(.horizontal, 48).padding(.top, 56).padding(.bottom, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear { if let f = model.found?.first, chosen.isEmpty { chosen = f } }
        .onChange(of: model.found) { f in if !(f ?? []).contains(chosen) { chosen = f?.first ?? "" } }
    }

    private func title(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.system(size: 28, weight: .bold))
            Text(sub).foregroundColor(.mute).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 24)
    }

    private var prepare: some View {
        Group {
            title(tr("Przygotuj PS4", "Prepare the PS4"), tr("PkgDrop działa z konsolą, na której uruchomiono GoldHEN lub inny HEN.", "PkgDrop works with a console that is running GoldHEN or another HEN."))
            VStack(alignment: .leading, spacing: 18) {
                point("wifi", tr("Podłącz PS4 i Maca do tej samej sieci.", "Connect the PS4 and the Mac to the same network."), tr("Kabel jest szybszy niż Wi-Fi.", "A cable is faster than Wi-Fi."))
                point("gamecontroller", tr("Otwórz na PS4 Remote Package Installer.", "Open Remote Package Installer on the PS4."), tr("Zostaw go na ekranie, bo zminimalizowany traci połączenie.", "Keep it on screen, because it loses its connection in the background."))
                point("lock.open", tr("Pozwól PkgDrop na dostęp do sieci lokalnej.", "Allow PkgDrop to access the local network."), tr("macOS może o to zapytać w następnym kroku.", "macOS may ask you in the next step."))
            }
            Spacer()
            HStack {
                Button(tr("Pomiń", "Skip")) { model.settings.ready = true }.buttonStyle(Secondary(height: 44))
                Spacer()
                Button(tr("Szukaj konsoli", "Find the console")) { step = 1; model.search() }.buttonStyle(Primary(height: 44)).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func point(_ icon: String, _ t: String, _ s: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon).font(.system(size: 20)).foregroundColor(.act).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) { Text(t).fontWeight(.semibold); Text(s).foregroundColor(.mute) }
        }
    }

    private var hits: [String] { model.found ?? [] }

    private var connect: some View {
        Group {
            if model.searching {
                title(tr("Szukam konsoli", "Looking for the console"), tr("To potrwa kilka sekund.", "This takes a few seconds."))
                ProgressView().controlSize(.small)
            } else {
                title(hits.isEmpty ? tr("Nie znaleziono konsoli", "No console found") : hits.count == 1 ? tr("Znaleziono konsolę", "Console found") : tr("Wybierz konsolę", "Choose the console"),
                      hits.isEmpty ? tr("Sprawdź, czy Remote Package Installer jest otwarty na ekranie PS4 i czy PkgDrop ma dostęp do sieci lokalnej: Ustawienia systemowe, Prywatność i ochrona, Sieć lokalna.",
                                        "Check that Remote Package Installer is open on the PS4's screen and that PkgDrop has local network access: System Settings, Privacy & Security, Local Network.")
                          : tr("Nazwij ją, żeby łatwo ją rozpoznać.", "Give it a name so it's easy to recognize."))
                VStack(spacing: 10) {
                    ForEach(hits, id: \.self) { ip in hit(ip) }
                    if manual || hits.isEmpty {
                        HStack(spacing: 12) {
                            Text(tr("Adres IP konsoli", "Console IP address")).fontWeight(.medium)
                            TextField("192.168.0.20", text: $address).textFieldStyle(Field()).frame(width: 170).onSubmit(join)
                            Spacer()
                        }
                    }
                }
                HStack(spacing: 12) {
                    Text(tr("Wersja systemu", "System version")).fontWeight(.medium)
                    TextField(tr("np. 9.00", "e.g. 9.00"), text: $firmware).textFieldStyle(Field()).frame(width: 96)
                    Text(tr("Ostrzeżemy, gdy pakiet wymaga nowszej. Można pominąć.", "We'll warn you when a package needs a newer one. Optional.")).font(.system(size: 13)).foregroundColor(.mute)
                }
                .padding(.top, 20)
                HStack(spacing: 20) {
                    Button(tr("Szukaj ponownie", "Search again")) { error = nil; model.search() }
                    if !manual && !hits.isEmpty { Button(tr("Wpisz adres ręcznie", "Enter the address")) { manual = true } }
                }
                .buttonStyle(Plain()).padding(.top, 12)
                if let error { Text(error).foregroundColor(.bad).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
            }
            Spacer()
            HStack {
                Button(tr("Wstecz", "Back")) { step = 0 }.buttonStyle(Secondary(height: 44))
                Spacer()
                Button(tr("Połącz", "Connect"), action: join).buttonStyle(Primary(height: 44)).disabled(model.searching || (chosen.isEmpty && address.isEmpty)).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func hit(_ ip: String) -> some View {
        let on = chosen == ip && address.isEmpty
        return HStack(spacing: 14) {
            Button { chosen = ip; address = "" } label: {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 18)).foregroundColor(on ? .act : .mute)
            }
            .buttonStyle(.plain).accessibilityLabel(Text(ip)).accessibilityAddTraits(on ? .isSelected : [])
            TextField(tr("Nazwa", "Name"), text: Binding(get: { names[ip] ?? "PS4" }, set: { names[ip] = $0 })).textFieldStyle(Field()).frame(width: 200)
            Text(ip).monospacedDigit().foregroundColor(.mute)
            Spacer()
            Text(tr("Odpowiada", "Responding")).fontWeight(.medium).foregroundColor(.goodText)
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 10).fill(on ? Color.soft : .clear))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.act : Color.edge, lineWidth: on ? 2 : 1))
        .contentShape(Rectangle()).onTapGesture { chosen = ip; address = "" }
    }

    private func join() {
        let ip = address.isEmpty ? chosen : address.trimmingCharacters(in: .whitespaces)
        error = ConsoleCheck.problem(ip: ip, firmware: firmware)
        guard error == nil, let a = Console.parse(address: ip) else { return }
        let n = (names[ip] ?? "PS4").trimmingCharacters(in: .whitespaces)
        model.save(Console(name: n.isEmpty ? "PS4" : n, ip: a.ip, firmware: ConsoleCheck.clean(firmware), port: a.port), select: true)
        step = 2
    }

    private var first: some View {
        Group {
            title(tr("Wyślij pierwszy plik", "Send the first file"), tr("Upuść plik .pkg z homebrew lub kopią własnej gry.", "Drop a .pkg file with homebrew or a copy of your own game."))
            VStack(spacing: 20) {
                DropMark(over: over, size: 72)
                Button(tr("Wybierz pliki", "Choose files")) { model.pickFiles(); finish(ifAny: true) }.buttonStyle(Secondary(height: 44))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 16).fill(Color.surface))
            .dropDestination(for: URL.self) { u, _ in model.add(u.filter(\.isFileURL)); finish(ifAny: false); return true } isTargeted: { over = $0 }
            HStack {
                Button(tr("Wstecz", "Back")) { step = 1 }.buttonStyle(Secondary(height: 44))
                Spacer()
                Button(tr("Gotowe", "Done")) { finish(ifAny: false) }.buttonStyle(Primary(height: 44)).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 24)
        }
    }

    private func finish(ifAny: Bool) {
        if ifAny { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if !model.items.isEmpty { finish(ifAny: false) } }; return }
        model.settings.ready = true
        model.askForNotifications()
    }
}

enum ConsoleCheck {
    static func problem(ip: String, firmware: String) -> String? {
        guard let a = Console.parse(address: ip) else { return tr("Adres powinien wyglądać tak: 192.168.0.20", "The address should look like this: 192.168.0.20") }
        if let p = a.port, Console.loaderPorts.contains(p) {
            return tr("Port \(String(p)) zwykle należy do GoldHEN BinLoader, który uruchamia wszystko, co dostanie. Zapytanie mogłoby zawiesić PS4, więc PkgDrop go nie używa.",
                      "Port \(String(p)) usually belongs to GoldHEN's BinLoader, which runs anything it receives. A request could crash the PS4, so PkgDrop doesn't use it.")
        }
        if !firmware.trimmingCharacters(in: .whitespaces).isEmpty, Firmware.number(firmware) == nil { return tr("Wersja systemu powinna wyglądać tak: 9.00", "The system version should look like this: 9.00") }
        return nil
    }

    static func clean(_ f: String) -> String { Firmware.number(f).map { String(format: "%d.%02d", $0 / 100, $0 % 100) } ?? "" }
}

struct LanguageOptions: View {
    var body: some View {
        Text(tr("Język systemu", "System language")).tag(Language.system)
        Text("Polski").tag(Language.pl)
        Text("English").tag(Language.en)
    }
}
