import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

final class Options:ObservableObject {
    static let shared=Options()
    let store=UserDefaults.standard
    @Published var excel:Bool {didSet{store.set(excel,forKey:"ExcelMode")}}
    @Published var delay:Double {didSet{store.set(delay,forKey:"DelayMS")}}
    @Published var excluded:[String:String] {didSet{store.set(excluded,forKey:"Excluded")}}
    init() {
        excel=UserDefaults.standard.object(forKey:"ExcelMode") as? Bool ?? true
        delay=min(80,max(0,UserDefaults.standard.object(forKey:"DelayMS") as? Double ?? 30))
        excluded=UserDefaults.standard.dictionary(forKey:"Excluded") as? [String:String] ?? [:]
    }
}
struct SettingsView:View {
    @ObservedObject var options=Options.shared
    @State var login=SMAppService.mainApp.status == .enabled
    @State var info=""
    @State var error=false
    func add() {
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.applicationBundle]
        picker.directoryURL=URL(fileURLWithPath:"/Applications")
        picker.allowsMultipleSelection=true
        guard picker.runModal() == .OK else{return}
        for url in picker.urls {
            if let id=Bundle(url:url)?.bundleIdentifier,id != Bundle.main.bundleIdentifier {
                options.excluded[id]=url.deletingPathExtension().lastPathComponent
            }
        }
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:12){
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:68,height:68)
                VStack(alignment:.leading,spacing:4){
                    Text("FirstClick").font(.title.bold())
                    Text("Первый клик активирует окно и передаётся приложению.").foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.horizontal,22).padding(.top,12)
            Form {
                Section {
                    Toggle("Запускать при входе в macOS",isOn:Binding(get:{login},set:{ value in
                        do {
                            if value {try SMAppService.mainApp.register()} else {try SMAppService.mainApp.unregister()}
                            if SMAppService.mainApp.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}
                        } catch { info=error.localizedDescription;self.error=true }
                        login=SMAppService.mainApp.status == .enabled
                    }))
                }
                Section("Microsoft Excel") {
                    Toggle("Дождаться активации окна перед выбором ячейки",isOn:$options.excel)
                    HStack {
                        Text("Пауза после активации")
                        Spacer()
                        Slider(value:$options.delay,in:0...80,step:5).frame(width:145).accessibilityLabel("Задержка в миллисекундах")
                        Text("\(Int(options.delay)) мс").monospacedDigit().frame(width:52)
                    }.disabled(!options.excel)
                    HStack {
                        Text(options.excluded["com.microsoft.Excel"] == nil ? "Если клик теряется, увеличьте паузу на 5 мс." : "Excel добавлен в исключения.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Вернуть 30 мс"){options.delay=30}.disabled(options.delay==30)
                    }
                }
                Section("Исключения") {
                    ForEach(options.excluded.keys.sorted(),id:\.self) { id in
                        HStack{
                            Text(options.excluded[id] ?? id).help(id)
                            Spacer()
                            Button{options.excluded.removeValue(forKey:id)}label:{Image(systemName:"minus.circle")}.buttonStyle(.borderless).accessibilityLabel("Убрать из исключений")
                        }
                    }
                    HStack{
                        Text("В этих приложениях клик обрабатывает macOS.").foregroundStyle(.secondary).font(.callout)
                        Spacer()
                        Button("Добавить…",action:add)
                    }
                }
            }.formStyle(.grouped)
            Divider()
            HStack{
                Text("\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")  ·  Настройки хранятся на этом Mac").foregroundStyle(.secondary).font(.caption)
                Spacer()
                Button("Готово"){ NSApp.keyWindow?.close() }.keyboardShortcut(.defaultAction)
            }.padding(16)
        }.frame(width:550,height:536)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in login=SMAppService.mainApp.status == .enabled}
        .alert("Автозапуск",isPresented:$error){Button("OK"){}}message:{Text(info)}
    }
}
