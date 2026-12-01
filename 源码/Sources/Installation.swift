import AppKit

// Names may change. The installed bundle ID, storage domain and update key do not.
enum Installation {
  static let id = "cn.shengru.dictation"
  static let fm = FileManager.default
  static var directories:[URL] { [URL(fileURLWithPath:"/Applications",isDirectory:true),fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications",isDirectory:true)] }
  // The directory survives ordinary launches and moves but is replaced by a reinstall.
  // This identifies installed files only; it neither stores nor implies system consent.
  static func instanceKey(at url:URL) -> String? {
    var info=stat()
    guard stat(url.resolvingSymlinksInPath().path,&info)==0 else {return nil}
    return "\(info.st_ino):\(info.st_birthtimespec.tv_sec):\(info.st_birthtimespec.tv_nsec)"
  }
  @MainActor static private(set) var installedURL:URL?
  @MainActor private static var launchInstance:String?
  private static func sameLocation(_ a:URL, _ b:URL)->Bool {
    a.standardizedFileURL.resolvingSymlinksInPath().path == b.standardizedFileURL.resolvingSymlinksInPath().path
  }

  // A translocated launch is a read-only filesystem view. Ask the kernel what it
  // mounted; a similarly named file, a bundle ID, or a launch argument is not proof.
  static func installedHost(for running:URL, in locations:[URL] = directories, identifier:String = id) -> URL? {
    let run=running.standardizedFileURL.resolvingSymlinksInPath()
    func eligible(_ u:URL)->Bool {
      u.pathExtension == "app" && locations.contains { sameLocation($0,u.deletingLastPathComponent()) }
        && (try? u.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false
        && Bundle(url:u)?.bundleIdentifier==identifier
    }
    if eligible(run) {return run}
    var fs=statfs()
    guard statfs(run.path,&fs)==0, fs.f_flags & UInt32(MNT_RDONLY) != 0,
          withUnsafeBytes(of:&fs.f_fstypename,{String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)})=="nullfs",
          run.pathComponents.contains("AppTranslocation") else {return nil}
    let path=withUnsafeBytes(of:&fs.f_mntfromname){String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)}
    guard path.hasPrefix("/") else {return nil}
    let original=URL(fileURLWithPath:path,isDirectory:true).standardizedFileURL
    guard eligible(original), let key=instanceKey(at:run), instanceKey(at:original)==key,
          let a=Bundle(url:run)?.executableURL, let b=Bundle(url:original)?.executableURL,
          let executableKey=instanceKey(at:a),instanceKey(at:b)==executableKey else {return nil}
    return original
  }

  @MainActor static func updateBundle() -> Bundle? {
    guard let chosen=installedURL, let current=installedHost(for:Bundle.main.bundleURL),sameLocation(chosen,current),
          let launchInstance, instanceKey(at:current)==launchInstance,
          (try? current.resourceValues(forKeys:[.volumeIsReadOnlyKey]).volumeIsReadOnly)==false else {return nil}
    return Bundle(url:current)
  }

  // Called only for the app's own confirmed quit. System Settings performs its own
  // relaunch; never race it with another helper or reopen by bundle identifier.
  @MainActor static func reopenAfterExit() throws {
    guard let target=updateBundle()?.bundleURL else {
      throw VoiceFault.message("安装位置已改变，请从“应用程序”重新打开如流。")
    }
    let task=Process(); task.executableURL=URL(fileURLWithPath:"/bin/sh")
    // Wait for this PID to actually exit (not a guessed launch delay). Arguments are
    // passed separately; no path is interpreted as shell code. Do not force a new instance.
    task.arguments=["-c", """
      n=0
      while kill -0 "$1" 2>/dev/null; do
        [ "$n" -lt 200 ] || exit 1
        /bin/sleep 0.1; n=$((n+1))
      done
      exec /usr/bin/open "$2"
      """, "reopen", String(getpid()), target.path]
    task.standardInput=FileHandle.nullDevice; task.standardOutput=FileHandle.nullDevice; task.standardError=FileHandle.nullDevice
    try task.run()
  }

  // Finder installs the bundle. A launch never copies or reopens it, including when
  // Gatekeeper runs an installed app from its temporary read-only location.
  // Only operations that change the installation need a verified writable host.
  @MainActor static func noteLaunch(at source:URL) {
    installedURL=installedHost(for:source)
    launchInstance=installedURL.flatMap(instanceKey(at:))
  }

  // Only the recent shelf belongs to this operation. A pinned tile and other Dock preferences are user choices.
  static func ownRecent(_ tile:[String:Any], at bundle:URL)->Bool {
    guard let data=tile["tile-data"] as? [String:Any] else {return false}
    if let identifier=data["bundle-identifier"] as? String, !identifier.isEmpty {return identifier == id}
    guard let file=data["file-data"] as? [String:Any],let raw=file["_CFURLString"] as? String,
          let url=URL(string:raw),url.isFileURL else {return false}
    return url.standardizedFileURL.path == bundle.standardizedFileURL.path
  }
  static func clearDockRecent(at bundle:URL) {
    let dock="com.apple.dock" as CFString, key="recent-apps" as CFString
    CFPreferencesAppSynchronize(dock)
    guard let items=CFPreferencesCopyAppValue(key,dock) as? [[String:Any]] else {return}
    let remaining=items.filter { !ownRecent($0,at:bundle) }
    guard remaining.count != items.count else {return}
    CFPreferencesSetAppValue(key,remaining as CFArray,dock)
    // The running Dock caches recent tiles even after synchronizing its domain. Refresh only
    // this login session, and only when this uninstall actually removed a recent tile.
    if CFPreferencesAppSynchronize(dock), let current=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dock").first,
       current.bundleURL?.path == "/System/Library/CoreServices/Dock.app" { _ = current.terminate() }
  }
  static func eraseData(library:URL,home:URL,domain:String,defaults:UserDefaults) throws {
    let libraryDir=home.appendingPathComponent("Library",isDirectory:true)
    let paths=[library]+["Caches/\(domain)","HTTPStorages/\(domain)","HTTPStorages/\(domain).binarycookies","WebKit/\(domain)","Saved Application State/\(domain).savedState"].map {libraryDir.appendingPathComponent($0)}
    for u in paths where fm.fileExists(atPath:u.path) { try fm.removeItem(at:u) }
    defaults.removePersistentDomain(forName:domain);defaults.synchronize()
  }
}
