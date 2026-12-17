import Cocoa
import CryptoKit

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
              numbers.map({ String($0) }) == fields else { throw UpdateFailure("Некорректный номер версии.") }
        return numbers
    }

    func newer(than current: String) throws -> Bool {
        guard !draft, !prerelease, tag_name.first == "v" else { throw UpdateFailure("Ожидался стабильный релиз.") }
        return try Self.parts(current).lexicographicallyPrecedes(Self.parts(version))
    }

    func asset() throws -> Asset {
        let matches = assets.filter { $0.name == "FirstClick.zip" }
        guard matches.count == 1, let a = matches.first, (1...52428800).contains(a.size),
              a.browser_download_url == "https://github.com/\(Self.repo)/releases/download/\(tag_name)/FirstClick.zip",
              let digest = a.digest, digest.hasPrefix("sha256:"), digest.count == 71
        else { throw UpdateFailure("Нет подходящего архива с контрольной суммой GitHub.") }
        return a
    }

    static func hash(_ bytes: Data) -> String {
        "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    func verify(_ bytes: Data) throws {
        let a = try asset()
        guard bytes.count == a.size, Self.hash(bytes) == a.digest else {
            throw UpdateFailure("Контрольная сумма или размер архива не совпадают.")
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
    guard task.terminationStatus == 0 else { throw UpdateFailure("Проверка или распаковка приложения не удалась.") }
}

func verifyReleaseSigner(_ app: URL) throws {
    // Match the exact signing certificate, without relying on system trust settings.
    let requirement = #"identifier "local.dennes544.FirstClick" and certificate leaf = H"1DA4EFE7F10D91D6FA8CA5CB47F8E92E149A515A""#
    do {
        try checkedTool("/usr/bin/codesign", ["--verify", "--strict", "-R=" + requirement, app.path])
    } catch {
        throw UpdateFailure("Подпись обновления не совпадает с сертификатом FirstClick. Установка отменена.")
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
        throw UpdateFailure("Неверная структура архива.")
    }
    for case let file as URL in items {
        if try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == true {
            throw UpdateFailure("В архиве обнаружена символическая ссылка.")
        }
    }
    try checkedTool("/usr/bin/codesign",["--verify","--deep","--strict",app.path])
    try checkSigner(app)
    guard let b = Bundle(url:app), b.bundleIdentifier == "local.dennes544.FirstClick",
          b.infoDictionary?["CFBundleShortVersionString"] as? String == version,
          b.infoDictionary?["CFBundleExecutable"] as? String == "FirstClick" else {
        throw UpdateFailure("Версия или идентификатор приложения не совпадают.")
    }
    return app
}

@MainActor final class Updater {
    static let shared = Updater()
    private var running = false
    private let fm = FileManager.default
    @discardableResult private func alert(_ title:String, _ text:String, accept:String? = nil) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle:accept ?? "OK")
        if accept != nil { a.addButton(withTitle:"Отмена") }
        NSApp.activate()
        return a.runModal() == .alertFirstButtonReturn
    }

    func check() {
        guard !running else { return }
        running = true
        Task {
            defer { running = false }
            do { try await run() }
            catch {
                if alert("Обновление не завершено",error.localizedDescription,accept:"Открыть релизы") {
                    NSWorkspace.shared.open(URL(string:"https://github.com/dennes544/FirstClick/releases")!)
                }
            }
        }
    }

    private func run() async throws {
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url:UpdatePackage.endpoint,timeoutInterval:20)
        req.setValue("FirstClick-macOS",forHTTPHeaderField:"User-Agent")
        let (json,response) = try await session.data(for:req)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 {alert("Релиз не найден","На GitHub пока нет доступного стабильного выпуска.");return}
        guard status == 200 else {throw UpdateFailure("GitHub вернул ошибку HTTP \(status ?? 0).")}
        let package = try JSONDecoder().decode(UpdatePackage.self,from:json)
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard try package.newer(than:current) else {alert("Новых версий нет","Установлена версия \(current).");return}
        let asset = try package.asset()
        guard let url = URL(string:asset.browser_download_url),
              alert("Обновить FirstClick до \(package.version)?",
                    "Версия \(current) будет заменена, затем приложение перезапустится. Архив проверяется по SHA-256 GitHub. Проверяется сертификат FirstClick. Нотариального заверения Apple нет. Может потребоваться повторный доступ к управлению Mac.",
                    accept:"Скачать и установить") else {return}
        let live = Bundle.main.bundleURL
        let parent = live.deletingLastPathComponent()
        guard live.lastPathComponent == "FirstClick.app", fm.isWritableFile(atPath:parent.path),
              !live.path.contains("/AppTranslocation/") else {throw UpdateFailure("Переместите FirstClick в доступную для записи папку «Программы».")}
        let (data,reply) = try await session.data(from:url)
        guard (reply as? HTTPURLResponse)?.statusCode == 200, reply.url?.scheme == "https" else {
            throw UpdateFailure("Не удалось скачать архив.")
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
            catch { throw UpdateFailure("Не удалось восстановить приложение. Копия сохранена в \(old.path)") }
            throw UpdateFailure("Новая версия не запустилась. Восстановлена предыдущая версия.")
        }
        try? fm.removeItem(at:old)
        NSApp.terminate(nil)
    }
}
