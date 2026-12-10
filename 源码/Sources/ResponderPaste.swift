import AppKit
import ApplicationServices
import Carbon
import CryptoKit

// A private drawing surface can be the first responder without publishing its text.
// Bind it at key-down. Only inspect focus metadata, never AXValue, selected text,
// descendants, menu items or window titles in these applications.
final class ResponderPaste {
  enum Binding { case ready(ResponderPaste), opening(window:AXUIElement, focus:AXUIElement), protected, unavailable }
  private struct Anchor {
    let window: AXUIElement, focus: AXUIElement, caret: CFRange?
    var privateSurface = false
    var composerStamp: Data? = nil
    func matches(_ other: Self, follow:Bool=false) -> Bool {
      guard privateSurface == other.privateSurface, composerStamp == other.composerStamp, CFEqual(window, other.window), CFEqual(focus, other.focus) else { return false }
      guard let caret else { return other.caret.map { $0.length == 0 } ?? true }
      return other.caret.map { caret.length == 0 && $0.length == 0 && ($0.location == caret.location || (follow && !privateSurface)) } == true
    }
  }
  private enum Snapshot { case ready(Anchor), opening(window:AXUIElement, focus:AXUIElement), protected, unavailable }
  private let owner: pid_t, app: AXUIElement, initial: Anchor
  private var used = false, moved = false, observer: AXObserver?
  let privateComposer:Bool
  private let muse:Bool
  var hasIdentifiedCaret:Bool {!initial.privateSurface && initial.caret?.length == 0}
  var window: AXUIElement { initial.window }
  var sameChosenCaret:Bool {
    guard !used, !moved, hasIdentifiedCaret, case let .ready(now)=Self.snapshot(app,owner,privateComposer:privateComposer,muse:muse) else {return false}
    return initial.matches(now)
  }
  func belongs(to window:AXUIElement, openingFocus:AXUIElement?) -> Bool {
    guard CFEqual(initial.window,window) else {return false}
    guard let openingFocus else {return hasIdentifiedCaret}
    if CFEqual(initial.focus,openingFocus) {return true}
    // A window can publish its actual editor one notification after it publishes focus.
    // Never substitute a sibling or turn an unknown control into an opaque paste target.
    return hasIdentifiedCaret && Self.isWithin(initial.focus,ancestor:openingFocus)
  }
  private init(_ pid: pid_t, _ application: AXUIElement, _ anchor: Anchor, privateComposer:Bool,muse:Bool) {
    self.privateComposer=privateComposer;self.muse=muse
    owner = pid; app = application; initial = anchor
  }

  private static func element(_ node: AXUIElement, _ name: String) -> AXUIElement? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, name as CFString, &v) == .success,
          let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }
  private static let keys = [kAXRoleAttribute, kAXSubroleAttribute,
    NSAccessibility.Attribute.containsProtectedContent.rawValue, "AXProtectedContent", kAXEnabledAttribute,
    "AXReadOnly", kAXModalAttribute, kAXParentAttribute] as CFArray
  private static let excludedRoles: Set<String> = [kAXMenuRole, kAXMenuBarRole, kAXMenuItemRole, kAXSheetRole,
    "AXToolbar", kAXPopUpButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, "AXLink", "AXRow", "AXCell"]
  private static let textRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"]
  private static let nonEditors: Set<String> = [kAXListRole, kAXTableRole, kAXOutlineRole, kAXStaticTextRole,
    kAXImageRole, kAXWindowRole, kAXApplicationRole]
  private static let containerRoles: Set<String> = [kAXApplicationRole, kAXWindowRole, kAXGroupRole, kAXScrollAreaRole, "AXWebArea"]
  static func allowsPrivateSurface(role:String, privateComposer:Bool, hasPress:Bool?) -> Bool {
    guard privateComposer else {return false}
    return role==kAXWindowRole || ([kAXGroupRole,kAXScrollAreaRole].contains(role) && hasPress==false)
  }
  private static func attribute(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, name as CFString, &value) == .success else { return nil }
    return value
  }
  static func focusedDescendant(_ node: AXUIElement) -> AXUIElement {
    var current = node
    for _ in 0..<12 {
      guard let role = attribute(current, kAXRoleAttribute) as? String, containerRoles.contains(role),
            let next = element(current, kAXFocusedUIElementAttribute), !CFEqual(next, current) else { break }
      current = next
    }
    return current
  }
  static func isWithin(_ element:AXUIElement,ancestor:AXUIElement)->Bool {
    var node:AXUIElement?=element
    for _ in 0..<64 {
      guard let current=node else {return false};if CFEqual(current,ancestor) {return true}
      node=Self.element(current,kAXParentAttribute)
    };return false
  }
  // Unsupported optional attributes are normal; a timed-out protection check is not.
  private static func usable(_ value: AnyObject) -> Bool {
    guard CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError else { return true }
    var error = AXError.success
    return AXValueGetValue(value as! AXValue, .axError, &error) && [.attributeUnsupported, .noValue, .notImplemented].contains(error)
  }
  // A custom surface can report AXButton or AXGroup while acting as a text editor.
  // A missing press action or a familiar app name is not evidence of editability.
  private static func bind(_ focus: AXUIElement, role: String, window: AXUIElement, privateComposer: Bool) -> Snapshot {
    // A window-only client routes Paste to its own first responder. Never widen this
    // to arbitrary windows, identifiable controls, modal sheets or secure input.
    if allowsPrivateSurface(role:role,privateComposer:privateComposer,hasPress:nil) { return .ready(Anchor(window: window, focus: focus, caret: nil, privateSurface: true)) }
    guard !nonEditors.contains(role) else { return .unavailable }
    let attributes = [kAXSelectedTextRangeAttribute, kAXIsEditableAttribute, "AXEditable"] as CFArray
    var reply: CFArray?
    let response=AXUIElementCopyMultipleAttributeValues(focus, attributes, [], &reply)
    if response == .cannotComplete {return .opening(window:window,focus:focus)}
    guard response == .success,
          let v = reply as? [AnyObject], v.count == 3, v.allSatisfy(usable) else { return .unavailable }
    let flags = v[1...2].compactMap { ($0 as? NSNumber)?.boolValue }
    guard !flags.contains(false) else { return .unavailable }
    var caret: CFRange?
    if CFGetTypeID(v[0]) == AXValueGetTypeID(), AXValueGetType(v[0] as! AXValue) != .axError {
      var r = CFRange()
      guard AXValueGetValue(v[0] as! AXValue, .cfRange, &r) else { return .unavailable }
      if r.location != kCFNotFound && r.location != NSNotFound {
        guard r.location >= 0, r.length >= 0, r.length < NSNotFound - r.location else { return .unavailable }
        caret = r
      } else if r.length != 0 { return .unavailable }
    }
    if !textRoles.contains(role) && !flags.contains(true) {
      var writable = DarwinBoolean(false)
      let replacesText = AXUIElementIsAttributeSettable(focus, kAXSelectedTextAttribute as CFString, &writable) == .success && writable.boolValue
      if !replacesText && caret == nil {
        guard privateComposer, [kAXGroupRole,kAXScrollAreaRole].contains(role) else { return .unavailable }
        var actions: CFArray?
        let result = AXUIElementCopyActionNames(focus, &actions)
        let press:Bool? = result == .actionUnsupported || result == .notImplemented ? false : result == .success ? (actions as? [String])?.contains(kAXPressAction) : nil
        guard allowsPrivateSurface(role:role,privateComposer:privateComposer,hasPress:press) else {return .unavailable}
        return .ready(Anchor(window: window, focus: focus, caret: nil, privateSurface: true))
      }
      if role == kAXButtonRole && !replacesText {
        var actions: CFArray?
        guard AXUIElementCopyActionNames(focus, &actions) == .success, let names = actions as? [String],
              !names.contains(kAXPressAction) else { return .unavailable }
      }
    }
    return .ready(Anchor(window: window, focus: focus, caret: caret))
  }
  private static func activeWindow(_ app:AXUIElement,privateComposer:Bool)->AXUIElement? {
    var v:CFTypeRef?
    let result=AXUIElementCopyAttributeValue(app,kAXFocusedWindowAttribute as CFString,&v)
    if result == .success, let v,CFGetTypeID(v)==AXUIElementGetTypeID() {return (v as! AXUIElement)}
    // Some clients expose only their main window. Do not choose between two windows,
    // or substitute the main window when the original focus query merely timed out.
    var count=0
    guard privateComposer,[.noValue,.attributeUnsupported,.notImplemented].contains(result),
      AXUIElementGetAttributeValueCount(app,kAXWindowsAttribute as CFString,&count) == .success,count==1,
      let main=element(app,kAXMainWindowAttribute),
      let minimized=attribute(main,kAXMinimizedAttribute) as? NSNumber,!minimized.boolValue else {return nil}
    return main
  }
  private static func snapshot(_ app: AXUIElement, _ pid: pid_t, privateComposer: Bool, muse:Bool) -> Snapshot {
    guard !IsSecureEventInputEnabled() else { return .protected }
    guard pid > 0, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          let window = activeWindow(app,privateComposer:privateComposer) else { return .unavailable }
    // The app can report its canvas as a window while the system reports the actual
    // focused control. Prefer specific focus, including password fields and buttons.
    var choices = [AXUIElement](), missingOnly = true
    for node in [AXUIElementCreateSystemWide(), app, window] {
      var value: CFTypeRef?
      let reply = AXUIElementCopyAttributeValue(node,kAXFocusedUIElementAttribute as CFString,&value)
      if [.noValue,.attributeUnsupported,.notImplemented].contains(reply) { continue }
      guard reply == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { missingOnly=false;continue }
      let e=value as! AXUIElement; var owner:pid_t=0
      guard AXUIElementGetPid(e,&owner) == .success, owner==pid else { missingOnly=false;continue }
      if !choices.contains(where:{CFEqual($0,e)}) {choices.append(e)}
    }
    let resolved = choices.map(focusedDescendant)
    let specifics = resolved.filter { item in
      var v: CFTypeRef?
      return AXUIElementCopyAttributeValue(item, kAXRoleAttribute as CFString, &v) == .success
        && (v as? String).map { !containerRoles.contains($0) } == true
    }
    if let first=specifics.first, specifics.contains(where:{!CFEqual($0,first)}) {return .unavailable}
    let opaque = privateComposer && missingOnly
    let focus = specifics.first ?? resolved.first(where: { !CFEqual($0,app) && !CFEqual($0,window) }) ?? window
    var node = focus, focusRole = "", eligible = true
    for depth in 0..<40 {
      var reply: CFArray?
      let response=AXUIElementCopyMultipleAttributeValues(node, keys, [], &reply)
      if response == .cannotComplete {return .opening(window:window,focus:focus)}
      guard response == .success,
            let v = reply as? [AnyObject], v.count == 8, let role = v[0] as? String,
            v[1...6].allSatisfy(usable) else { return .unavailable }
      let subrole = v[1] as? String ?? ""
      if [role, subrole].contains(where: { $0.localizedCaseInsensitiveContains("secure") || $0.localizedCaseInsensitiveContains("password") })
        || (v[2] as? NSNumber)?.boolValue == true || (v[3] as? NSNumber)?.boolValue == true { return .protected }
      if (v[4] as? NSNumber)?.boolValue == false || (v[5] as? NSNumber)?.boolValue == true
        || (v[6] as? NSNumber)?.boolValue == true || excludedRoles.contains(role) { eligible = false }
      if depth == 0 { focusRole = role }
      if CFEqual(node, window) {
        guard eligible, role == kAXWindowRole, subrole == kAXStandardWindowSubrole || subrole.isEmpty,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return .unavailable }
        if muse, let stamp=museComposer(focus,role:focusRole) {
          return .ready(Anchor(window:window,focus:focus,caret:nil,privateSurface:true,composerStamp:stamp))
        }
        return bind(focus, role: focusRole, window: window, privateComposer: opaque)
      }
      guard role != kAXWindowRole, CFGetTypeID(v[7]) == AXUIElementGetTypeID() else { return .unavailable }
      node = v[7] as! AXUIElement
    }
    return .unavailable
  }
  // Muse surfaces its focused chat composer as an AXButton with no selection API.
  // Limit ordinary Paste to that specific focused control and the same Muse document.
  private static func museComposer(_ focus:AXUIElement, role:String) -> Data? {
    guard role == kAXButtonRole, let label=attribute(focus,kAXTitleAttribute) as? String,
          label.hasPrefix("Message in ") else {return nil}
    var node=focus
    for _ in 0..<12 {
      if attribute(node,kAXRoleAttribute) as? String == "AXWebArea" {
        guard let raw=attribute(node,kAXURLAttribute),
              let url=(raw as? URL) ?? (raw as? String).flatMap(URL.init(string:)),
              url.host?.lowercased() == "muse.ai" else {return nil}
        // The label includes transient button text. The focused element and document
        // identify the composer independently of its empty/nonempty presentation.
        return Data(SHA256.hash(data:Data(url.absoluteString.utf8)))
      }
      guard let parent=element(node,kAXParentAttribute) else {return nil}
      node=parent
    }
    return nil
  }
  static func capture(pid: pid_t, privateComposer: Bool, muse:Bool=false) -> Binding {
    guard pid > 0, Access.insertText.granted else { return .unavailable }
    let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.18)
    switch snapshot(app, pid, privateComposer: privateComposer,muse:muse) {
    case .ready(let anchor): return .ready(ResponderPaste(pid, app, anchor, privateComposer:privateComposer,muse:muse))
    case let .opening(window,focus): return .opening(window:window,focus:focus)
    case .protected: return .protected
    case .unavailable: return .unavailable
    }
  }
  func observe() {
    guard observer == nil else { return }
    var o: AXObserver?
    if AXObserverCreate(owner, { _, _, _, context in
      guard let context else { return }
      let selfRef = Unmanaged<ResponderPaste>.fromOpaque(context).takeUnretainedValue()
      // Focus notifications also accompany an accessory panel taking/releasing keyboard
      // focus. Recheck the binding instead of treating the notification as a new chat.
      switch ResponderPaste.snapshot(selfRef.app,selfRef.owner,privateComposer:selfRef.privateComposer,muse:selfRef.muse) {
      case .ready(let now): if !selfRef.initial.matches(now,follow:true) {selfRef.moved=true}
      case let .opening(w,_): if !CFEqual(w,selfRef.initial.window) {selfRef.moved=true}
      case .unavailable:
        // A missing AX reply is not evidence of a different field. Require fresh positive
        // identity at delivery; an actual window change still invalidates the binding.
        if let w=ResponderPaste.activeWindow(selfRef.app,privateComposer:selfRef.privateComposer), !CFEqual(w,selfRef.initial.window) {selfRef.moved=true}
      case .protected: selfRef.moved=true
      }
    }, &o) == .success, let o {
      observer = o
      for event in [kAXFocusedWindowChangedNotification, kAXFocusedUIElementChangedNotification] {
        _ = AXObserverAddNotification(o, app, event as CFString, Unmanaged.passUnretained(self).toOpaque())
      }
      CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
    }
  }
  deinit { if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) } }
  // Retry only reads of the captured responder. Once ready, pin that exact caret across
  // the pasteboard lease. A write that was already handed off is never repeated.
  func whenReady(while intact:@escaping()->Bool, _ ready:@escaping()->Void) {
    func settle(_ left:Int) {
      if left>0, !used, !moved, intact(), NSWorkspace.shared.frontmostApplication?.processIdentifier==owner {
        switch Self.snapshot(app,owner,privateComposer:privateComposer,muse:muse) {
        case .opening,.unavailable: DispatchQueue.main.asyncAfter(deadline:.now()+0.06){settle(left-1)};return
        default: break
        }
      };ready()
    };settle(5)
  }
  func insert(_ text: String, while intact: () -> Bool) -> InsertOutcome {
    guard !used, !text.isEmpty else {return .unavailable};used=true
    guard !moved,intact() else {return .moved}
    let pin:Anchor
    switch Self.snapshot(app,owner,privateComposer:privateComposer,muse:muse) {
    case .protected:return .secure
    case .ready(let now) where initial.matches(now,follow:true):pin=now
    default:return .moved
    }
    return PasteShortcut.send(text,to:owner) {
      guard intact(),!self.moved else {return .moved}
      switch Self.snapshot(self.app,self.owner,privateComposer:self.privateComposer,muse:self.muse) {
      case .protected:return .secure
      case .ready(let now) where pin.matches(now):return nil
      default:return .moved
      }
    }
  }
}

// One ordinary key equivalent, addressed to one process. No global keyboard event,
// Return, menu traversal, or second attempt if the client ignores the paste.
struct PasteShortcut {
  let down: CGEvent, up: CGEvent
  init?() {
    // Command shortcuts follow the active command layout, not necessarily a US keyboard.
    func pasteKey(_ source:TISInputSource?) -> CGKeyCode? {
      guard let source,let data=TISGetInputSourceProperty(source,kTISPropertyUnicodeKeyLayoutData),
        let bytes=CFDataGetBytePtr(Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()) else {return nil}
      defer {withExtendedLifetime(source){}}
      let layout=UnsafeRawPointer(bytes).assumingMemoryBound(to:UCKeyboardLayout.self)
      let type = UInt32(LMGetKbdType())
      func isV(_ code: UInt16) -> Bool {
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        return UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), type,
                              OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars) == noErr
          && length == 1 && (chars[0] == 118 || chars[0] == 86)
      }
      let ansi = UInt16(kVK_ANSI_V)
      return isV(ansi) ? ansi : (UInt16(0)..<UInt16(128)).first(where: isV)
    }
    guard let key=pasteKey(TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()) ?? pasteKey(TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()),
          let events = CGEventSource(stateID: .combinedSessionState),
          let d = CGEvent(keyboardEventSource: events, virtualKey: key, keyDown: true),
          let u = CGEvent(keyboardEventSource: events, virtualKey: key, keyDown: false) else { return nil }
    down = d; up = u; down.flags = .maskCommand; up.flags = .maskCommand
  }
  func post(to pid: pid_t) { down.postToPid(pid); up.postToPid(pid) }

  static func send(_ text: String, to pid: pid_t, check: () -> InsertOutcome?) -> InsertOutcome {
    guard pid > 0, !text.isEmpty else { return .unavailable }
    guard Access.insertText.granted, CGPreflightPostEventAccess() else { return .permission }
    guard let shortcut = Self() else { return .unavailable }
    var rejected: InsertOutcome?
    let posted = PasteLease.shared.send(text, on: .general, stillHere: {
      rejected = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid ? check() : .moved
      if NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { rejected = .moved }
      return rejected == nil
    }) { shortcut.post(to: pid) }
    return posted ? .handedOff : (rejected ?? .clipboardBusy)
  }
}
