import Cocoa
import CryptoKit
import UserNotifications

func prefersRussian(_ languages: [String]) -> Bool {
    languages.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
        .first { $0 == "en" || $0 == "ru" } == "ru"
}
private let russian = prefersRussian(Locale.preferredLanguages)
func L(_ ru: String, _ en: String) -> String { russian ? ru : en }

struct UpdateFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct UpdatePackage: Decodable {
    struct Asset: Decodable {
        let name: String
        let size: Int
        let digest: String?
        let browser_download_url: String
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]
    var version: String { String(tag_name.dropFirst()) }
    static let repo = "dennes544/FirstClick"
    static let endpoint = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!

    static func parts(_ value: String) throws -> [Int] {
        let fields = value.components(separatedBy: ".")
        let numbers = fields.compactMap { Int($0) }
        guard fields.count == 3, numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map({ String($0) }) == fields else { throw UpdateFailure(L("Некорректный номер версии.", "Invalid version number.")) }
        return numbers
    }

    func newer(than current: String) throws -> Bool {
        guard !draft, !prerelease, tag_name.first == "v" else { throw UpdateFailure(L("Ожидался стабильный релиз.", "Expected a stable release.")) }
        return try Self.parts(current).lexicographicallyPrecedes(Self.parts(version))
    }

    func asset() throws -> Asset {
        let matches = assets.filter { $0.name == "FirstClick.zip" }
        guard matches.count == 1, let a = matches.first, (1...52428800).contains(a.size),
              a.browser_download_url == "https://github.com/\(Self.repo)/releases/download/\(tag_name)/FirstClick.zip",
              let digest = a.digest, digest.hasPrefix("sha256:"), digest.count == 71
        else { throw UpdateFailure(L("Нет подходящего архива с контрольной суммой GitHub.", "No matching archive with a GitHub checksum.")) }
        return a
    }

    static func hash(_ bytes: Data) -> String {
        "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    func verify(_ bytes: Data) throws {
        let a = try asset()
        guard bytes.count == a.size, Self.hash(bytes) == a.digest else {
            throw UpdateFailure(L("Контрольная сумма или размер архива не совпадают.", "Archive size or checksum mismatch."))
        }
    }

    static func test() {
        let data = Data("abc".utf8)
        let a = Asset(name:"FirstClick.zip",size:3,digest:"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
                      browser_download_url:"https://github.com/dennes544/FirstClick/releases/download/v0.10.0/FirstClick.zip")
        let p = Self(tag_name:"v0.10.0",draft:false,prerelease:false,assets:[a])
        precondition(try! p.newer(than:"0.9.9"))
        precondition(!(try! p.newer(than:"0.10.0")))
        precondition(!(try! p.newer(than:"1.0.0")))
        precondition((try? parts("0.5.0-rc")) == nil)
        try! p.verify(data)
        precondition((try? p.verify(Data("abd".utf8))) == nil)
        precondition((try? Self(tag_name:"v1.0.0",draft:false,prerelease:false,assets:[a]).asset()) == nil)
        print("Update checks OK")
    }
}

func checkedTool(_ path: String, _ arguments: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath:path)
    task.arguments = arguments
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw UpdateFailure(L("Проверка или распаковка приложения не удалась.", "Could not extract or verify the app.")) }
}

func verifyReleaseSigner(_ app: URL) throws {
    // Match the exact signing certificate, without relying on system trust settings.
    let requirement = #"identifier "local.dennes544.FirstClick" and certificate leaf = H"1DA4EFE7F10D91D6FA8CA5CB47F8E92E149A515A""#
    do {
        try checkedTool("/usr/bin/codesign", ["--verify", "--strict", "-R=" + requirement, app.path])
    } catch {
        throw UpdateFailure(L("Подпись обновления не совпадает с сертификатом FirstClick. Установка отменена.", "The update signature does not match the FirstClick certificate. Installation cancelled."))
    }
}

func unpackUpdate(_ data: Data, version: String, directory: URL, checkSigner: (URL) throws -> Void = verifyReleaseSigner) throws -> URL {
    let archive = directory.appendingPathComponent("FirstClick.zip")
    try data.write(to:archive,options:.withoutOverwriting)
    try checkedTool("/usr/bin/ditto",["-x","-k",archive.path,directory.path])
    let app = directory.appendingPathComponent("FirstClick.app")
    let fm = FileManager.default
    guard let items = fm.enumerator(at:app,includingPropertiesForKeys:[.isSymbolicLinkKey]),
          try app.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == false else {
        throw UpdateFailure(L("Неверная структура архива.", "Invalid archive structure."))
    }
    for case let file as URL in items {
        if try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == true {
            throw UpdateFailure(L("В архиве обнаружена символическая ссылка.", "The archive contains a symbolic link."))
        }
    }
    try checkedTool("/usr/bin/codesign",["--verify","--deep","--strict",app.path])
    try checkSigner(app)
    guard let b = Bundle(url:app), b.bundleIdentifier == "local.dennes544.FirstClick",
          b.infoDictionary?["CFBundleShortVersionString"] as? String == version,
          b.infoDictionary?["CFBundleExecutable"] as? String == "FirstClick" else {
        throw UpdateFailure(L("Версия или идентификатор приложения не совпадают.", "App version or bundle identifier mismatch."))
    }
    return app
}

@MainActor final class Updater: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Updater()
    @Published private(set) var running = false
    @Published private(set) var available: String?
    private let defaults = UserDefaults.standard

    nonisolated static func due(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return last > now || now.timeIntervalSince(last) >= 86400
    }

    func checkIfDue() {
        guard defaults.bool(forKey: "AutoCheck"), !running,
              Self.due(last: defaults.object(forKey: "LastCheck") as? Date, now: Date()) else { return }
        check(background: true)
    }

    func enableNotifications() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
            checkIfDue()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        Task { @MainActor in self.check() }
        done()
    }

    private func notify(_ version: String) async {
        guard defaults.string(forKey: "NotifiedVersion") != version else { return }
        let content = UNMutableNotificationContent()
        content.title = L("Доступна версия ", "Update available · ") + "FirstClick " + version
        content.body = L("Нажмите, чтобы посмотреть обновление.", "Click to review the update.")
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "FirstClick.update", content: content, trigger: nil))
            defaults.set(version, forKey: "NotifiedVersion")
        } catch { /* The version remains visible in Settings. */ }
    }
    private let fm = FileManager.default
    @discardableResult private func alert(_ title:String, _ text:String, accept:String? = nil) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle:accept ?? "OK")
        if accept != nil { a.addButton(withTitle:L("Отмена", "Cancel")) }
        NSApp.activate()
        return a.runModal() == .alertFirstButtonReturn
    }

    func check(background: Bool = false) {
        guard !running else { return }
        running = true
        Task {
            defer { running = false }
            do { try await run(background: background) }
            catch {
                if background { return }
                if alert(L("Обновление не завершено", "Update failed"),error.localizedDescription,accept:L("Открыть релизы", "Open Releases")) {
                    NSWorkspace.shared.open(URL(string:"https://github.com/dennes544/FirstClick/releases")!)
                }
            }
        }
    }

    private func run(background: Bool) async throws {
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url:UpdatePackage.endpoint,timeoutInterval:20)
        req.setValue("FirstClick-macOS",forHTTPHeaderField:"User-Agent")
        let (json,response) = try await session.data(for:req)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 {if background {return}; alert(L("Релиз не найден", "Release not found"),L("На GitHub пока нет доступного стабильного выпуска.", "No stable release is available on GitHub yet."));return}
        guard status == 200 else {throw UpdateFailure(L("GitHub вернул ошибку HTTP \(status ?? 0).", "GitHub returned HTTP error \(status ?? 0)."))}
        let package = try JSONDecoder().decode(UpdatePackage.self,from:json)
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let newer = try package.newer(than:current)
        if background && !defaults.bool(forKey: "AutoCheck") { return }
        defaults.set(Date(), forKey: "LastCheck")
        guard newer else {
            available = nil
            if background { return }
            alert(L("Новых версий нет", "FirstClick is up to date"),L("Установлена версия \(current).", "Installed version \(current)."));return}
        let asset = try package.asset()
        available = package.version
        if background { await notify(package.version); return }
        guard let url = URL(string:asset.browser_download_url),
              alert(L("Обновить FirstClick до \(package.version)?", "Update FirstClick to \(package.version)?"),
                    L("Версия \(current) будет заменена, затем приложение перезапустится. Архив проверяется по SHA-256 GitHub. Проверяется сертификат FirstClick. Нотариального заверения Apple нет. Может потребоваться повторный доступ к управлению Mac.", "FirstClick \(current) will be replaced and relaunched. The app checks the GitHub checksum and FirstClick certificate. This release is not notarized by Apple. You may need to grant Accessibility access again."),
                    accept:L("Скачать и установить", "Download and Install")) else {return}
        let live = Bundle.main.bundleURL
        let parent = live.deletingLastPathComponent()
        guard live.lastPathComponent == "FirstClick.app", fm.isWritableFile(atPath:parent.path),
              !live.path.contains("/AppTranslocation/") else {throw UpdateFailure(L("Переместите FirstClick в доступную для записи папку «Программы».", "Move FirstClick to a writable Applications folder."))}
        let (data,reply) = try await session.data(from:url)
        guard (reply as? HTTPURLResponse)?.statusCode == 200, reply.url?.scheme == "https" else {
            throw UpdateFailure(L("Не удалось скачать архив.", "Could not download the archive."))
        }
        try package.verify(data)
        let stage = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:live,create:true)
        defer {try? fm.removeItem(at:stage)}
        let next = try await Task.detached {try unpackUpdate(data,version:package.version,directory:stage)}.value
        let backup = "FirstClick-backup-"+UUID().uuidString
        let old = parent.appendingPathComponent(backup)
        _ = try fm.replaceItemAt(live,withItemAt:next,backupItemName:backup,options:[.withoutDeletingBackupItem,.usingNewMetadataOnly])
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at:live,configuration:config)
        } catch {
            do { _ = try fm.replaceItemAt(live,withItemAt:old,options:.usingNewMetadataOnly) }
            catch { throw UpdateFailure(L("Не удалось восстановить приложение. Копия сохранена в \(old.path)", "Could not restore the app. A backup is available at \(old.path)")) }
            throw UpdateFailure(L("Новая версия не запустилась. Восстановлена предыдущая версия.", "The new version could not launch. The previous version was restored."))
        }
        try? fm.removeItem(at:old)
        NSApp.terminate(nil)
    }
}
