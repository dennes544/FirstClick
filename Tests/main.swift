import Foundation
let fm = FileManager.default
let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at:dir,withIntermediateDirectories:true)
defer {try? fm.removeItem(at:dir)}
let data = try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
let version = CommandLine.arguments[2]
let staged: URL
if CommandLine.arguments.contains("--release") {
    staged = try unpackUpdate(data,version:version,directory:dir)
} else {
    staged = try unpackUpdate(data,version:version,directory:dir,checkSigner: { app in
        precondition((try? verifyReleaseSigner(app)) == nil, "Ad hoc build accepted")
    })
}
let installed=dir.appendingPathComponent("Installed.app")
try fm.createDirectory(at:installed,withIntermediateDirectories:true)
let marker=installed.appendingPathComponent("old")
try Data().write(to:marker)
let backup=dir.appendingPathComponent("backup")
_ = try fm.replaceItemAt(installed,withItemAt:staged,backupItemName:"backup",options:[.withoutDeletingBackupItem,.usingNewMetadataOnly])
try checkedTool("/usr/bin/codesign",["--verify","--strict",installed.path])
precondition(fm.fileExists(atPath:backup.appendingPathComponent("old").path))
_ = try fm.replaceItemAt(installed,withItemAt:backup,options:.usingNewMetadataOnly)
precondition(fm.fileExists(atPath:marker.path))
print("Archive, replacement and rollback OK")
