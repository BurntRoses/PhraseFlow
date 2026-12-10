import AVFoundation
import AppKit
import ApplicationServices
import Carbon
import CryptoKit

enum Access: String, CaseIterable {
  case microphone = "Microphone", keyboard = "ListenEvent", insertText = "Accessibility"
  var title: String {
    switch self {
    case .microphone: return "麦克风"
    case .keyboard: return "输入监控"
    case .insertText: return "辅助功能"
    }
  }
  var purpose: String {
    switch self {
    case .microphone: return "录入语音"
    case .keyboard: return "识别右侧快捷键"
    case .insertText: return "输入到其他应用"
    }
  }
  var granted: Bool {
    switch self {
    case .microphone: return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    case .keyboard: return CGPreflightListenEventAccess()
    case .insertText:
      // The trust status belongs to this executable. Being able to inspect our own UI, or
      // enumerate the frontmost process, does not grant permission to insert elsewhere.
      return AXIsProcessTrustedWithOptions(nil)
    }
  }
  enum Step { case allowed, restricted, waiting, ask, settings }
  // AX and ListenEvent expose trust, not a separate “never asked” status. Remember only
  // whether the native prompt was requested; a stored value is never evidence of consent.
  func step(granted: Bool, mic: AVAuthorizationStatus, asked: Bool, pending: Bool) -> Step {
    if self == .microphone {
      switch mic {
      case .authorized: return .allowed
      case .restricted: return .restricted
      case .notDetermined: return pending ? .waiting : .ask
      default: return .settings
      }
    }
    return granted ? .allowed : asked ? .settings : .ask
  }
  func askSystem(_ changed: @escaping () -> Void) {
    switch self {
    case .microphone:
      AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async(execute: changed) }
    case .insertText:
      let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
      _ = AXIsProcessTrustedWithOptions(opts)
    case .keyboard:
      _ = CGRequestListenEventAccess()
    }
    // The native alert owns navigation. Its return value is not the user's final decision.
  }
  // Scope both arguments to a known service and this installed app; never reset All.
  var resetArguments: [String] { ["reset", rawValue, Installation.id] }
  @MainActor func clearDecision(completion:@escaping (Bool)->Void) {
    guard Installation.updateBundle() != nil, !granted else {completion(false);return}
    let arguments=resetArguments
    DispatchQueue.global(qos:.userInitiated).async {
      let task=Process();task.executableURL=URL(fileURLWithPath:"/usr/bin/tccutil")
      task.arguments=arguments;task.standardOutput=FileHandle.nullDevice;task.standardError=FileHandle.nullDevice
      var ok=false
      do {try task.run();task.waitUntilExit();ok=task.terminationStatus==0} catch {}
      let result=ok;DispatchQueue.main.async {completion(result)}
    }
  }
  func openSettings() {
    let pane: String
    switch self {
    case .microphone: pane = "Privacy_Microphone"
    case .insertText: pane = "Privacy_Accessibility"
    case .keyboard: pane = "Privacy_ListenEvent"
    }
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) {
      NSWorkspace.shared.open(url)
    }
  }
}

enum PermissionPage: String { case guide, settings }

// This is a one-use navigation bookmark, not a cached permission decision. Write it
// before invoking macOS: System Settings can quit the app before a callback arrives.
struct PermissionVisit: Equatable {
  let page: PermissionPage
  var requested: Set<Access>
  var askOnReturn: Access? = nil
  private static let key = "permissions.returnPage"

  func save(in defaults: UserDefaults = .standard, now: Date = Date()) {
    var item:[String:Any] = ["page":page.rawValue, "requests":requested.map(\.rawValue), "date":now]
    if let askOnReturn, requested.contains(askOnReturn) { item["ask"]=askOnReturn.rawValue }
    defaults.set(item, forKey: Self.key)
    defaults.synchronize() // the next reader may already be a new process
  }
  static func clear(in defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }
  static func take(from defaults: UserDefaults = .standard, now: Date = Date()) -> Self? {
    defer { clear(in: defaults) }
    guard let item = defaults.dictionary(forKey: key), let time = item["date"] as? Date,
          (0...1800).contains(now.timeIntervalSince(time)), let raw = item["page"] as? String,
          let page = PermissionPage(rawValue: raw), let names = item["requests"] as? [String] else { return nil }
    let requests = Set(names.compactMap(Access.init(rawValue:)))
    let ask=(item["ask"] as? String).flatMap(Access.init(rawValue:)).flatMap { requests.contains($0) ? $0 : nil }
    return requests.isEmpty ? nil : Self(page: page, requested: requests, askOnReturn:ask)
  }
}
// Listen only. A passive tap handles other apps without swallowing their keystrokes.
// Before system permission is granted the local monitor still permits trying the shortcut here.
final class Hotkey {
  private var tap: CFMachPort?, source: CFRunLoopSource?, local: Any?
  private var trackingStroke = false, held = false, key: Trigger = .shortcut
  private let registered = RegisteredKey(0x5352444B), escape = RegisteredKey(0x53524553)
  func duringDictation(_ active:Bool) {
    if active && registered.connected { _=escape.install(code:53,modifiers:0){[weak self] pressed,_ in if pressed { self?.cancel?() }} }
    else { escape.stop() }
  }
  var down: ((TimeInterval) -> Void)?, up: ((TimeInterval) -> Void)?, cancel: (() -> Void)?, chord: (() -> Void)?
  var connected: Bool { registered.connected || (tap.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap:$0) } ?? false) }
  func install(_ next: Trigger) {
    stop()
    key = next
    // A registered chord receives just its press and release, even while another app has
    // focus. It does not need to observe the user's keyboard or request Input Monitoring.
    if next.registered {
      let mods=next == .shortcut ? UInt32(controlKey | shiftKey) : 0
      if registered.install(code:UInt32(next.code),modifiers:mods,action:{[weak self] isDown,time in
        guard let self,self.held != isDown else { return }; self.held=isDown
        if isDown { self.down?(time) } else { self.up?(time) }
      }) { return }
      // Do not advertise a busy chord as connected. The in-app microphone stays available.
      return
    }
    let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(CGEventMask(0)) {
      $0 | (CGEventMask(1) << $1.rawValue)
    }
    if Access.keyboard.granted,
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: mask,
        callback: { _, type, event, ctx in
          if let ctx {
            let h = Unmanaged<Hotkey>.fromOpaque(ctx).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
              if h.held {
                h.held = false
                h.cancel?()
              }
              if let port = h.tap { CGEvent.tapEnable(tap: port, enable: true) }
              h.trackingStroke=false
            } else {
              let code=event.getIntegerValueField(.keyboardEventKeycode)
              if code==Int64(h.key.code) || code==53 {
                if code==Int64(h.key.code), let flag=h.keyFlag {h.trackingStroke=(UInt(event.flags.rawValue) & flag) != 0}
                if let n=NSEvent(cgEvent:event) {DispatchQueue.main.async { [weak h] in h?.handle(n) }}
              } else if h.trackingStroke && (type == .keyDown || type == .flagsChanged) {
                // Queue the chord cancellation in order, not the other key's contents.
                DispatchQueue.main.async { [weak h] in if h?.held == true {h?.chord?()} }
              }
            }
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    {
      tap = port
      let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
      source = src
      CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
      CGEvent.tapEnable(tap: port, enable: true)
    } else {
      local = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp]) {
        [weak self] e in
        self?.handle(e)
        return e
      }
    }
  }
  private var keyFlag: UInt? {
    switch key { case .command: return 0x10; case .option: return 0x40; case .control: return 0x2000; default: return nil }
  }
  func handle(_ e: NSEvent) {
    let code = e.keyCode
    if e.type == .keyDown && e.isARepeat { return }
    if code == 53 && e.type == .keyDown {
      cancel?()
      return
    }
    guard code == key.code else {
      if held && (e.type == .keyDown || e.type == .flagsChanged) { chord?() }
      return
    }
    let pressed: Bool
    if key == .f6 {
      guard e.type == .keyDown || e.type == .keyUp else { return }
      pressed = e.type == .keyDown
    } else {
      guard e.type == .flagsChanged else { return }
      guard let bit=keyFlag else {return}
      pressed = (e.modifierFlags.rawValue & bit) != 0
    }
    guard pressed != held else { return }
    if pressed {
      var conflicts: NSEvent.ModifierFlags = [.shift, .control, .command, .option]
      switch key {
      case .control: conflicts.remove(.control)
      case .command: conflicts.remove(.command)
      case .option: conflicts.remove(.option)
      case .f6, .shortcut: break
      }
      guard e.modifierFlags.intersection(conflicts).isEmpty else { return }
    }
    held = pressed
    if pressed { down?(e.timestamp) } else { up?(e.timestamp) }
  }
  func stop() {
    trackingStroke=false; registered.stop(); escape.stop()
    if let m = local { NSEvent.removeMonitor(m) }
    local = nil
    if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
    source = nil
    if let tap { CFMachPortInvalidate(tap) }
    tap = nil
    if held {
      held = false
      cancel?()
    }
  }
  deinit { stop() }
}
// One distinct event signature per command. A busy chord never becomes an invisible local fallback.
final class RegisteredKey {
  private let signature: OSType
  private var reference:EventHotKeyRef?, handler:EventHandlerRef?, action:((Bool,TimeInterval)->Void)?
  var connected:Bool { reference != nil }
  init(_ signature:OSType) { self.signature=signature }
  func install(code:UInt32,modifiers:UInt32,action:@escaping(Bool,TimeInterval)->Void)->Bool {
    if connected {return true}; self.action=action
    let events=[kEventHotKeyPressed,kEventHotKeyReleased].map{EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0))}
    let status=InstallEventHandler(GetApplicationEventTarget(),{ _,event,ctx in
      guard let event, let ctx else {return OSStatus(eventNotHandledErr)}
      let key=Unmanaged<RegisteredKey>.fromOpaque(ctx).takeUnretainedValue(); var id=EventHotKeyID(signature:0,id:0)
      guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)==noErr,
        id.signature==key.signature, id.id==1 else {return OSStatus(eventNotHandledErr)}
      key.action?(GetEventKind(event)==UInt32(kEventHotKeyPressed),GetEventTime(event)); return noErr
    },events.count,events,Unmanaged.passUnretained(self).toOpaque(),&handler)
    guard status == noErr, RegisterEventHotKey(code,modifiers,EventHotKeyID(signature:signature,id:1),GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&reference)==noErr else { stop(); return false }; return true
  }
  func stop() { if let reference {UnregisterEventHotKey(reference)}; reference=nil; if let handler {RemoveEventHandler(handler)}; handler=nil; action=nil }
  deinit { stop() }
}
struct InsertOutcome {
  var title: String
  var keep: Bool
  var symbol: String
  var confirmed = false
  var mayHaveReachedEditor = false
  var canChooseField = false
  var passage: InputTarget.Passage? = nil
  // A paste shortcut being posted is not an acknowledgement from the editor. Retry only
  // the read, never the write: delayed editors must not receive the transcript twice.
  var readBack: (() -> InsertOutcome?)? = nil
  func resolved(_ completion:@escaping(InsertOutcome)->Void) {
    guard let readBack else {completion(self);return}
    var fallback = self; fallback.readBack = nil
    let waits=[0.08,0.18,0.32,0.55]
    func check(_ i:Int) {
      if let result=readBack() {completion(result)}
      else if i==waits.count {completion(fallback)}
      else {DispatchQueue.main.asyncAfter(deadline:.now()+waits[i]) {check(i+1)}}
    };check(0)
  }
  static let permission = Self(title: "需允许辅助功能", keep: true, symbol: "hand.raised")
  static let available = Self(title: "可复制", keep: true, symbol: "doc.on.doc")
  static let unavailable = Self(title: "未找到输入框", keep: true, symbol: "text.cursor", canChooseField:true)
  static let clipboardBusy = Self(title: "剪贴板暂不可用", keep: true, symbol: "clipboard")
  // A posted key equivalent is not evidence that a recipient inserted the text.
  static let handedOff = Self(title: "已交给原应用", keep: false, symbol: "text.cursor", mayHaveReachedEditor: true)
  static let unconfirmed = Self(title: "请核对原输入框", keep: true, symbol: "text.magnifyingglass", mayHaveReachedEditor: true)
  static let moved = Self(title: "输入位置已变化", keep: true, symbol: "cursorarrow", canChooseField:true)
  static let secure = Self(title: "受保护的输入框", keep: true, symbol: "lock")
  static let inserted = Self(title: "已输入", keep: false, symbol: "checkmark", confirmed: true, mayHaveReachedEditor: true)
}

// The owner is identified by Launch Services, never by inspecting the contents of a chat.
enum InputRouting {
  enum Route { case editor, responder, muse, unavailable, protected }
  static func route(_ identifier: String?) -> Route {
    guard let id = identifier?.lowercased(), !id.isEmpty else { return .unavailable }
    let composers = ["com.tencent.xinwechat", "com.tencent.wechat", "com.tencent.xin"]
    if id == "com.meta.endo" { return .muse }
    if composers.contains(id) { return .responder }
    if composers.contains(where: { id.hasPrefix($0 + ".") }) { return .unavailable }
    if ["com.apple.loginwindow", "com.apple.securityagent", "com.apple.authorizationhost"].contains(id) { return .protected }
    // A multiline paste in a shell is not an ordinary text edit. Do not inspect or write to
    // the login/security agents either. Unrecognized applications still need an editable field.
    if ["com.apple.terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.warp-stable",
        "org.alacritty", "net.kovidgoyal.kitty", "com.github.wez.wezterm", "co.zeit.hyper"].contains(id) { return .unavailable }
    return .editor
  }
}

// Count and ranges from Accessibility are UTF-16 offsets. The caller checks the same
// focused owner, window and editor on every read. A first-write receipt is display-only.
struct InsertionEvidence {
  enum Match: Equatable { case ordinary, wholeField }
  let count: Int, selection: CFRange, text: String
  private let differentBefore: Bool, differentSelection: Bool
  // Some new web drafts publish the caret before they publish a character count. Only
  // confirm display: same field, a previously empty selection, exact advance and text.
  static func advanced(from before: CFRange?, to after: CFRange?, text: String, read: (CFRange) -> String?) -> Bool {
    let n = text.utf16.count
    guard n > 0, let before, before.location >= 0, before.length == 0, before.location <= Int.max - n,
          let after, after.length == 0, after.location == before.location + n else { return false }
    return read(CFRange(location: before.location, length: n))?.utf16.elementsEqual(text.utf16) == true
  }
  init?(count: Int?, selection: CFRange?, text: String, before: (CFRange) -> String?) {
    guard let count, count >= 0, !text.isEmpty,
          let r = selection ?? (count == 0 ? CFRange(location:0,length:0) : nil),
          r.location >= 0, r.location <= count, r.length >= 0, r.length <= count-r.location,
          text.utf16.count <= Int.max - (count-r.length) else { return nil }
    self.count=count; self.selection=r; self.text=text
    // Some empty editors expose a prompt as the current text, without AXPlaceholderValue.
    // Remember only whether a bounded prefix differed, not the previous field contents.
    let n=text.utf16.count, k=min(256,min(n,count))
    differentSelection = r.length != n || (before(r).map { !$0.utf16.elementsEqual(text.utf16) && $0.utf16.count == n } ?? false)
    if r.length == 0, (r.location == 0 || r.location == count), k > 0, count == n {
      differentBefore=before(CFRange(location:0,length:k)).map { $0.utf16.count == k && !$0.utf16.elementsEqual(text.utf16.prefix(k)) } ?? false
    } else {differentBefore=count != n}
  }
  func match(count after: Int?, selection caret: CFRange?, read: (CFRange) -> String?) -> Match? {
    guard let after, after >= 0 else {return nil}
    let n=text.utf16.count, r=selection
    func containsRun(at start:Int) -> Bool {
      start <= after && n <= after-start && read(CFRange(location:start,length:n))?.utf16.elementsEqual(text.utf16) == true
    }
    if after == count-r.length+n,
       caret.map({ ($0.location == r.location+n && $0.length == 0) || ($0.location == r.location && $0.length == n && differentSelection) }) ?? (count == 0),
       containsRun(at:r.location) {return .ordinary}
    // The entire displayed prompt disappeared; the entire new field is exactly the
    // dictated text, with a collapsed caret at its end. No receipt for later replacement.
    guard r.length == 0, r.location == 0 || r.location == count, differentBefore, after == n,
          let caret, caret.location == n, caret.length == 0, containsRun(at:0) else { return nil }
    return .wholeField
  }
}
// Temporary clipboard transfer is one transaction. A later copy by the user always wins.
final class PasteLease {
  static let shared = PasteLease()
  private var restore: (() -> Void)?, timeout: DispatchWorkItem?
  func finish() {
    timeout?.cancel(); timeout = nil
    let work = restore; restore = nil; work?()
  }
  func send(_ text: String, on board: NSPasteboard, stillHere: () -> Bool, post: () -> Void) -> Bool {
    guard !text.isEmpty, stillHere() else { return false }
    finish()
    let version = board.changeCount
    // nil can mean a failed read; do not mistake it for an empty clipboard or overwrite it.
    guard let items = board.pasteboardItems else { return false }
    var saved: [NSPasteboardItem] = [], size = 0
    for item in items {
      let copy = NSPasteboardItem()
      for type in item.types {
        guard let data = item.data(forType: type), data.count <= 8 * 1024 * 1024 - size,
              copy.setData(data, forType: type) else { return false }
        size += data.count
      }
      saved.append(copy)
    }
    let transfer = NSPasteboardItem()
    guard transfer.setString(text, forType: .string),
          transfer.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
          board.changeCount == version else { return false }
    let revision = board.prepareForNewContents(with: .currentHostOnly)
    restore = {
      guard board.changeCount == revision else { return }
      board.clearContents()
      if !saved.isEmpty { board.writeObjects(saved) }
    }
    guard board.changeCount == revision, board.writeObjects([transfer]), stillHere(),
          board.changeCount == revision else { finish(); return false }
    post()
    let task = DispatchWorkItem { [weak self] in self?.finish() }; timeout = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: task)
    return true
  }
}
protocol ReviewRecipient {
  var inputLabel:String? {get}
  var editable: Bool { get }
  var acceptsReviewedInput: Bool { get }
  var retainedOutcome: InsertOutcome { get }
  func insert(_ text: String) -> InsertOutcome
  func insertLive(_ text:String, complete:@escaping(InsertOutcome)->Void)
  func insertReviewed(_ text: String, complete: @escaping (InsertOutcome) -> Void)
}
extension ReviewRecipient {
  var inputLabel:String? {nil}
  func insertLive(_ text:String, complete:@escaping(InsertOutcome)->Void) {complete(insert(text))}
  var retainedOutcome: InsertOutcome { .available }
  var acceptsReviewedInput: Bool { editable }
}
struct InputTarget: ReviewRecipient {
  let pid: pid_t
  let element: AXUIElement?
  let window: AXUIElement?
  let range: CFRange?
  enum Field { case composer, unknown, nonText, editor, secure }
  private let field: Field
  // Returning after an explicit review needs a known selection. An uninterrupted live
  // take can also go to an identified editor that keeps its insertion point private.
  var editable: Bool {
    canInsertLive && (!inWebEditor || document != nil) && (range != nil || selectionMarker != nil)
  }
  var canInsertLive: Bool {
    guard field == .editor, element != nil, window != nil else { return false }
    if let r=range {return r.length == 0 || selectionProof != nil}
    return selectionMarker != nil || fieldOnly
  }
  var locksInputField: Bool { field == .editor || field == .composer || protected }
  var protected: Bool { field == .secure }
  private var uninterruptedWebField:Bool {
    inWebEditor && document == nil && canInsertLive && range?.length == 0 && activity?.intact == true
      && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
  }
  var acceptsReviewedInput: Bool {
    editable || uninterruptedWebField || ((responder != nil || fieldOnly) && responderIntact && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)
  }
  var retainedOutcome: InsertOutcome { field == .composer && activity != nil && !acceptsReviewedInput ? .moved : .unavailable }
  private var responder: ResponderPaste?
  var inputLabel:String? { (acceptsLiveDictation || waitingForEditor && canChooseField) && !protected ? appName : nil }
  var acceptsLiveDictation: Bool { canInsertLive || (responder != nil && activity != nil) }
  var recordingNotice: String? {
    switch field {
    case .secure: return "密码或受保护的输入框不支持听写"
    case .unknown where IsSecureEventInputEnabled(), .composer where IsSecureEventInputEnabled(): return "安全输入期间，请在如流中听写"
    default: return nil
    }
  }
  private var selectionMarker: CFTypeRef? = nil
  // An editor with no caret API may still receive one live paste. Use interaction
  // counts, never a keyboard listener: global NSEvent monitors can miss keys in apps
  // using Secure Event Input. Counts add no input-monitoring permission requirement.
  fileprivate struct KeyBudget {
    let initial:UInt32, start:TimeInterval?, startAlreadyCounted:Bool
    private(set) var settled:UInt32?, shortcutKeys:UInt32=0
    init(count:UInt32, lastKey:TimeInterval, start:TimeInterval?) {
      initial=count; self.start=start
      startAlreadyCounted=start.map{abs(lastKey-$0)<0.025} ?? false
      settled=start==nil ? count : nil
    }
    mutating func settle(count:UInt32,lastKey:TimeInterval) {
      guard let start,settled==nil else {return}
      // The Carbon press can arrive on either side of its Quartz counter update.
      if count==initial || (!startAlreadyCounted && count==initial &+ 1 && abs(lastKey-start)<0.025) {settled=count}
    }
    mutating func shortcutKey() {shortcutKeys &+= 1}
    func permits(_ count:UInt32)->Bool {settled.map{count == $0 &+ shortcutKeys} ?? false}
  }
  // Credit one event actually dispatched to our panel, never the whole delta observed on
  // the system counter. Delayed AppKit delivery and an intervening outside click stay distinct.
  enum PanelInput:Hashable {case left, right, other, key}
  struct PanelEvents {
    private var seen:[PanelInput:TimeInterval]=[:], credits:[PanelInput:UInt32]=[:]
    let start:TimeInterval
    mutating func receive(_ kind:PanelInput, at time:TimeInterval) {
      guard time >= start, time > (seen[kind] ?? -.infinity) else {return}
      seen[kind]=time;credits[kind,default:0] &+= 1
    }
    func outside(_ total:UInt32, _ kind:PanelInput)->UInt32 {total &- (credits[kind] ?? 0)}
  }
  private final class Activity {
    private static func count(_ type:CGEventType)->UInt32 {CGEventSource.counterForEventType(.combinedSessionState,eventType:type)}
    private static var lastKey:TimeInterval {ProcessInfo.processInfo.systemUptime-CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.keyDown)}
    private let left=count(.leftMouseDown),right=count(.rightMouseDown),other=count(.otherMouseDown)
    private var panel=PanelEvents(start:ProcessInfo.processInfo.systemUptime)
    private var valid=true, activation:NSObjectProtocol?, keys:KeyBudget
    private var outsideKeys:UInt32 {panel.outside(Self.count(.keyDown),.key)}
    var sameApplication:Bool { valid }
    var intact:Bool {
      valid && panel.outside(Self.count(.leftMouseDown),.left)==left && panel.outside(Self.count(.rightMouseDown),.right)==right
        && panel.outside(Self.count(.otherMouseDown),.other)==other && keys.permits(outsideKeys)
    }
    func received(_ kind:PanelInput, at time:TimeInterval) {panel.receive(kind,at:time)}
    init(owner:pid_t,start:TimeInterval?) {
      keys=KeyBudget(count:Self.count(.keyDown),lastKey:Self.lastKey,start:start)
      activation=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] note in
        if let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,app.processIdentifier != owner {self?.valid=false}
      }
      if NSWorkspace.shared.frontmostApplication?.processIdentifier != owner {valid=false}
      if start != nil {DispatchQueue.main.asyncAfter(deadline:.now()+0.06) { [weak self] in
        if let self {self.keys.settle(count:self.outsideKeys,lastKey:Self.lastKey)}
      }}
    }
    func shortcutKey() {keys.shortcutKey()}
    func stop() {valid=false;if let activation {NSWorkspace.shared.notificationCenter.removeObserver(activation);self.activation=nil}}
    deinit {stop()}
  }
  private var fieldOnly=false, unresolved=false, activity:Activity?, focusContainer:AXUIElement?
  private var openingResponderFocus:AXUIElement?
  private var openingWindowID:CGWindowID?, boundAt=ProcessInfo.processInfo.systemUptime
  var waitingForEditor: Bool { unresolved }
  var canChooseField:Bool { !protected && (window != nil || openingWindowID != nil) }
  // Only an explicit retry can choose another field. Require the original app and window,
  // a positively identified editor and no selected text. Never rebind an opaque chat canvas.
  func chosenField(startKey:TimeInterval?) -> Self? {
    guard canChooseField, !IsSecureEventInputEnabled(), let now=Self.capture(expected:pid,prepare:true,trackLive:true,startKey:startKey),
          !now.protected, let w=now.window, NSWorkspace.shared.frontmostApplication?.processIdentifier==pid,
          now.responder?.hasIdentifiedCaret == true || (now.canInsertLive && now.range?.length==0) else {return nil}
    if let window {return CFEqual(window,w) ? now : nil}
    guard let openingWindowID, Self.foregroundWindowID(pid,matching:w)==openingWindowID else {return nil};return now
  }
  var chosenFieldStillFocused:Bool {
    guard Access.insertText.granted, !IsSecureEventInputEnabled(), activity?.sameApplication==true,
          NSWorkspace.shared.frontmostApplication?.processIdentifier==pid else {return false}
    if let responder {return responder.sameChosenCaret}
    guard range?.length==0, let now=Self.capture(expected:pid) else {return false}
    return sameCursor(as:now,live:true)
  }
  func resolveEditor()->Self? {
    guard unresolved, ProcessInfo.processInfo.systemUptime-boundAt<3.5, activity?.intact == true,
          NSWorkspace.shared.frontmostApplication?.processIdentifier==pid, Access.insertText.granted else {return nil}
    var now=Self.focused(in:pid)
    if now.protected {return now}
    guard let w=now.window,activity?.intact==true,NSWorkspace.shared.frontmostApplication?.processIdentifier==pid else {return nil}
    if let window {guard CFEqual(w,window) else {return nil}}
    else {guard let id=openingWindowID, Self.foregroundWindowID(pid,matching:w)==id else {return nil}}
    if let binding=now.responder {
      guard binding.belongs(to:w,openingFocus:openingResponderFocus ?? element ?? focusContainer) else {return nil}
      now.activity=activity;binding.observe();return now
    }
    now.activity=activity
    guard openingResponderFocus==nil, now.canInsertLive, let editor=now.element,now.range?.length ?? 0 == 0 else {return nil}
    if let first=element {guard CFEqual(first,editor),sameEditor(as:now) else{return nil}}
    if let container=focusContainer, !CFEqual(container,w) {
      guard ResponderPaste.isWithin(editor,ancestor:container) else {return nil}
    }
    now.rememberBrowserTab()
    return now
  }
  func noteShortcutKey() {activity?.shortcutKey()}
  func notePanelInput(_ kind:PanelInput, at time:TimeInterval) {
    activity?.received(kind,at:time)
  }
  func stopObserving() {activity?.stop()}
  fileprivate enum Document: Equatable {
    case file(Data), window(Data), web(AXUIElement,Data)
    static func ==(lhs:Self,rhs:Self)->Bool {
      switch (lhs,rhs) {case let (.file(a),.file(b)), let (.window(a),.window(b)):return a==b
      case let (.web(a,x),.web(b,y)):return CFEqual(a,b) && x==y; default:return false}
    }
  }
  fileprivate var document:Document? = nil
  private var browserTab:AXUIElement?
  private var webArea:AXUIElement?, selectionProof:Data?, originalLength:Int?
  private var inWebEditor:Bool {webArea != nil}
  private static func stamp(_ text:String)->Data {Data(SHA256.hash(data:Data(text.utf8)))}
  // AX screen coordinates start at the top left of the primary display; AppKit starts at the bottom left.
  var fullScreenDisplay:NSRect? {
    guard let window, (Self.attr(window,"AXFullScreen") as? NSNumber)?.boolValue == true else {return nil};return displayArea
  }
  var displayArea:NSRect? {
    window.flatMap{Self.windowRect($0)}.flatMap{PanelSpace.display(for:$0)}?.frame
  }
  private static func windowRect(_ window:AXUIElement)->CGRect? {
    guard let p=attr(window,kAXPositionAttribute),let s=attr(window,kAXSizeAttribute),
          CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else{return nil}
    var origin=CGPoint.zero,size=CGSize.zero
    guard AXValueGetValue(p as! AXValue,.cgPoint,&origin),AXValueGetValue(s as! AXValue,.cgSize,&size),size.width>0,size.height>0 else{return nil}
    return CGRect(origin:origin,size:size)
  }
  var appName:String? { NSRunningApplication(processIdentifier:pid)?.localizedName }
  private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
    return value
  }
  private static func elementAttr(_ e: AXUIElement, _ n: String) -> AXUIElement? {
    guard let v = attr(e, n), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }
  private static func canSet(_ e: AXUIElement, _ n: String) -> Bool {
    var b = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(e, n as CFString, &b) == .success && b.boolValue
  }
  private static func selection(_ e: AXUIElement) -> (range:CFRange?, unreported:Bool) {
    var value:CFTypeRef?
    let status=AXUIElementCopyAttributeValue(e,kAXSelectedTextRangeAttribute as CFString,&value)
    guard status == .success, let v=value, CFGetTypeID(v)==AXValueGetTypeID() else {
      return (nil,[.attributeUnsupported,.noValue,.notImplemented].contains(status))
    }
    var r = CFRange()
    guard AXValueGetValue(v as! AXValue,.cfRange,&r) else {return (nil,false)}
    if (r.location == kCFNotFound || r.location == NSNotFound) && r.length==0 {return (nil,true)}
    guard r.location>=0, r.location<NSNotFound, r.length>=0, r.length<NSNotFound-r.location else {return (nil,false)}
    return (r,false)
  }
  private static var primed:(pid:pid_t,at:TimeInterval)?
  static func isChromiumIdentifier(_ identifier: String?) -> Bool {
    let id = identifier?.lowercased() ?? ""
    return ["com.google.chrome", "org.chromium.chromium", "com.microsoft.edgemac", "com.brave.browser",
      "company.thebrowser.browser", "com.vivaldi.vivaldi", "com.operasoftware.opera"]
      .contains { id == $0 || id.hasPrefix($0 + ".") }
  }
  static func needsAccessibilityWarmup(identifier: String?, bundleURL: URL?) -> Bool {
    if isChromiumIdentifier(identifier) { return true }
    guard let bundleURL else { return false }
    let frameworks = bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
    let resources = bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
    return FileManager.default.fileExists(atPath: frameworks.appendingPathComponent("Electron Framework.framework").path)
      || FileManager.default.fileExists(atPath: resources.appendingPathComponent("app.asar").path)
      || FileManager.default.fileExists(atPath: resources.appendingPathComponent("app.asar.unpacked").path)
  }
  private static func prepareEditor(_ app:NSRunningApplication) {
    guard app.processIdentifier != getpid(),Access.insertText.granted else {return}
    let pid=app.processIdentifier,now=ProcessInfo.processInfo.systemUptime
    if let p=primed,p.pid==pid,now-p.at<10 {return}
    let chromium = Self.isChromiumIdentifier(app.bundleIdentifier)
    guard Self.needsAccessibilityWarmup(identifier: app.bundleIdentifier, bundleURL: app.bundleURL) else { return }
    let electron = !chromium
    primed=(pid,now)
    // Request the browser's accessibility tree only for a user-initiated dictation.
    let ax=AXUIElementCreateApplication(pid);AXUIElementSetMessagingTimeout(ax,0.18)
    _=attr(ax,kAXRoleAttribute)
    _=AXUIElementSetAttributeValue(ax,(electron ? "AXManualAccessibility" : "AXEnhancedUserInterface") as CFString,kCFBooleanTrue)
  }
  static func capture(expected: pid_t? = nil, prepare: Bool = false, trackLive:Bool=false, startKey:TimeInterval?=nil) -> Self? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
          expected == nil || expected == app.processIdentifier
    else { return nil }
    let guardAtPress=trackLive ? Activity(owner:app.processIdentifier,start:startKey) : nil
    var target=routedTarget(pid:app.processIdentifier, identifier:app.bundleIdentifier) {
      if prepare {prepareEditor(app)}; return inspectEditor(in:app.processIdentifier)
    }
    if trackLive {
      // During a full-screen/Chromium transition AX may not have a window yet. Keep only
      // the foreground window's identity, briefly; never relocate a draft at delivery.
      if prepare, target.field == .unknown, target.window == nil, Access.insertText.granted,
         !IsSecureEventInputEnabled(), NSWorkspace.shared.frontmostApplication?.processIdentifier==app.processIdentifier,
         let id=foregroundWindowID(app.processIdentifier) {target.unresolved=true;target.openingWindowID=id}
      target.rememberBrowserTab()
      target.activity=guardAtPress;target.responder?.observe()
    };return target
  }
  // Only inspect browser chrome. The selected tab's AX object distinguishes two
  // tabs showing the same URL. Titles, tab indices and page contents are never keys.
  private mutating func rememberBrowserTab() {
    guard inWebEditor, let window, let id=NSRunningApplication(processIdentifier:pid)?.bundleIdentifier,
          Self.isChromiumIdentifier(id) || id.hasPrefix("com.apple.Safari") else {return}
    var queue=[window], index=0
    let deadline=ProcessInfo.processInfo.systemUptime+0.18
    while index<queue.count, index<120, ProcessInfo.processInfo.systemUptime<deadline {
      let node=queue[index]; index+=1
      let role=Self.attr(node,kAXRoleAttribute) as? String
      if role==kAXTabGroupRole {
        let tabs=(Self.attr(node,kAXTabsAttribute) ?? Self.attr(node,kAXChildrenAttribute)) as? [AXUIElement] ?? []
        if let active=tabs.first(where:{
          Self.attr($0,kAXSubroleAttribute) as? String == "AXTabButton" &&
            (Self.attr($0,kAXValueAttribute) as? NSNumber)?.boolValue == true
        }) {browserTab=active;return}
      } else if [kAXWindowRole,kAXGroupRole,kAXSplitGroupRole,kAXToolbarRole,kAXScrollAreaRole].contains(role) {
        let children=Self.attr(node,kAXChildrenAttribute) as? [AXUIElement] ?? []
        queue.append(contentsOf:children.prefix(max(0,120-queue.count)))
      }
    }
  }
  private static func foregroundWindowID(_ pid:pid_t,matching fieldWindow:AXUIElement?=nil)->CGWindowID? {
    let rows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as? [[String:Any]] ?? []
    let appWindows=rows.filter { ($0[kCGWindowOwnerPID as String] as? pid_t)==pid && ($0[kCGWindowLayer as String] as? Int)==0 && ($0[kCGWindowAlpha as String] as? Double ?? 1)>0 }
    guard let top=appWindows.first,let id=top[kCGWindowNumber as String] as? CGWindowID else{return nil}
    if let fieldWindow {
      guard let field=windowRect(fieldWindow) else{return nil}
      let matching=appWindows.filter { w in
        guard let box=w[kCGWindowBounds as String] as? NSDictionary, let f=CGRect(dictionaryRepresentation:box) else{return false}
        return abs(f.minX-field.minX)<2 && abs(f.minY-field.minY)<2 && abs(f.width-field.width)<2 && abs(f.height-field.height)<2
      }
      guard matching.count==1,matching[0][kCGWindowNumber as String] as? CGWindowID==id else{return nil}
    };return id
  }
  fileprivate static func focused(in pid: pid_t) -> Self {
    routedTarget(pid:pid, identifier:NSRunningApplication(processIdentifier:pid)?.bundleIdentifier) {inspectEditor(in:pid)}
  }
  static func routedTarget(pid:pid_t, identifier:String?, editor:()->Self) -> Self {
    let original: Self
    let route = InputRouting.route(identifier)
    switch route {
    case .editor, .muse:
      original = editor()
      guard original.field == .unknown || original.field == .nonText else { return original }
    case .unavailable: return Self(pid:pid,element:nil,window:nil,range:nil,field:.nonText)
    case .protected: return Self(pid:pid,element:nil,window:nil,range:nil,field:.secure)
    case .responder: original = Self(pid:pid,element:nil,window:nil,range:nil,field:.unknown)
    }
    switch ResponderPaste.capture(pid: pid, privateComposer: route == .responder, muse: route == .muse) {
    case .ready(let binding):
      var target = Self(pid:pid,element:nil,window:binding.window,range:nil,field:.composer)
      target.responder = binding; return target
    case let .opening(window,focus) where route == .responder || route == .muse:
      var target=Self(pid:pid,element:nil,window:window,range:nil,field:.unknown)
      target.unresolved=true; target.openingResponderFocus=focus; return target
    case .opening: return original
    case .protected: return Self(pid:pid,element:nil,window:nil,range:nil,field:.secure)
    case .unavailable: return original
    }
  }
  private static func inspectEditor(in pid: pid_t, pinned: AXUIElement? = nil) -> Self {
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.22)
    let granted=Access.insertText.granted
    func systemFocus() -> AXUIElement? {
      guard let e=elementAttr(AXUIElementCreateSystemWide(),kAXFocusedUIElementAttribute) else {return nil}
      var owner:pid_t=0; return AXUIElementGetPid(e,&owner) == .success && owner==pid ? e : nil
    }
    let focusedWindow=granted ? elementAttr(ax,kAXFocusedWindowAttribute) : nil
    func generic(_ e:AXUIElement?)->Bool {
      guard let e,let role=attr(e,kAXRoleAttribute) as? String else {return true}
      return [kAXWindowRole,kAXApplicationRole,"AXWebArea",kAXGroupRole,kAXScrollAreaRole].contains(role)
    }
    func focusedElement()->AXUIElement? {
      // Rank the resolved focus paths, not their first node: a window may point to a
      // web group which in turn points at the editor while system focus is just the app.
      var fallback:AXUIElement?
      let channels:[()->AXUIElement?]=[{elementAttr(ax,kAXFocusedUIElementAttribute)},
        {focusedWindow.flatMap{elementAttr($0,kAXFocusedUIElementAttribute)}},systemFocus]
      for channel in channels {
        guard let root=channel() else {continue};let item=ResponderPaste.focusedDescendant(root)
        var owner:pid_t=0;guard AXUIElementGetPid(item,&owner) == .success, owner==pid else {continue}
        if !generic(item) {return item}
        let role=attr(item,kAXRoleAttribute) as? String
        if fallback==nil || (role != kAXWindowRole && role != kAXApplicationRole) {fallback=item}
      };return fallback
    }
    let el=granted ? (pinned ?? focusedElement()) : nil
    // Secure Event Input applies to the entire login session, not the focused field.
    // Inspect only metadata along the focus path before reading a caret, selection or text.
    // AppKit's canonical flag and the alternate spelling used by some editors are distinct.
    let keys = [kAXRoleAttribute, kAXSubroleAttribute, NSAccessibility.Attribute.containsProtectedContent.rawValue,
                "AXProtectedContent", kAXParentAttribute] as CFArray
    var node = el, editor: AXUIElement?, webRoot: AXUIElement?, ownerWindow:AXUIElement?, secure = false, complete = false, nonText = false, textEntry=false
    for depth in 0..<64 {
      guard let e = node else { break }
      var reply: CFArray?
      guard AXUIElementCopyMultipleAttributeValues(e, keys, [], &reply) == .success,
            let values = reply as? [AnyObject], values.count == 5, let role = values[0] as? String else { break }
      let subrole = values[1] as? String ?? ""
      if [role, subrole].contains(where: { $0.localizedCaseInsensitiveContains("secure") || $0.localizedCaseInsensitiveContains("password") })
        || (values[2] as? NSNumber)?.boolValue == true || (values[3] as? NSNumber)?.boolValue == true {
        secure = true; break
      }
      // Unsupported optional attributes are normal. An unreachable/stale element is not
      // evidence of an ordinary field; never read selected text from an incomplete path.
      guard values[1...3].allSatisfy({ v in
        guard CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError else { return true }
        var err = AXError.success
        return AXValueGetValue(v as! AXValue, .axError, &err) && [.attributeUnsupported, .noValue, .notImplemented].contains(err)
      }) else { break }
      if depth == 0 { nonText = [kAXButtonRole, "AXLink", kAXCheckBoxRole, kAXRadioButtonRole, kAXMenuItemRole, kAXPopUpButtonRole].contains(role) }
      if role == kAXWindowRole {ownerWindow=e;complete=true;break}
      if role == kAXApplicationRole {complete=true;break}
      if role == "AXWebArea", webRoot == nil { webRoot = e }
      let textRole = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"].contains(role)
      let editableContainer = [kAXGroupRole,"AXWebArea","AXLayoutArea"].contains(role)
      if !nonText, editor == nil, depth == 0 || textRole || editableContainer {
        let editableFlag=(attr(e,"AXEditable") as? Bool) ?? (attr(e,kAXIsEditableAttribute) as? Bool)
        if (attr(e,kAXEnabledAttribute) as? Bool)==false || (attr(e,"AXReadOnly") as? Bool)==true || (textRole && editableFlag==false) {nonText=true}
        else if editableFlag==true || (depth==0 && canSet(e,kAXSelectedTextAttribute)) || textRole {
          editor=e; textEntry=textRole || editableFlag==true
        }
      }
      node = CFGetTypeID(values[4]) == AXUIElementGetTypeID() ? (values[4] as! AXUIElement) : nil
    }
    let field: Field
    if secure { field = .secure }
    else if complete, nonText { field = .nonText }
    else if pinned == nil, complete, let ownerWindow, let focusedWindow, !CFEqual(ownerWindow,focusedWindow) {field = .nonText}
    else if complete, editor != nil { field = .editor }
    else { field = .unknown }
    let input = field == .editor ? editor : nil
    let win = granted ? (ownerWindow ?? (input ?? el).flatMap { elementAttr($0,kAXWindowAttribute) } ?? focusedWindow) : nil
    let position=input.map(selection), r=position?.range
    var target = Self(pid: pid, element: input, window: win, range: r, field: field)
    if field == .unknown, granted, win != nil, (generic(el) || !complete), !IsSecureEventInputEnabled() {
      target.unresolved=true; target.focusContainer=el
    }
    if let el = input {
      target.webArea = webRoot
      if let webRoot {
        let raw=attr(webRoot,kAXURLAttribute); let u=(raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
        // The URL is an identity token, never opened. Desktop web editors also use private schemes.
        if let u, u.scheme != nil { target.document = .web(webRoot, stamp(u.absoluteString)) }
      } else if let win {
        if let path=attr(win,kAXDocumentAttribute) as? String, URL(string:path)?.isFileURL==true {target.document = .file(stamp(path))}
        else if NSRunningApplication(processIdentifier:pid)?.bundleIdentifier=="com.apple.TextEdit", let title=attr(win,kAXTitleAttribute) as? String,!title.isEmpty {target.document = .window(stamp(title))}
      }
      target.originalLength=length(el)
      if let r, r.location>=0, r.length>0, r.length<=65_536,
        let text=verifiedSelection(length:r.length,direct:attr(el,kAXSelectedTextAttribute) as? String,ranged:{slice(el,r)}) { target.selectionProof=stamp(text) }
      if r == nil, position?.unreported == true {
        if let marker=attr(el,"AXSelectedTextMarkerRange"),CFGetTypeID(marker)==AXTextMarkerRangeGetTypeID() {target.selectionMarker=marker}
        else if textEntry {
          var selected:CFTypeRef?
          let status=AXUIElementCopyAttributeValue(el,kAXSelectedTextAttribute as CFString,&selected)
          if [.attributeUnsupported,.noValue,.notImplemented].contains(status) || (status == .success && (selected as? String)?.isEmpty == true) {target.fieldOnly=true}
        }
      }
    }
    if field == .editor,win != nil,r == nil,!target.canInsertLive {target.unresolved=true}
    return target
  }
  // Web editors may return an empty AXSelectedText for a nonempty selection. Confirm
  // using just the nominated UTF-16 range. Conflicting evidence must never permit a write.
  static func verifiedSelection(length:Int,direct:String?,ranged:()->String?) -> String? {
    guard length>0, length<=65_536 else {return nil}
    let a=direct.flatMap { $0.utf16.count==length ? $0 : nil }
    if let b=ranged() {
      guard b.utf16.count==length, a.map({$0.utf16.elementsEqual(b.utf16)}) ?? true else {return nil}
      return b
    }
    return a
  }
  // Some controls expose their entire draft but not AXStringForRange. Only read AXValue
  // if the requested run is already known to occupy that entire (bounded) field.
  static func observedRun(_ r: CFRange, count:Int?, ranged:()->String?, whole:()->String?) -> String? {
    if let run=ranged() {return run}
    guard r.location==0, r.length>0, r.length==count, r.length<=16_384,
          let run=whole(), run.utf16.count==r.length else {return nil}
    return run
  }
  static func copy(_ text: String, to p: NSPasteboard = .general) -> Bool {
    guard !text.isEmpty else { return false }
    p.clearContents()
    return p.setString(text, forType: .string)
  }
  private func sameEditor(as now:Self)->Bool {
    guard field == .editor, now.field == .editor, pid==now.pid, let a=element, let b=now.element, CFEqual(a,b),
          let w=window, let v=now.window, CFEqual(w,v),document==now.document else {return false}
    switch (webArea,now.webArea) {case (nil,nil):return true;case let (a?,b?):return CFEqual(a,b);default:return false}
  }
  // Follow a collapsed caret only in the *same* identified field. Never adopt a new
  // selection. Once a write begins, the final paste guard pins the exact insertion point.
  static func permitsCaret(_ before:CFRange,_ after:CFRange,follow:Bool,sameSelection:Bool)->Bool {
    guard before.location>=0,after.location>=0 else{return false}
    return before.length == 0 && after.length == 0 ? (follow || before.location == after.location) :
      before.location == after.location && before.length == after.length && sameSelection
  }
  private func sameCursor(as now: Self, live:Bool,follow:Bool=false) -> Bool {
    guard sameEditor(as:now) else {return false}
    if originalLength != nil && now.originalLength == nil {return false}
    if let n=originalLength, let m=now.originalLength, n != m {
      // While recording an identified document may update its contents (e.g. autosuggest).
      // Follow only a collapsed caret, never a new selection or an unidentified reused composer.
      guard live && follow && document != nil && range?.length==0 && now.range?.length==0 else {return false}
    }
    if let r=range {return now.range.map{Self.permitsCaret(r,$0,follow:follow && (!inWebEditor || document != nil),sameSelection:selectionProof != nil && selectionProof==now.selectionProof)} ?? false}
    if let a=selectionMarker {return now.selectionMarker.map{CFEqual(a,$0)} ?? false}
    // No downgrade if a previously reported caret, marker or selected passage disappears.
    // For an editor with no caret API, a live paste follows its own insertion point only
    // if the same field stayed untouched. Never use this after opening a review window.
    return live && fieldOnly && activity?.intact == true && (now.fieldOnly || now.range?.length==0)
  }
  // A native setter addresses the saved element directly and leaves the user's new
  // window in front. Never synthesize a paste to a background window or unidentified chat.
  private func pinnedEditor() -> Self? {
    guard editable, !IsSecureEventInputEnabled(), Access.insertText.granted,
          let element, let window,
          let windows=Self.attr(AXUIElementCreateApplication(pid),kAXWindowsAttribute) as? [AXUIElement],
          windows.contains(where:{ CFEqual($0,window) }) else {return nil}
    let pinned=Self.inspectEditor(in:pid,pinned:element)
    return sameEditor(as:pinned) ? pinned : nil
  }
  private func needsOriginalField() -> Bool {
    guard editable else {return false}
    if NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {return true}
    guard let now=Self.capture(expected:pid) else {return true}
    return !sameEditor(as:now)
  }
  private func returnToOriginal(_ text:String, complete:@escaping(InsertOutcome)->Void) {
    guard Access.insertText.granted, !IsSecureEventInputEnabled(), let element, let window,
          let app=NSRunningApplication(processIdentifier:pid),
          let windows=Self.attr(AXUIElementCreateApplication(pid),kAXWindowsAttribute) as? [AXUIElement],
          windows.contains(where:{CFEqual(window,$0)}) else {complete(.moved);return}
    if !inWebEditor, let pinned=pinnedEditor(), sameCursor(as:pinned,live:false),
       Self.canSet(element,kAXSelectedTextAttribute) {
      let outcome=write(text,live:false,pinnedNative:true)
      if !outcome.canChooseField {complete(outcome);return}
    }
    // Restore the saved window, tab and field in that order. Every write still
    // requires a fresh match of the original document, element and selection.
    let initialApp=NSWorkspace.shared.frontmostApplication?.processIdentifier
    if initialApp == getpid() {NSApp.yieldActivation(to:app)}
    if initialApp != pid && !app.activate(options:[]) {complete(.moved);return}
    _ = AXUIElementPerformAction(window,kAXRaiseAction as CFString)
    var selectedTab=false, requestedFocus=false
    func attempt(_ remaining:Int) {
      let front=NSWorkspace.shared.frontmostApplication?.processIdentifier
      guard !IsSecureEventInputEnabled(), front==nil || front==initialApp || front==pid else {complete(.moved);return}
      if front==pid, let active=Self.elementAttr(AXUIElementCreateApplication(pid),kAXFocusedWindowAttribute), CFEqual(active,window) {
        if let tab=browserTab, (Self.attr(tab,kAXValueAttribute) as? NSNumber)?.boolValue == false {
          if !selectedTab {
            guard ResponderPaste.isWithin(tab,ancestor:window),
                  AXUIElementPerformAction(tab,kAXPressAction as CFString) == .success else {complete(.moved);return}
            selectedTab=true
          }
        } else if let now=Self.capture(expected:pid),sameCursor(as:now,live:false) {
          complete(write(text,live:false,follow:false));return
        } else if !requestedFocus, let original=pinnedEditor() {
          guard sameEditor(as:original) else {complete(.moved);return}
          requestedFocus=true
          _ = AXUIElementSetAttributeValue(element,kAXFocusedAttribute as CFString,kCFBooleanTrue)
        }
      }
      guard remaining>0 else {complete(.moved);return}
      DispatchQueue.main.asyncAfter(deadline:.now()+0.05){attempt(remaining-1)}
    }
    attempt(12)
  }
  func insertReviewed(_ text: String, complete: @escaping (InsertOutcome) -> Void) {
    if responder != nil || fieldOnly {insertLive(text,complete:complete);return}
    if inWebEditor, document == nil {
      guard uninterruptedWebField else {complete(.moved);return}
      settleField {complete(uninterruptedWebField ? write(text,live:true) : .moved)};return
    }
    guard Access.insertText.granted else {complete(.permission);return}
    guard editable else {complete(retainedOutcome);return}
    if needsOriginalField() {returnToOriginal(text,complete:complete);return}
    settleField {complete(write(text,live:false))}
  }
  private var responderIntact:Bool {
    activity?.intact == true || (responder?.hasIdentifiedCaret == true && activity?.sameApplication == true)
  }
  private func settleField(_ ready:@escaping()->Void) {
    func inspect(_ left:Int) {
      guard left>0,let original=window,NSWorkspace.shared.frontmostApplication?.processIdentifier==pid,
            let now=Self.capture(expected:pid), !now.protected,
            now.field == .unknown || (sameEditor(as:now) && !now.canInsertLive),
            now.window.map({CFEqual(original,$0)}) ?? true else {ready();return}
      DispatchQueue.main.asyncAfter(deadline:.now()+0.05){inspect(left-1)}
    };inspect(5)
  }
  func insertLive(_ text:String, complete:@escaping(InsertOutcome)->Void) {
    if let responder {responder.whenReady(while:{self.responderIntact}) {complete(self.insert(text))};return}
    if needsOriginalField() {returnToOriginal(text,complete:complete);return}
    guard canInsertLive else {complete(insert(text));return}
    settleField {complete(self.insert(text))}
  }
  func insert(_ text: String) -> InsertOutcome {
    defer {stopObserving()}
    if activity?.sameApplication == false && !editable {return .moved}
    if let responder {
      return responder.insert(text) {responderIntact}
    }
    return write(text, live: true)
  }
  private func write(_ text:String,live:Bool,pinnedNative:Bool=false,follow:Bool=true)->InsertOutcome {
    guard !text.isEmpty else { return .available }
    if IsSecureEventInputEnabled() { return .secure }
    if protected { return .secure }
    guard Access.insertText.granted else {return .permission};guard live ? canInsertLive : editable, let old = element else { return retainedOutcome }
    func currentEditor()->Self? {pinnedNative ? pinnedEditor() : Self.capture(expected:pid)}
    guard let now = currentEditor() else { return .moved }
    if now.protected { return .secure }
    guard sameCursor(as:now,live:live,follow:follow && !pinnedNative) else { return .moved }
    // Paste invokes the normal editing transaction in web fields (including input events
    // and undo). Never send Return, replace AXValue or paste blindly into a terminal.
    func observe(_ e:AXUIElement,_ r:CFRange,_ count:Int?)->String? {
      Self.observedRun(r,count:count,ranged:{Self.slice(e,r)},whole:{Self.attr(e,kAXValueAttribute) as? String})
    }
    let evidence=InsertionEvidence(count:now.originalLength,selection:now.range,text:text) {observe(old,$0,now.originalLength)}
    func awaitingReceipt(_ fallback: InsertOutcome)->InsertOutcome {
      var out=fallback
      guard evidence != nil || now.range?.length == 0 else {return out}
      out.readBack={
        guard let active=currentEditor(), now.sameEditor(as:active), let e=active.element else {return nil}
        if now.originalLength == nil || active.originalLength == nil {
          guard InsertionEvidence.advanced(from:now.range,to:active.range,text:text,read:{observe(e,$0,active.originalLength)}),
                let start=now.range?.location else {return nil}
          var confirmed=InsertOutcome.inserted
          if let count=active.originalLength ?? (start == 0 ? text.utf16.count : nil) {
            confirmed.passage=Passage.verified(target:now,document:now.document,start:start,text:text,count:count)
          }
          return confirmed
        }
        guard let evidence, let count=active.originalLength,
              let match=evidence.match(count:count,selection:active.range,read:{observe(e,$0,count)}) else {return nil}
        var confirmed=InsertOutcome.inserted
        if !now.inWebEditor || now.document != nil {
          confirmed.passage=Passage.verified(target:now,document:now.document,start:match == .wholeField ? 0 : evidence.selection.location,text:text,count:count)
        }
        return confirmed
      };return out
    }
    var insertionPoint=now; insertionPoint.activity=activity
    func stillAtInsertion()->Bool {currentEditor().map{insertionPoint.sameCursor(as:$0,live:live)} ?? false}
    if !now.inWebEditor, !fieldOnly, Self.canSet(old, kAXSelectedTextAttribute) {
      guard stillAtInsertion() else {return .moved}
      let write=AXUIElementSetAttributeValue(old,kAXSelectedTextAttribute as CFString,text as CFString)
      if write == .success {return awaitingReceipt(.handedOff)}
      // Some apps advertise a setter that they explicitly don't implement. Try paste only
      // for those replies; a timed-out write might already have inserted the whole text.
      guard write == .attributeUnsupported || write == .notImplemented else {return Access.insertText.granted ? awaitingReceipt(.unconfirmed) : .permission}
    }
    if pinnedNative {return .moved}
    let posted = paste(text,stillHere:stillAtInsertion)
    guard !posted.keep else { return posted }
    return awaitingReceipt(posted)
  }
  private func paste(_ text:String, stillHere:()->Bool) -> InsertOutcome {
    PasteShortcut.send(text, to: pid) { stillHere() ? nil : .moved }
  }
}

// Only an acknowledged insertion can mint a receipt. Web pages must expose both the same
// accessibility document and URL fingerprint. Nothing about the target is persisted.
extension InputTarget {
  private static func length(_ e: AXUIElement) -> Int? { (attr(e, kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue }
  private static func slice(_ e: AXUIElement, _ r: CFRange) -> String? {
    var r = r, v: CFTypeRef?
    guard let value = AXValueCreate(.cfRange, &r),
      AXUIElementCopyParameterizedAttributeValue(e, kAXStringForRangeParameterizedAttribute as CFString, value, &v) == .success
    else { return nil }
    return v as? String
  }
  private static func select(_ r: CFRange, in e: AXUIElement) -> Bool {
    var r = r
    guard let v = AXValueCreate(.cfRange, &r) else { return false }
    return AXUIElementSetAttributeValue(e, kAXSelectedTextRangeAttribute as CFString, v) == .success
  }
  struct Passage {
    enum Write { case replaced, changed, unconfirmed }
    fileprivate let target: InputTarget, document: Document?, start: Int
    fileprivate var text: String, count: Int
    func covers(_ original: String) -> Bool { text.utf16.elementsEqual(original.utf16) }
    var appName: String { NSRunningApplication(processIdentifier: target.pid)?.localizedName ?? "原应用" }
    private var range: CFRange { CFRange(location: start, length: text.utf16.count) }
    private var caret: CFRange { CFRange(location: start + range.length, length: 0) }
    fileprivate static func verified(target: InputTarget, document: Document?, start: Int, text: String, count: Int) -> Self? {
      guard !target.inWebEditor || document != nil else {return nil}
      let receipt = Self(target: target, document: document, start: start, text: text, count: count)
      guard let e = target.element, InputTarget.canSet(e, kAXSelectedTextRangeAttribute),
        receipt.matches(selection:receipt.caret) else { return nil }
      return receipt
    }
    private func acknowledged()->Bool {
      if matches(selection:caret) {return true}
      // Some native editors select the newly inserted run. Collapse only that verified run.
      guard matches(selection:range), let e=target.element, InputTarget.select(caret,in:e) else {return false}
      return matches(selection:caret)
    }
    private func matches(selection:CFRange)->Bool {
      verifiedSelection().map{$0.location==selection.location && $0.length==selection.length} == true
    }
    // The checked passage, not the user's current caret, identifies a revision. Validate its
    // editor, document, extent and verbatim text before selecting anything for replacement.
    private func verifiedSelection() -> CFRange? {
      guard Access.insertText.granted, let e = target.element, let w = target.window,
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier, front == target.pid || front == getpid() else { return nil }
      let now = InputTarget.focused(in: target.pid)
      guard now.editable, !now.protected, let el = now.element, CFEqual(el,e), let win = now.window, CFEqual(win,w),
        now.document == document, let selected = now.range, selected.location >= 0, selected.length >= 0, selected.location <= count, selected.length <= count-selected.location,
        now.originalLength == count || (now.originalLength == nil && range.location == 0 && range.length == count)
      else { return nil }
      let actual: String?
      if now.originalLength == nil {
        guard count <= 16_384 else { return nil }
        actual=InputTarget.attr(e,kAXValueAttribute) as? String
      } else {
        actual=InputTarget.observedRun(range,count:count,ranged:{InputTarget.slice(e,range)},
                                        whole:{InputTarget.attr(e,kAXValueAttribute) as? String})
      }
      return actual?.utf16.elementsEqual(text.utf16) == true ? selected : nil
    }
    static func mappedCaret(_ point:Int,start:Int,oldLength:Int,replacement:String)->Int {
      let end=start+oldLength, n=(replacement as NSString).length
      if point>=end {return point-oldLength+n}; if point<=start {return point}
      let offset=min(point-start,n)
      return offset==n ? start+n : start+(replacement as NSString).rangeOfComposedCharacterSequence(at:offset).location
    }
    private func restoreSelection(_ prior:CFRange,oldLength:Int) {
      let location=Self.mappedCaret(prior.location,start:start,oldLength:oldLength,replacement:text)
      let end=Self.mappedCaret(prior.location+prior.length,start:start,oldLength:oldLength,replacement:text)
      guard location>=0,end>=location,end<=count,let e=target.element,matches(selection:caret),
            location != caret.location || end != location else{return}
      _=InputTarget.select(CFRange(location:location,length:end-location),in:e)
    }
    func replace(with value:String, complete:@escaping(Write,Self?)->Void) {
      guard target.inWebEditor || target.element.map({!InputTarget.canSet($0,kAXSelectedTextAttribute)}) == true else {
        var updated=self;let result=updated.replaceNative(with:value);complete(result,result == .replaced ? updated : nil);return
      }
      // Use a real paste for web-based editors so their draft state and undo history receive
      // the change. Never reactivate a background tab or send a second paste if a read lags.
      func atFront()->Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier==target.pid }
      guard !value.isEmpty,atFront(),let prior=verifiedSelection(),let e=target.element,InputTarget.select(range,in:e) else {complete(.changed,nil);return}
      guard !target.paste(value,stillHere:{atFront() && self.matches(selection:self.range)}).keep else {
        if atFront(),matches(selection:range) {_=InputTarget.select(prior,in:e)}; complete(.changed,nil);return
      }
      let updated=Self(target:target,document:document,start:start,text:value,count:count-range.length+value.utf16.count)
      var pending=InsertOutcome.unconfirmed
      pending.readBack={
        guard atFront(),updated.acknowledged() else {return nil}; var out=InsertOutcome.inserted;out.passage=updated;return out
      };pending.resolved { answer in
        answer.passage?.restoreSelection(prior,oldLength:self.range.length)
        complete(answer.passage == nil ? .unconfirmed : .replaced,answer.passage)
      }
    }
    private mutating func replaceNative(with value: String) -> Write {
      guard !value.isEmpty, let prior=verifiedSelection(), let e = target.element,
        InputTarget.canSet(e, kAXSelectedTextAttribute), InputTarget.select(range, in: e) else { return .changed }
      // Read back the selection, text and owner after selecting. Never set the whole document,
      // search for an occurrence, send keystrokes, or write into an arbitrary current selection.
      guard matches(selection: range), let selected = InputTarget.attr(e, kAXSelectedTextAttribute) as? String,
        selected.utf16.elementsEqual(text.utf16) else {
        if matches(selection: range) { _ = InputTarget.select(prior, in: e) }; return .changed
      }
      let status = AXUIElementSetAttributeValue(e, kAXSelectedTextAttribute as CFString, value as CFString)
      let updated = Self(target: target, document: document, start: start, text: value, count: count-range.length+value.utf16.count)
      guard status == .success, updated.acknowledged() else { return .unconfirmed }
      updated.restoreSelection(prior,oldLength:range.length)
      text = value; count = updated.count
      return .replaced
    }
  }
}
