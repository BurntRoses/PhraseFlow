import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
  private var statusItem: NSStatusItem!, desk: Desk!, capsule: CapsuleController!,
    window: NSWindow?, refreshTimer: Timer?, watches: [NSObjectProtocol] = []
  private let menu = NSMenu()
  private var welcome: NSWindow?
  private var finishingForQuit = false, removingApp = false, showHighlights = false
  private var releaseWindow:NSWindow?
  private var permissionQuit = false
  func applicationDidFinishLaunching(_ notification: Notification) {
    Installation.noteLaunch(at:Bundle.main.bundleURL)
    do {
      let library = try Library(root: Library.home)
      guard let res = Bundle.main.resourceURL else { throw VoiceFault.message("找不到应用资源。") }
      desk = Desk(library, model: res.appendingPathComponent("Speech"))
    } catch {
      let alert = NSAlert()
      alert.messageText = "无法打开如流"
      alert.informativeText = error.localizedDescription
      alert.runModal()
      NSApp.terminate(nil)
      return
    }
    installMenu()
    capsule = CapsuleController(desk)
    desk.onChange = { [weak self] in self?.capsule.sync() }
    desk.onMenu = { [weak self] in self?.statusIcon() }
    desk.openPage = { [weak self] p in self?.open(p) }
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    desk.guideVisible = { [weak self] in self?.welcome?.isVisible == true }
    desk.openGuide = { [weak self] in self?.onboard() }
    desk.reopenForPermissions = { [weak self] page in self?.reopenForPermissions(page) }
    desk.uninstall = { [weak self] in self?.removeInstallation() }
    menu.autoenablesItems = false
    menu.delegate = self
    statusItem.menu = menu
    statusItem.button?.toolTip = "如流 · 听写菜单"
    statusItem.button?.setAccessibilityIdentifier("PhraseFlowStatusItem")
    statusIcon()
    desk.start()
    let nc = NSWorkspace.shared.notificationCenter
    for n in [
      NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
      NSWorkspace.screensDidSleepNotification,
    ] {
      watches.append(
        nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated {self?.desk.interruptCapture()}
        })
    }
    watches.append(
      nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
        [weak self] _ in
        MainActor.assumeIsolated {self?.desk.reconnectKeyboard()}
      })
    refreshTimer = Timer.scheduledTimer(withTimeInterval:2, repeats:true) { [weak self] _ in
      MainActor.assumeIsolated {
      guard let self else { return }; self.desk.refresh(); self.presentReleaseIfNeeded()
      }
    }
    let firstUse = !desk.options.welcomed
    desk.prepareUpdatePermissions(firstUse:firstUse)
    desk.updates.noteInstallation(Installation.installedURL.flatMap(Installation.instanceKey(at:)),firstUse:firstUse,missingPermissions:!desk.missingPermissions.isEmpty)
    showHighlights=desk.updates.needsHighlights(firstUse:firstUse)
    if let visit=PermissionVisit.take() {
      desk.resumePermissions(visit)
      if firstUse || visit.page == .guide { onboard(resumePermissions:true) }
      else { desk.settingsSection = .privacy; open(.settings) }
      if let access=visit.askOnReturn {
        DispatchQueue.main.async { [weak self] in
          guard let d=self?.desk else {return}; d.refresh()
          d.perform(d.permissionStep(access),for:access,from:visit.page)
        }
      }
    } else if firstUse {
      // Present after Launch Services has handed activation to the installed copy. Reopen may have already done so.
      DispatchQueue.main.async { [weak self] in
        guard let self, self.welcome == nil, !self.desk.options.welcomed else { return }
        self.onboard()
      }
    } else if showHighlights { open(.dictate) }
    else { openPendingPermissions() }
    desk.updates.check(quiet:true)
  }
  private func installMenu() {
    let main=NSMenu(); let appItem=NSMenuItem(); main.addItem(appItem); let a=NSMenu(); appItem.submenu=a
    let pref=a.addItem(withTitle:"设置…",action:#selector(settings),keyEquivalent:","); pref.target=self
    a.addItem(.separator()); a.addItem(withTitle:"隐藏如流",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h"); a.addItem(withTitle:"退出如流",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
    let editItem=NSMenuItem(); main.addItem(editItem); let e=NSMenu(title:"编辑"); editItem.submenu=e
    for (label,selector,key) in [("撤销","undo:","z"),("重做","redo:","Z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] { e.addItem(withTitle:label,action:Selector(selector),keyEquivalent:key) }
    let win=NSMenuItem(); main.addItem(win); let w=NSMenu(title:"窗口"); win.submenu=w
    w.addItem(withTitle:"打开听写",action:#selector(home),keyEquivalent:"").target=self
    w.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m"); w.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w"); NSApp.windowsMenu=w; NSApp.mainMenu=main
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { false }
  func applicationDidBecomeActive(_ notification: Notification) { desk?.returnedToApp() }
  private func statusIcon() {
    let listening = desk?.phase == .listen
    guard let button = statusItem?.button else { return }
    button.image = listening ? BrandArtwork.menuRecording : BrandArtwork.menuIdle
    button.contentTintColor = listening ? .systemGreen : nil
    button.setAccessibilityLabel(listening ? "如流，正在听写" : "如流")
  }
  private func add(
    _ title: String, _ action: Selector?, _ symbol: String? = nil, _ key: String = ""
  ) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
    i.target = self
    if let n = symbol { i.image = NSImage(systemSymbolName: n, accessibilityDescription: nil) }
    menu.addItem(i)
    return i
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    desk.refresh()
    menu.removeAllItems()
    let listening = desk.phase == .listen
    let toggle = add(
      listening ? "结束听写" : "开始持续听写", #selector(toggle), listening ? "stop.fill" : "mic")
    toggle.isEnabled = desk.ready && desk.phase != .finish
    if listening { _ = add("取消本次听写", #selector(cancel), "xmark") }
    menu.addItem(.separator())
    _ = add("打开听写", #selector(home), "waveform")
    let copy=add("复制上次听写",#selector(copyLast),"doc.on.doc");copy.isEnabled = !desk.last.isEmpty && !desk.recordingBusy && !desk.editing && !desk.awaitingReview && !desk.confirming
    if desk.canReopenChoices { _ = add("上次听写的修改建议", #selector(showChoices), "text.badge.checkmark") }
    let replay = add(desk.rehearing == nil ? "增强上次听写" : "查看增强识别", #selector(rehear), "waveform.badge.magnifyingglass")
    replay.isEnabled = desk.rehearing != nil || (desk.latestReplayID != nil && !desk.recordingBusy && !desk.confirming)
    _ = add("历史记录", #selector(history), "clock.arrow.circlepath")
    _ = add("打开词库", #selector(words), "character.book.closed")
    let item = add("整理方式", nil, "text.alignleft")
    let levels = NSMenu()
    for l in EditLevel.allCases {
      let i = NSMenuItem(title: l.title, action: #selector(mode(_:)), keyEquivalent: "")
      i.target = self
      i.representedObject = l.rawValue
      i.state = desk.options.level == l ? .on : .off
      levels.addItem(i)
    }
    item.submenu = levels
    menu.addItem(.separator())
    if desk.updates.hasBadge { _ = add("有新版本…",#selector(updatesPage),"bell.badge") }
    _ = add("设置…", #selector(settings), "gearshape", ",")
    menu.addItem(.separator())
    _ = add("退出如流", #selector(quit), nil, "q")
  }
  @objc func toggle() { desk.toggle() }
  @objc func cancel() { desk.end(cancel: true) }
  @objc func home() { open(.dictate) }
  @objc func rehear() {
    if let r=desk.rehearing { if r.inCapsule { capsule.sync() } else { open(r.origin) } }
    else { desk.rehear(inCapsule:true) }
  }
  @objc func showChoices(){desk.showLastChoices()}
  @objc func copyLast() { if !desk.recordingBusy && !desk.editing && !desk.awaitingReview { _=desk.copyCurrent() } }
  @objc func history() { open(.history) }
  @objc func words() { open(.terms) }
  @objc func updatesPage() { desk.settingsSection = .about; open(.settings) }
  @objc func settings() { open(.settings) }
  @objc func mode(_ i: NSMenuItem) {
    if let s = i.representedObject as? String, let l = EditLevel(rawValue: s) {
      desk.options.level = l
    }
  }
  @objc func quit() { NSApp.terminate(nil) }
  // Called for an explicit open or reopen, never for the non-activating speech panel.
  static func present(_ window: NSWindow) {
    if NSApp.isHidden { NSApp.unhide(nil) }
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }
  func open(_ page: Page) {
    if let welcome, welcome.isVisible { Self.present(welcome); return }
    guard desk.options.welcomed else { onboard(); return }
    desk.page = page
    if page == .dictate, desk.panelEditing { desk.editLast(open:false) }
    if page == .dictate && desk.rehearing == nil && desk.awaitingReview && !desk.editing { desk.editLast(open: false) }
    desk.refresh()
    if window == nil {
      let w = NSWindow(
        contentRect: NSRect(origin: .zero, size: Layout.window),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      w.title = "如流"
      w.titleVisibility = .hidden
      w.titlebarAppearsTransparent = true
      w.isReleasedWhenClosed = false
      w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
      w.contentMinSize = Layout.minimum
      let root = NSHostingView(
        rootView: WorkspaceView(d: desk).ignoresSafeArea(.container, edges: .top))
      root.sizingOptions = []
      w.contentView = root
      w.setFrameAutosaveName("VoiceWorkspace")
      if !w.setFrameUsingName("VoiceWorkspace") { w.center() }
      w.delegate = self
      window = w
    }
    if let window { Self.present(window) }
  }
  private func onboard(resumePermissions: Bool = false) {
    if let welcome, welcome.isVisible { Self.present(welcome); return }
    let w = NSWindow(
      contentRect: NSRect(origin: .zero, size: WelcomeView.size), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    w.title = "如流使用引导"
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent = true
    w.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
    w.isReleasedWhenClosed = false
    let v = WelcomeView(d: desk, resumePermissions: resumePermissions) { [weak self] in
      guard let s = self else { return }
      s.desk.options.welcomed = true
      s.welcome?.orderOut(nil)
      s.welcome = nil
      s.open(.dictate)
    }
    let root = NSHostingView(rootView: v)
    root.sizingOptions = []
    w.contentView = root
    w.setContentSize(WelcomeView.size)
    w.center()
    w.delegate=self
    welcome = w
    Self.present(w)
  }
  private func presentReleaseIfNeeded() {
    guard let w=window, NSApp.isActive,w.isKeyWindow,w.isVisible,w.attachedSheet == nil,releaseWindow == nil,
          welcome?.isVisible != true,desk.options.welcomed,desk.allowsUpdateRestart,desk.phase == .idle else {return}
    let updates=desk.updates, page:ReleasePage
    if showHighlights { page = .highlights }
    else if updates.stage == .found, updates.announceOffer, let offer=updates.offer {
      guard desk.permissionVisit == nil else {return}
      guard !(desk.page == .settings && desk.settingsSection == .about) else {updates.announceOffer=false;return}
      page = .offer(offer,updates.installTitle);updates.announceOffer=false
    } else {return}
    let sheet=NSWindow(contentRect:NSRect(x:0,y:0,width:444,height:240),styleMask:[.titled],backing:.buffered,defer:false)
    switch page {case .highlights: sheet.title="新版特性";case .offer:sheet.title="如流更新"}
    sheet.isReleasedWhenClosed=false
    var choice:ReleaseAction?
    let host=NSHostingView(rootView:ReleaseSheet(d:desk,page:page){ [weak w,weak sheet] action in
      guard choice == nil, let w, let sheet, w.attachedSheet === sheet else {return}
      choice=action; w.endSheet(sheet)
    });sheet.contentView=host;sheet.setContentSize(host.fittingSize);releaseWindow=sheet
    w.beginSheet(sheet){ [weak self,weak sheet] _ in
      guard let self else {return};sheet?.orderOut(nil);self.releaseWindow=nil
      // Only hand off after AppKit has detached its own sheet, including an already-staged update.
      DispatchQueue.main.async {
        switch choice {
        case .install: self.updatesPage();updates.install()
        case .ignore: updates.ignore()
        case .reconnect:
          self.showHighlights=false; self.desk.refresh()
          updates.sawHighlights(missingPermissions:!self.desk.missingPermissions.isEmpty)
          self.openPendingPermissions()
          self.desk.reconnectAfterUpdate(from:.settings)
        case .skipReconnect:
          self.showHighlights=false; updates.sawHighlights(missingPermissions:false)
        case .next: self.showHighlights=false; self.desk.refresh();updates.sawHighlights(missingPermissions:!self.desk.missingPermissions.isEmpty);self.openPendingPermissions()
        case .later,nil: break
        }
      }
    }
  }
  // The release note is a sheet; the actual permission controls must not be. A modal
  // sheet can prevent a quit initiated by System Settings from reaching the delegate.
  private func openPendingPermissions() {
    guard desk.updates.needsPermissionReminder else { return }
    desk.updates.finishPermissionReminder()
    if !desk.missingPermissions.isEmpty { desk.settingsSection = .privacy; open(.settings) }
  }
  private func reopenForPermissions(_ page:PermissionPage) {
    guard !permissionQuit,let visit=desk.permissionVisit,visit.page==page else {return}
    guard desk.canQuitForPermissions else { explainBusy(); return }
    visit.save(); permissionQuit=true
    NSApp.terminate(nil)
  }
  private func explainBusy() {
    let alert=NSAlert(); alert.messageText="暂时不能重新打开"; alert.informativeText="请先完成当前听写、审阅或安装。"
    alert.addButton(withTitle:"好"); alert.runModal()
  }
  private func removeInstallation() {
    guard desk.allowsUpdateRestart,!desk.updates.busy else { return }
    let a=NSAlert();a.messageText="卸载如流？";a.informativeText="仅移除应用会保留记录和设置。卸载后，程序坞可能短暂刷新。"
    a.addButton(withTitle:"取消");a.addButton(withTitle:"仅移除应用");a.addButton(withTitle:"连同本机资料删除…")
    let choice=a.runModal(); guard choice == .alertSecondButtonReturn || choice == .alertThirdButtonReturn else {return}
    let erase=choice == .alertThirdButtonReturn
    if erase {
      let b=NSAlert();b.alertStyle = .warning;b.messageText="永久删除本机资料并卸载？";b.informativeText="所有听写文字、录音、自建词库、修改记忆、已装模型和设置都将删除，无法恢复。";b.addButton(withTitle:"取消");b.addButton(withTitle:"删除资料并卸载");guard b.runModal() == .alertSecondButtonReturn else {return}
    }
    guard let bundle=Installation.updateBundle()?.bundleURL else {return}
    do {try FileManager.default.trashItem(at:bundle,resultingItemURL:nil)} catch {NSAlert(error:error).runModal();return}
    removingApp=true;refreshTimer?.invalidate();desk.shutdown()
    NSApp.setActivationPolicy(.accessory)
    if erase { do {try Installation.eraseData(library:desk.lib.root,home:FileManager.default.homeDirectoryForCurrentUser,domain:Installation.id,defaults:.standard)} catch {NSAlert(error:error).runModal()} }
    DispatchQueue.main.async { Installation.clearDockRecent(at:bundle); NSApp.terminate(nil) }
  }
  func windowShouldClose(_ sender:NSWindow) -> Bool {
    if sender === welcome { desk?.leavePermissions(.guide) }
    if sender === window { desk?.leavePermissions(.settings) }
    return true
  }
  func windowWillClose(_ notification: Notification) {
    if let w=notification.object as? NSWindow, w === welcome {desk?.setPractice(nil);welcome=nil}
    desk?.stopAudio(); desk?.previewing = false
  }
  func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
    if removingApp { return .terminateNow }
    if permissionQuit {
      permissionQuit=false
      guard desk.canQuitForPermissions else { explainBusy(); return .terminateCancel }
      do { try Installation.reopenAfterExit(); return .terminateNow }
      catch { NSAlert(error:error).runModal(); return .terminateCancel }
    }
    if let d=desk, let visit=d.permissionVisit, !d.restartingForUpdate {
      // Settings can activate this app before asking it to quit. Activation is not a
      // reliable signal of who requested termination. Keep a pending take in either case.
      guard d.canQuitForPermissions else { explainBusy(); return .terminateCancel }
      visit.save() // the user may have spent a while in System Settings
    }
    if let d=desk, d.restartingForUpdate && !d.allowsUpdateRestart {d.updates.allowRestartRetry();return .terminateCancel}
    if finishingForQuit { return .terminateLater }
    if let d = desk, d.recordingBusy {
      if d.reviewBeforeStopping {
        d.interruptCapture { [weak self] in self?.open(.dictate) }; return .terminateCancel
      }
      finishingForQuit = true
      d.interruptCapture { DispatchQueue.main.async { sender.reply(toApplicationShouldTerminate:true) } }
      return .terminateLater
    }
    guard let d = desk, d.awaitingReview || (d.editing && d.draft != d.last) || (d.historyDraft.map{$0.original != $0.text} ?? false) || d.confirming else { return .terminateNow }
    if d.confirming { return .terminateCancel }
    let a = NSAlert(); a.messageText = "放弃未确认的修改并退出？"; a.informativeText = "尚未确认的内容不会保存或输入。"; a.addButton(withTitle:"继续审阅"); a.addButton(withTitle:"放弃并退出")
    if a.runModal() == .alertFirstButtonReturn { open(d.historyDraft != nil ? .history : .dictate); return .terminateCancel }; return .terminateNow
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    guard desk != nil else { return false }
    if let welcome, welcome.isVisible { Self.present(welcome) }
    else if let window, window.isVisible { Self.present(window) }
    else if desk?.options.welcomed == false { onboard()
    } else {
      open(.dictate)
    }
    return true
  }
  func applicationWillTerminate(_ notification: Notification) {
    if !removingApp {desk?.shutdown()}
    refreshTimer?.invalidate()
    for t in watches { NSWorkspace.shared.notificationCenter.removeObserver(t) }
  }
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
