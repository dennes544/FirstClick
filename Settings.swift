import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

struct Profile: Codable, Equatable {
    var name: String
    var enabled = true
    var delay = 0.0
}

final class Options: ObservableObject {
    static let shared = Options()
    static let excelID = "com.microsoft.Excel"
    let store: UserDefaults
    @Published var excel: Bool { didSet { store.set(excel, forKey: "ExcelMode") } }
    @Published var showIcon: Bool { didSet { store.set(showIcon, forKey: "ShowIcon") } }
    @Published var automatic: Bool { didSet { store.set(automatic, forKey: "AutoCheck") } }
    @Published var profiles: [String: Profile] {
        didSet { store.set(try? JSONEncoder().encode(profiles), forKey: "Profiles") }
    }

    init(store: UserDefaults = .standard) {
        self.store = store
        excel = store.object(forKey: "ExcelMode") as? Bool ?? true
        showIcon = store.object(forKey: "ShowIcon") as? Bool ?? true
        automatic = store.object(forKey: "AutoCheck") as? Bool ?? false
        var entries = [String: Profile]()
        if let data = store.data(forKey: "Profiles"),
           let saved = try? JSONDecoder().decode([String: Profile].self, from: data) {
            entries = saved
        } else {
            for (id, name) in store.dictionary(forKey: "Excluded") as? [String:String] ?? [:] {
                entries[id] = Profile(name: name, enabled: false)
            }
        }
        let id = Self.excelID
        let delay = store.object(forKey: "DelayMS") as? Double ?? 30
        if entries[id] == nil { entries[id] = Profile(name: "Microsoft Excel", delay: delay) }
        if store.data(forKey: "Profiles") == nil { entries[id]?.delay = delay }
        profiles = entries.mapValues { p in
            var value = p
            value.delay = max(0, min(80, p.delay))
            return value
        }
    }
}

struct SettingsView: View {
    @ObservedObject var options = Options.shared
    @ObservedObject var updater = Updater.shared
    @State var login = SMAppService.mainApp.status == .enabled
    @State var info = ""
    @State var error = false
    @State var tab = 0
    @State var selected = Options.excelID
    @State var trusted = AXIsProcessTrusted()
    @State var paused = !controller.enabled

    func add() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowsMultipleSelection = true
        guard picker.runModal() == .OK else { return }
        for url in picker.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier {
                if options.profiles[id] == nil {
                    options.profiles[id] = Profile(name: url.deletingPathExtension().lastPathComponent)
                }
                selected = id
            }
        }
    }

    var general: some View {
        Form {
            Section {
                Toggle(L("Запускать при входе", "Launch at login"), isOn: Binding(get: { login }, set: { value in
                    do {
                        if value { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                    } catch { info = error.localizedDescription; self.error = true }
                    login = SMAppService.mainApp.status == .enabled
                }))
                Toggle(L("Значок в строке меню", "Show menu bar icon"), isOn: $options.showIcon)
                    .onChange(of: options.showIcon) { controller.item.isVisible = options.showIcon }
                Text(L("Чтобы открыть настройки без значка, запустите FirstClick ещё раз через Spotlight.", "If the icon is hidden, open FirstClick again from Spotlight to access settings."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section(L("Обновления", "Updates")) {
                Toggle(L("Проверять ежедневно и уведомлять", "Check daily and notify me"), isOn: $options.automatic)
                    .onChange(of: options.automatic) { if options.automatic { updater.enableNotifications() } }
                HStack {
                    Text(updater.available.map { L("Доступна версия ", "Available version ") + $0 } ?? L("Установка с подтверждением", "Ask before installing"))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(updater.running ? L("Проверка…", "Checking…") : L("Проверить сейчас", "Check now")) { updater.check() }
                        .disabled(updater.running)
                }
            }
            if !trusted {
                Button(L("Разрешить универсальный доступ…", "Allow Accessibility access…")) { controller.access() }
            }
        }.formStyle(.grouped)
    }

    var applications: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("Для остальных приложений задержки нет.", "Other apps use no extra delay."))
                    .foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button(L("Добавить…", "Add app…"), action: add)
            }.padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(options.profiles.keys.sorted(), id: \.self) { id in
                            if let p = options.profiles[id] {
                                row(id, p).id(id)
                            }
                        }
                    }.padding(16)
                }.onChange(of: selected) { reader.scrollTo(selected) }
            }
        }
    }

    func row(_ id: String, _ p: Profile) -> some View {
        let excel = id == Options.excelID
        return GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 28, height: 28)
                    }
                    Text(p.name).font(.headline).lineLimit(1).help(id)
                    Spacer()
                    if !p.enabled { Text(L("Исключение", "Excluded")).foregroundStyle(.secondary) }
                    Toggle("FirstClick", isOn: Binding(get: { p.enabled }, set: { options.profiles[id]?.enabled = $0 }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    if !excel {
                        Button { options.profiles.removeValue(forKey: id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help(L("Удалить профиль", "Remove profile"))
                    }
                }
                if p.enabled {
                    if excel { Toggle(L("Ждать фокуса перед выбором ячейки", "Wait for focus before selecting a cell"), isOn: $options.excel) }
                    if !excel || options.excel {
                        HStack {
                            Text(L("Задержка", "Delay"))
                            Slider(value: Binding(get: { p.delay }, set: { options.profiles[id]?.delay = $0 }), in: 0...80, step: 5)
                            Text(String(Int(p.delay)) + L(" мс", " ms")).monospacedDigit().frame(width: 54)
                            Button(L("Сбросить", "Reset")) { options.profiles[id]?.delay = excel ? 30 : 0 }
                        }
                    }
                }
            }.padding(10)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading) {
                    Text("FirstClick").font(.title2.bold())
                    Label(controller.statusText, systemImage: "circle.fill")
                        .foregroundStyle(trusted && !paused && controller.tap != nil ? Color.green : Color.orange).font(.caption)
                }
                Spacer()
                Button(paused ? L("Возобновить", "Resume") : L("Приостановить", "Pause")) {
                    controller.pause(); paused = !controller.enabled
                }
            }.padding(.horizontal, 20).padding(.vertical, 12)
            Picker("", selection: $tab) {
                Text(L("Основные", "General")).tag(0)
                Text(L("Приложения", "Applications")).tag(1)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 320).padding(.bottom, 12)
            Divider()
            if tab == 0 { general } else { applications }
            Divider()
            HStack {
                Text("FirstClick " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).foregroundStyle(.secondary)
                Spacer()
                Button(L("Выйти", "Quit")) { NSApp.terminate(nil) }
                Button(L("Готово", "Done")) { NSApp.keyWindow?.close() }.keyboardShortcut(.defaultAction)
            }.padding(16)
        }.frame(width: 540, height: 510)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            trusted = AXIsProcessTrusted(); paused = !controller.enabled
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = SMAppService.mainApp.status == .enabled
        }
        .alert(L("Автозапуск", "Launch at login"), isPresented: $error) { Button("OK") {} } message: { Text(info) }
    }
}
