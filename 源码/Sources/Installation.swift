import AppKit
import CoreServices
import Security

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
  static func register(_ url:URL) { LSRegisterURL(url as CFURL,true) }
  @MainActor static private(set) var installedURL:URL?
  @MainActor private static var launchInstance:String?
  @MainActor static private(set) var handingOff=false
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

  @MainActor static func prepare(_ source:URL, in locations:[URL] = directories, identifier:String = id)->Bool {
    if let actual=installedHost(for:source,in:locations,identifier:identifier) {
      installedURL=actual;launchInstance=instanceKey(at:actual);register(actual)
      // Gatekeeper may launch an app through AppTranslocation even after the bundle
      // has been copied into Applications. Never let that read-only process own the
      // updater or the Accessibility identity: hand off to the exact bundle on disk.
      if !sameLocation(source,actual) {
        openInstalled(actual)
        return false
      }
      return true
    }
    let originals=locations.flatMap { dir in
      ((try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? [])
        .filter { $0.pathExtension == "app" && (try? $0.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true && Bundle(url:$0)?.bundleIdentifier == identifier }
        .sorted { a,b in
          if a.lastPathComponent == "如流.app" {return b.lastPathComponent != "如流.app"}
          if b.lastPathComponent == "如流.app" {return false}
          return a.lastPathComponent < b.lastPathComponent
        }
    }
    let a=NSAlert()
    if let existing=originals.first {
      let build:(URL)->Int? = { url in (Bundle(url:url)?.object(forInfoDictionaryKey:"CFBundleVersion") as? String).flatMap(Int.init) }
      if let incoming=build(source), let old=build(existing), incoming>old {
        a.messageText="安装新版如流？";a.informativeText="旧版将退出。听写记录、词库和设置都会保留。"
        a.addButton(withTitle:"更新并打开");a.addButton(withTitle:"取消");NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn { replaceInstalled(source, at:existing) }
        return false
      }
      a.messageText="如流已安装";a.addButton(withTitle:"打开如流");a.addButton(withTitle:"取消")
      NSApp.activate();if a.runModal() == .alertFirstButtonReturn { openInstalled(existing) };return false
    }
    a.messageText="安装如流"; a.informativeText="将如流放入“应用程序”，安装后自动打开。"
    a.addButton(withTitle:"安装并打开");a.addButton(withTitle:"取消");NSApp.activate();guard a.runModal() == .alertFirstButtonReturn else {return false}
    do {
      guard let dir=locations.first(where:{fm.isWritableFile(atPath:$0.path)}) ?? locations.last else {return false}
      try fm.createDirectory(at:dir,withIntermediateDirectories:true)
      let dest=dir.appendingPathComponent("如流.app"), stage=dir.appendingPathComponent(".phraseflow-\(UUID().uuidString)",isDirectory:true)
      try fm.createDirectory(at:stage,withIntermediateDirectories:false);defer{try? fm.removeItem(at:stage)}
      let copy=stage.appendingPathComponent("如流.app");try fm.copyItem(at:source,to:copy)
      try fm.moveItem(at:copy,to:dest);openInstalled(dest);return false
    } catch { NSAlert(error:error).runModal();return false }
  }

  // A signed installation must keep its signer. Ad-hoc preview builds can only be
  // replaced here through the user's explicit DMG install action, never silently.
  static func verifyReplacement(_ candidate:URL, previous:URL) throws {
    var old:SecStaticCode?, next:SecStaticCode?, info:CFDictionary?
    let empty=SecCSFlags(), full=SecCSFlags(rawValue:kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
    guard let from=Bundle(url:previous),let to=Bundle(url:candidate),
          from.bundleIdentifier==id,to.bundleIdentifier==id,
          let a=Int(from.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""),
          let b=Int(to.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""),b>a,
          let key=from.object(forInfoDictionaryKey:"SUPublicEDKey") as? String,!key.isEmpty,
          key==to.object(forInfoDictionaryKey:"SUPublicEDKey") as? String,
          SecStaticCodeCreateWithPath(previous as CFURL,empty,&old)==errSecSuccess,let old,
          SecStaticCodeCreateWithPath(candidate as CFURL,empty,&next)==errSecSuccess,let next,
          SecCodeCopySigningInformation(old,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==errSecSuccess,
          let flags=(info as? [String:Any])?[kSecCodeInfoFlags as String] as? NSNumber else {
      throw VoiceFault.message("安装包与当前如流不匹配，已保留原版。")
    }
    var requirement:SecRequirement?
    if flags.uint32Value & SecCodeSignatureFlags.adhoc.rawValue == 0 {
      guard SecCodeCopyDesignatedRequirement(old,empty,&requirement)==errSecSuccess, requirement != nil else {
        throw VoiceFault.message("无法核对原版的签名，未替换应用。")
      }
    }
    guard SecStaticCodeCheckValidity(next,full,requirement)==errSecSuccess else {
      throw VoiceFault.message("安装包未通过校验，已保留原版。")
    }
  }
  static func swapPrepared(_ copy:URL, at existing:URL, expected:String) throws {
    guard instanceKey(at:existing)==expected, (try? existing.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false,
          renamex_np(copy.path,existing.path,UInt32(RENAME_SWAP))==0 else {
      throw VoiceFault.message("未能替换原版。如流和听写记录未改动。")
    }
  }
  @MainActor private static func replaceInstalled(_ source:URL, at existing:URL) {
    guard let expected=instanceKey(at:existing) else {return}
    handingOff=true
    let progress=NSPanel(contentRect:NSRect(x:0,y:0,width:260,height:72),styleMask:[.titled],backing:.buffered,defer:false)
    progress.title="更新如流"
    let spinner=NSProgressIndicator(frame:NSRect(x:20,y:24,width:22,height:22))
    spinner.style = .spinning; spinner.startAnimation(nil)
    let status=NSTextField(labelWithString:"正在校验安装包…");status.frame=NSRect(x:54,y:23,width:190,height:25)
    progress.contentView?.addSubview(spinner);progress.contentView?.addSubview(status);progress.center();progress.orderFrontRegardless()
    Task { @MainActor in
      let stage=existing.deletingLastPathComponent().appendingPathComponent(".phraseflow-"+UUID().uuidString)
      let copy=stage.appendingPathComponent("如流.app")
      do {
        try fm.createDirectory(at:stage,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:stage)}
        try await Task.detached {
          try fm.copyItem(at:source,to:copy);try verifyReplacement(copy,previous:existing)
        }.value
        func running()->[NSRunningApplication] {
          NSRunningApplication.runningApplications(withBundleIdentifier:id).filter {
            $0.processIdentifier != getpid() && $0.bundleURL.flatMap{installedHost(for:$0)}.map{sameLocation($0,existing)}==true
          }
        }
        status.stringValue="正在等待旧版退出…"
        for app in running() { _=app.terminate() } // Regular quit respects unsaved drafts.
        let deadline=ContinuousClock.now.advanced(by:.seconds(20))
        while !running().isEmpty && .now < deadline {try await Task.sleep(for:.milliseconds(120))}
        guard running().isEmpty else {throw VoiceFault.message("旧版仍在运行。请先完成听写或审阅，再更新。")}
        try swapPrepared(copy,at:existing,expected:expected)
        progress.orderOut(nil); openInstalled(existing)
      } catch {
        progress.orderOut(nil);NSApp.activate();NSAlert(error:error).runModal();NSApp.terminate(nil)
      }
    }
  }

  @MainActor private static func openInstalled(_ target:URL) {
    register(target)
    // Reopen this exact installation if running, never substitute the installer on the disk image.
    let config=NSWorkspace.OpenConfiguration();config.activates=true;config.allowsRunningApplicationSubstitution=false
    let alreadyRunning=NSRunningApplication.runningApplications(withBundleIdentifier:id).contains { app in
      app.processIdentifier != getpid() && app.bundleURL.flatMap {installedHost(for:$0)}.map {sameLocation($0,target)}==true
    }
    config.createsNewApplicationInstance = !alreadyRunning
    handingOff=true
    // Keep the installer in the foreground until the installed copy can take over its window focus.
    if let id=Bundle(url:target)?.bundleIdentifier { NSApp.yieldActivation(toApplicationWithBundleIdentifier:id) }
    NSWorkspace.shared.openApplication(at:target,configuration:config) { app,error in Task { @MainActor in
      defer { NSApp.terminate(nil) }
      if let error {
        let a=NSAlert();a.messageText="如流已安装，未能打开";a.informativeText=error.localizedDescription
        a.addButton(withTitle:"在访达中显示");a.addButton(withTitle:"完成");NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn {NSWorkspace.shared.activateFileViewerSelecting([target])}
        return
      }
      guard let app else {return}
      // Launch Services can return before the destination has a window. Yield the foreground once, when ready.
      let deadline=ContinuousClock.now.advanced(by:.seconds(10))
      while !app.isFinishedLaunching && !app.isTerminated && .now < deadline {try? await Task.sleep(for:.milliseconds(80))}
      guard app.isFinishedLaunching, !app.isTerminated, !app.isActive else {return}
      NSApp.yieldActivation(to:app);app.unhide();_=app.activate(options:[.activateAllWindows])
      let transfer=ContinuousClock.now.advanced(by:.seconds(1))
      while !app.isActive && !app.isTerminated && .now < transfer {try? await Task.sleep(for:.milliseconds(40))}
    } }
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
