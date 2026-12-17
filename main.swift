import UserNotifications
import Cocoa
import SwiftUI
import ApplicationServices

func eligible(_ flags: CGEventFlags, _ count: Int64) -> Bool {
    count == 1 && flags.intersection([.maskCommand,.maskAlternate,.maskControl,.maskShift,.maskSecondaryFn]).isEmpty
}
func excelGrid(_ bundle:String?, _ role:String) -> Bool {
    bundle == "com.microsoft.Excel" && ["AXLayoutArea","AXCell","AXTable","AXGrid","AXLayoutItem","AXGroup","AXUnknown","AXScrollArea","AXRow"].contains(role)
}
if CommandLine.arguments.contains("--test") {
    precondition(eligible([],1) && eligible(.maskAlphaShift,1))
    precondition(!eligible(.maskCommand,1) && !eligible(.maskShift,1) && !eligible([],2))
    precondition(excelGrid("com.microsoft.Excel","AXLayoutArea"))
    precondition(!excelGrid("com.microsoft.Word","AXLayoutArea") && !excelGrid("com.microsoft.Excel","AXButton"))
    let suite = "FirstClickTests." + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    store.set(["test.editor": "Editor", Options.excelID: "Excel"], forKey: "Excluded")
    store.set(45.0, forKey: "DelayMS")
    let options = Options(store: store)
    precondition(options.profiles["test.editor"]?.enabled == false)
    precondition(options.profiles[Options.excelID]?.delay == 45)
    precondition(options.profiles[Options.excelID]?.enabled == false)
    options.profiles["test.editor"] = Profile(name: "Editor", delay: 20)
    options.showIcon = false
    options.automatic = true
    let saved = Options(store: store)
    precondition(saved.profiles["test.editor"] == Profile(name: "Editor", delay: 20))
    precondition(!saved.showIcon && saved.automatic)
    store.removePersistentDomain(forName: suite)
    precondition(prefersRussian(["ru-RU", "en-US"]) && !prefersRussian(["en-GB","ru"]))
    let now = Date()
    precondition(Updater.due(last: nil, now: now))
    precondition(!Updater.due(last: now.addingTimeInterval(-86399), now: now))
    precondition(Updater.due(last: now.addingTimeInterval(-86400), now: now))
    print("Profiles, migration, languages and update schedule OK")
    UpdatePackage.test()
    print("Filters OK")
    exit(0)
}

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var v:CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,key as CFString,&v) == .success else {return nil}
    return v
}

// Some Excel grids expose an orphan AXUnknown with no AXWindow or AXParent.
// Match the visible window by ID even when two workbooks have identical frames.
private typealias WindowLookup = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
private let lookupWindow: WindowLookup? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(symbol, to: WindowLookup.self)
}()

func excelWindow(at point: CGPoint, pid: pid_t, target: AXUIElement) -> AXUIElement? {
    guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String:Any]],
          let top = windows.first(where: { entry in
              guard entry[kCGWindowOwnerPID as String] as? Int32 == pid,
                    let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                    let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
              return rect.contains(point)
          }),
          top[kCGWindowLayer as String] as? Int == 0,
          let number = top[kCGWindowNumber as String] as? CGWindowID,
          let candidates = attribute(target, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
    if let lookupWindow {
        for candidate in candidates {
            var id: CGWindowID = 0
            if lookupWindow(candidate, &id) == .success && id == number { return candidate }
        }
    }
    // Without a window ID, only accept one unambiguous match.
    guard let bounds = top[kCGWindowBounds as String] as? NSDictionary,
          let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
    let matches = candidates.filter { win in
        var position = CGPoint.zero
        var size = CGSize.zero
        guard let p = attribute(win,kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = attribute(win,kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue,.cgPoint,&position),
              AXValueGetValue(s as! AXValue,.cgSize,&size) else { return false }
        return CGRect(origin:position,size:size) == rect
    }
    return matches.count == 1 ? matches.first : nil
}

final class Controller: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    let system = AXUIElementCreateSystemWide()
    var tap:CFMachPort?
    var source:CFRunLoopSource?
    var enabled = true
    var trusted = false
    var clicks = 0
    var excelCount = 0
    var failures = 0
    var panel:NSWindow?
    @objc func settings() {
        if panel == nil {
            let w=NSWindow(contentViewController:NSHostingController(rootView:SettingsView()))
            w.title = L("Настройки FirstClick", "FirstClick Settings")
            w.styleMask=[.titled,.closable,.miniaturizable]
            w.isReleasedWhenClosed=false
            w.center()
            panel=w
        }
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {settings();return true}
    let stats = NSMenuItem()
    let toggle = NSMenuItem(title:L("Включить", "Enable"),action:#selector(pause),keyEquivalent:"")
    let permission = NSMenuItem(title:L("Открыть универсальный доступ…", "Open Accessibility…"),action:#selector(access),keyEquivalent:"")
    func applicationDidFinishLaunching(_ notification:Notification) {
        AXUIElementSetMessagingTimeout(system,0.025)
        let menu = NSMenu()
        let check=NSMenuItem(title:L("Проверить обновления…", "Check for Updates…"),action:#selector(checkUpdates),keyEquivalent:"")
        let prefs=NSMenuItem(title:L("Настройки…", "Settings…"),action:#selector(settings),keyEquivalent:",")
        for row in [stats,prefs,check,toggle,permission] { row.target=self; menu.addItem(row) }
        menu.addItem(.separator())
        menu.addItem(withTitle:L("Завершить FirstClick", "Quit FirstClick"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        item.menu=menu
        if CommandLine.arguments.contains("--preview") {settings();return}
        item.isVisible = Options.shared.showIcon
        if !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            settings()
        }
        update()
        UNUserNotificationCenter.current().delegate = Updater.shared
        Updater.shared.checkIfDue()
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in Updater.shared.checkIfDue() }
        }
        Timer.scheduledTimer(withTimeInterval:2,repeats:true){ [weak self] _ in self?.update() }
    }
    @objc func access() {
        if !AXIsProcessTrusted() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @MainActor @objc func checkUpdates() { Updater.shared.check() }
    @objc func pause() { enabled.toggle(); update() }
    var statusText: String {
        if !trusted { return L("Нужен универсальный доступ", "Accessibility access required") }
        if !enabled { return L("Пауза", "Paused") }
        return tap != nil ? L("Работает", "Active") : L("Нет доступа к событиям", "Event access unavailable")
    }
    func update() {
        trusted=AXIsProcessTrusted()
        if trusted && enabled && tap == nil {
            tap=CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,
                eventsOfInterest:1 << CGEventType.leftMouseDown.rawValue, callback:{ _,type,event,ptr in
                    let app=Unmanaged<Controller>.fromOpaque(ptr!).takeUnretainedValue()
                    if type == .leftMouseDown && app.enabled {app.prepare(event)}
                    // Always forward the physical event. Never synthesize or replay clicks.
                    return Unmanaged.passUnretained(event)
                },userInfo:Unmanaged.passUnretained(self).toOpaque())
            if let tap {
                source=CFMachPortCreateRunLoopSource(nil,tap,0)
                CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)
            }
        }
        let active=enabled && trusted && tap != nil
        if let tap,CGEvent.tapIsEnabled(tap:tap) != active {CGEvent.tapEnable(tap:tap,enable:active)}
        let status = statusText
        stats.title="FirstClick · "+status
        toggle.title=enabled ? L("Приостановить", "Pause") : L("Возобновить", "Resume")
        item.button?.image=NSImage(systemSymbolName:active ? "cursorarrow.click.2" : "cursorarrow.slash",accessibilityDescription:"FirstClick") ?? NSImage(systemSymbolName:"cursorarrow",accessibilityDescription:"FirstClick")
        item.button?.toolTip=stats.title + L(" · Активаций: \(clicks) · Пропущено: \(failures)", " · Activated: \(clicks) · Missed: \(failures)")
    }
    func prepare(_ event:CGEvent) {
        guard eligible(event.flags,event.getIntegerValueField(.mouseEventClickState)),
              !CGEventSource.buttonState(.combinedSessionState,button:.right) else {return}
        let pt=event.location
        var hit:AXUIElement?
        guard AXUIElementCopyElementAtPosition(system,Float(pt.x),Float(pt.y),&hit) == .success, let hit else {return}
        var pid:pid_t=0
        guard AXUIElementGetPid(hit,&pid) == .success, pid != getpid(),
              let app=NSRunningApplication(processIdentifier:pid),app.activationPolicy == .regular else {return}
        let options=Options.shared
        let profile = app.bundleIdentifier.flatMap { options.profiles[$0] }
        if profile?.enabled == false { return }
        let delay = profile?.delay ?? 0
        let excel = options.excel && app.bundleIdentifier == "com.microsoft.Excel"
        let target = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(target,0.025)
        AXUIElementSetMessagingTimeout(hit,0.025)
        let role = attribute(hit,kAXRoleAttribute) as? String ?? "AXUnknown"
        var outcome = "skip"
        defer {
            if excel {
                UserDefaults.standard.set(outcome+" "+role, forKey:"ExcelLastResult")
                UserDefaults.standard.set(excelCount,forKey:"ExcelPrepared")
            }
        }
        var raw: CFTypeRef? = role == kAXWindowRole ? hit : attribute(hit,kAXWindowAttribute)
        if raw == nil && excel && excelGrid(app.bundleIdentifier,role) {
            raw = excelWindow(at: pt, pid: pid, target: target)
        }
        guard let raw, CFGetTypeID(raw)==AXUIElementGetTypeID() else {outcome="noWindow";return}
        let win=raw as! AXUIElement
        AXUIElementSetMessagingTimeout(win,0.025)
        let front=attribute(target,kAXFocusedWindowAttribute)
        let active = (attribute(target,kAXFrontmostAttribute) as? Bool) ?? app.isActive
        if active && (front.map{CFEqual($0,win)} ?? true) {outcome="alreadyActive";return}
        guard attribute(win,kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              ![kAXMenuRole,kAXMenuItemRole,kAXSheetRole].contains(role),
              role != kAXWindowRole || excel,
              !["AXCloseButton","AXMinimizeButton","AXZoomButton","AXFullScreenButton"].contains(attribute(hit,kAXSubroleAttribute) as? String ?? "") else{return}
        if let front,CFGetTypeID(front)==AXUIElementGetTypeID() {
            let w=front as! AXUIElement
            AXUIElementSetMessagingTimeout(w,0.025)
            if attribute(w,kAXModalAttribute) as? Bool == true {outcome="modal";return}
        }
        let raised=AXUIElementPerformAction(win,kAXRaiseAction as CFString) == .success
        guard raised || (excel && !active && front.map({CFEqual($0,win)}) == true) else {failures+=1;outcome="raiseFailed";return}
        if !active {AXUIElementSetAttributeValue(target,kAXFrontmostAttribute as CFString,kCFBooleanTrue)}
        if excel || (delay > 0 && app.bundleIdentifier != Options.excelID) {
            // Excel can expose the grid as a layout area, cell or window.
            // AX queries bypass stale NSWorkspace activation notifications inside the tap.
            outcome="focusTimeout"
            let deadline = ProcessInfo.processInfo.systemUptime + 0.075
            repeat {
                if attribute(target,kAXFrontmostAttribute) as? Bool == true,
                   let current=attribute(target,kAXFocusedWindowAttribute), CFEqual(current,win) {
                    if !excel || excelGrid(app.bundleIdentifier,role) || role == kAXWindowRole {
                        usleep(useconds_t(delay * 1000))
                        guard let check=attribute(target,kAXFocusedWindowAttribute), CFEqual(check,win),
                              attribute(target,kAXFrontmostAttribute) as? Bool == true else {outcome="focusChanged";return}
                        // Preserve the single physical down and its window, flags and click count.
                        if CGEventSource.buttonState(.combinedSessionState,button:.left),let now=CGEvent(source:nil) {
                            event.timestamp=now.timestamp
                        }
                    }
                    if excel { excelCount += 1 }
                    outcome="ready"
                    break
                }
                usleep(3000)
            } while ProcessInfo.processInfo.systemUptime < deadline
        }
        if app.isActive {clicks+=1} else {failures+=1}
    }
}
let app=NSApplication.shared
let controller=Controller()
app.delegate=controller
app.run()
