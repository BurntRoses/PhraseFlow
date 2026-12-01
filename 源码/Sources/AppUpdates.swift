import SwiftUI
import Sparkle

// Startup checks never activate another window or download an update. Sparkle owns verification, installation and relaunch.
@MainActor final class AppUpdates: NSObject, ObservableObject, SPUUserDriver, SPUUpdaterDelegate {
  enum Stage: Equatable { case idle, checking, current, found, fetching, preparing, ready, restarting, message(String) }
  @Published private(set) var stage: Stage = .idle
  @Published private(set) var fraction: Double?
  struct Release: Equatable {
    let version: String, build: String, bytes: UInt64, notes: String
    var delta = false
    var label: String { version }
    var package:String {delta ? "增量更新" : "完整更新"}
  }
  @Published private(set) var offer: Release?
  @Published var announceOffer = false
  @Published private(set) var downloaded: UInt64 = 0
  private(set) var quiet = false
  private weak var desk: Desk?
  private var engine: SPUUpdater?, authentic:Bool?, expected: UInt64 = 0, received: UInt64 = 0
  private var cancelAction: (() -> Void)?, decision: ((SPUUserUpdateChoice) -> Void)?, resumeInstall: ((SPUUserUpdateChoice) -> Void)?, retryQuit: (() -> Void)?
  private var offerStage: SPUUserUpdateStage = .notDownloaded
  private var restartWait: DispatchWorkItem?, requestedRelaunch=false
  private let defaults: UserDefaults
  init(_ desk: Desk, defaults: UserDefaults = .standard) { self.desk=desk; self.defaults=defaults }
  var canRestart: Bool {
    desk?.allowsUpdateRestart == true && NSApp?.modalWindow == nil && NSApp?.windows.contains(where:{$0.attachedSheet != nil}) != true
  }
  var installTitle: String {
    switch offerStage {case .installing: return "重启并更新"; case .downloaded: return "安装并重启"; default: return "下载并更新"}
  }
  static var installed: Release {
    let b=Bundle.main
    return Release(version:b.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "",build:b.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "",bytes:0,notes:b.object(forInfoDictionaryKey:"PhraseFlowReleaseNotes") as? String ?? "")
  }
  func needsHighlights(firstUse:Bool) -> Bool {
    let build=Self.installed.build
    guard !build.isEmpty else { return false }
    if firstUse { finishPermissionReminder(); defaults.set(build,forKey:"release.lastOpened"); return false }
    return defaults.string(forKey:"release.lastOpened") != build
  }
  func noteInstallation(_ instance:String?, firstUse:Bool, missingPermissions:Bool) {
    guard let instance else { return }
    let key="release.installation", old=defaults.string(forKey:key)
    guard old != instance else { return }; defaults.set(instance,forKey:key)
    // Different builds get their own check after What's New; a same-build reinstall does not.
    if old != nil, !firstUse, missingPermissions, defaults.string(forKey:"release.lastOpened") == Self.installed.build {
      defaults.set(Self.installed.build,forKey:"release.permissionsPending")
    }
  }
  // A relaunch from System Settings may interrupt this step. Store the unfinished page, never a grant.
  var needsPermissionReminder: Bool { defaults.string(forKey:"release.permissionsPending") == Self.installed.build }
  func sawHighlights(missingPermissions:Bool) {
    if missingPermissions {defaults.set(Self.installed.build,forKey:"release.permissionsPending")} else {finishPermissionReminder()}
    defaults.set(Self.installed.build,forKey:"release.lastOpened")
  }
  func finishPermissionReminder() { defaults.removeObject(forKey:"release.permissionsPending") }
  var hasBadge: Bool { offer != nil }
  var busy:Bool { [.fetching,.preparing,.ready,.restarting].contains(stage) }
  func check(quiet:Bool = false) {
    guard stage == .idle || stage == .current || { if case .message = stage { return true }; return false }() else { return }
    self.quiet=quiet
    guard let installed=Installation.updateBundle() else {
      stage = quiet ? .idle : .message("请从访达的“应用程序”打开如流，再检查更新。");return
    }
    if engine == nil {
      // The physical installation is both the delta base and the relaunch destination.
      let e=SPUUpdater(hostBundle:installed,applicationBundle:installed,userDriver:self,delegate:self)
      do { try e.start() } catch { stage = quiet ? .idle : .message(error.localizedDescription); return }; engine=e
    }
    guard let engine, engine.canCheckForUpdates else { return }
    authentic=nil; stage = .checking; engine.checkForUpdates()
  }
  func install() {
    guard stage == .found, canRestart, let f=decision else { return }
    guard Installation.updateBundle() != nil else {
      clear(); stage = .message("安装位置已变化。请从“应用程序”重新打开如流。"); f(.dismiss);return
    }
    quiet=false; decision=nil; expected=offer?.bytes ?? 0; received=0; downloaded=0; fraction=expected > 0 ? 0:nil
    if offerStage == .installing { markRestarting() }
    else { stage = offerStage == .downloaded ? .preparing : .fetching }
    f(.install)
  }
  func ignore() {
    guard stage == .found,let offer,let f=decision else {return}
    defaults.set(offer.build,forKey:"release.ignored"); clear(); stage = .idle; f(.skip)
  }
  func restart() {
    guard stage == .ready, canRestart else { return }
    guard resumeInstall != nil || retryQuit != nil || requestedRelaunch else {return}
    markRestarting()
    if let f=resumeInstall { resumeInstall=nil; f(.install) }
    else if let retryQuit { retryQuit() }
    else { NSApp.terminate(nil) } // Sparkle already accepted installation on exit. Never force-quit.
  }
  private func markRestarting() {
    requestedRelaunch=true; desk?.restartingForUpdate=true; stage = .restarting
    restartWait?.cancel()
    let wait=DispatchWorkItem { [weak self] in self?.allowRestartRetry() }; restartWait=wait
    DispatchQueue.main.asyncAfter(deadline:.now()+5,execute:wait)
  }
  func allowRestartRetry() {
    guard stage == .restarting, requestedRelaunch else {return}
    restartWait?.cancel();restartWait=nil;desk?.restartingForUpdate=false;stage = .ready
  }
  func cancel() {
    if let f=decision { clear(); stage = .idle; f(.dismiss) }
    else if let f=cancelAction { clear(); stage = .idle; f() }
  }
  private func clear() { restartWait?.cancel();restartWait=nil;requestedRelaunch=false;offerStage = .notDownloaded;offer=nil;announceOffer=false;decision=nil;cancelAction=nil;resumeInstall=nil;retryQuit=nil;fraction=nil;desk?.restartingForUpdate=false }
  nonisolated static func trustedAsset(_ url:URL?, delta:Bool=false, from:String="", to:String="") -> Bool {
    guard let url, let parts=URLComponents(url:url,resolvingAgainstBaseURL:false), parts.scheme == "https", parts.host == "github.com",
          parts.user == nil,parts.password == nil,parts.port == nil,parts.query == nil,parts.fragment == nil else {return false}
    let path=parts.percentEncodedPath.components(separatedBy:"/")
    guard path.count==7, path[0].isEmpty, path[1].lowercased() == "burntroses",
          ["phraseflow","shengru"].contains(path[2].lowercased()), path[3] == "releases", path[4] == "download",
          path[5].range(of:#"^v[0-9]+(\.[0-9]+){2}$"#,options:.regularExpression) != nil else {return false}
    if !delta {return ["PhraseFlow.dmg","Shengru.dmg","Shengru.zip"].contains(path[6])}
    guard let a=UInt64(from),let b=UInt64(to),a<b,String(a)==from,String(b)==to else {return false}
    return path[6] == "PhraseFlow-\(from)-\(to).delta"
  }
  private var allowedFull=[String:URL]()
  func updater(_ updater:SPUUpdater,didFinishLoading appcast:SUAppcast) {
    authentic=appcast.signingValidationStatus == .succeeded; allowedFull.removeAll()
    guard authentic == true else {return}
    for item in appcast.items where item.signingValidationStatus == .succeeded && Self.trustedAsset(item.fileURL) && item.installationType == "application" {allowedFull[item.versionString]=item.fileURL}
  }
  func updaterShouldPromptForPermissionToCheck(forUpdates updater:SPUUpdater) -> Bool { false }
  func updater(_ updater:SPUUpdater, shouldDownloadReleaseNotesForUpdate item:SUAppcastItem) -> Bool { false }
  func show(_ request:SPUUpdatePermissionRequest,reply:@escaping(SUUpdatePermissionResponse)->Void) { reply(SUUpdatePermissionResponse(automaticUpdateChecks:false,sendSystemProfile:false)) }
  func showUserInitiatedUpdateCheck(cancellation:@escaping()->Void) { cancelAction=cancellation; stage = .checking }
  // On a resumed install Sparkle hands back the original item and its validated feed status;
  // there is no new didFinishLoading callback. An explicitly failed feed is never accepted.
  static func acceptsSignature(feed:Bool?, signedItem:Bool, stage:SPUUserUpdateStage)->Bool {
    signedItem && (feed == true || (feed == nil && (stage == .downloaded || stage == .installing)))
  }
  func showUpdateFound(with item:SUAppcastItem,state:SPUUserUpdateState,reply:@escaping(SPUUserUpdateChoice)->Void) {
    cancelAction=nil
    guard Self.acceptsSignature(feed:authentic,signedItem:item.signingValidationStatus == .succeeded,stage:state.stage), !item.isInformationOnlyUpdate, Self.trustedAsset(item.fileURL,delta:item.isDeltaUpdate,from:Self.installed.build,to:item.versionString),
          (!item.isDeltaUpdate || authentic == nil && state.stage != .notDownloaded || allowedFull[item.versionString] != nil), item.installationType == "application" else { stage = .message("更新来源未通过验证，未安装。"); reply(.dismiss); return }
    if quiet && defaults.string(forKey:"release.ignored") == item.versionString { clear();stage = .idle;reply(.dismiss);return }
    offer=Self.release(item)
    decision=reply; offerStage=state.stage; stage = .found; announceOffer=quiet
  }
  private static func release(_ item:SUAppcastItem)->Release {
    Release(version:item.displayVersionString,build:item.versionString,bytes:item.contentLength,notes:item.itemDescription?.trimmingCharacters(in:.whitespacesAndNewlines) ?? "",delta:item.isDeltaUpdate)
  }
  // Sparkle retries a failed patch with the signed parent enclosure, without a second offer.
  func updater(_ updater:SPUUpdater,willDownloadUpdate item:SUAppcastItem,with request:NSMutableURLRequest) {
    offer=Self.release(item)
  }
  func showUpdateReleaseNotes(with data:SPUDownloadData) {}
  func showUpdateReleaseNotesFailedToDownloadWithError(_ error:Error) {}
  func showUpdateNotFoundWithError(_ error:Error,acknowledgement:@escaping()->Void) {
    clear(); if quiet {stage = .idle;acknowledgement();return}; let why=(error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
    switch (authentic == true,why?.intValue) {
    case (false,_): stage = .message("未能验证更新列表，请稍后再试。")
    case (true,1),(true,2): stage = .current
    case (true,3),(true,4),(true,5): stage = .message("新版不适用于这台 Mac，当前版本可继续使用。")
    default: stage = .message("目前没有适用于这台 Mac 的更新。")
    }; acknowledgement()
  }
  func showUpdaterError(_ error:Error,acknowledgement:@escaping()->Void) { clear(); stage = quiet ? .idle : .message(error.localizedDescription); acknowledgement() }
  func showDownloadInitiated(cancellation:@escaping()->Void) {
    cancelAction=cancellation;stage = .fetching;received=0;downloaded=0;expected=offer?.bytes ?? 0;fraction=expected == 0 ? nil:0
  }
  func showDownloadDidReceiveExpectedContentLength(_ n:UInt64) { if n > 0 {expected=n} }
  func showDownloadDidReceiveData(ofLength n:UInt64) {
    received += n
    if received-downloaded >= 128*1024 || received >= expected || downloaded == 0 {
      downloaded=received
      if expected>0 {fraction=max(fraction ?? 0,min(1,Double(received)/Double(expected)))}
    }
  }
  func showDownloadDidStartExtractingUpdate() { cancelAction=nil;downloaded=received;fraction=0;stage = .preparing }
  func showExtractionReceivedProgress(_ v:Double) { if v.isFinite {fraction=max(fraction ?? 0,min(1,max(0,v)))} }
  func showReady(toInstallAndRelaunch reply:@escaping(SPUUserUpdateChoice)->Void) { resumeInstall=reply;stage = .ready; if canRestart { restart() } }
  func showInstallingUpdate(withApplicationTerminated terminated:Bool,retryTerminatingApplication retry:@escaping()->Void) {
    if !terminated { retryQuit=retry; if !requestedRelaunch {markRestarting()} }
    else { restartWait?.cancel();restartWait=nil }
  }
  func showUpdateInstalledAndRelaunched(_ relaunched:Bool,acknowledgement:@escaping()->Void) { clear();stage = .current; acknowledgement() }
  func dismissUpdateInstallation() {
    // Sparkle dismisses its UI after a cancelled or aborted session. Keep only terminal feedback.
    switch stage {case .current, .message: clear(); default: clear(); stage = .idle}
  }
  func updater(_ updater:SPUUpdater, didFinishUpdateCycleFor updateCheck:SPUUpdateCheck, error:Error?) {
    if busy || stage == .checking || stage == .found { clear(); stage = quiet ? .idle : error.map { .message($0.localizedDescription) } ?? .idle }
  }
}

struct UpdateDot: View {
  @ObservedObject var updates: AppUpdates
  var body:some View {
    if updates.hasBadge { Circle().fill(.orange).frame(width:7,height:7).allowsHitTesting(false).accessibilityLabel("有新版可用") }
  }
}

// Progress belongs to Settings, never to a sheet that can veto application termination.
struct UpdatePane: View {
  @ObservedObject var d:Desk
  @ObservedObject var updates:AppUpdates
  @ObservedObject private var models:ModelShelf
  init(d:Desk,updates:AppUpdates) { self.d=d;self.updates=updates;self.models=d.models }
  private func size(_ n:UInt64)->String { ByteCountFormatter.string(fromByteCount:Int64(clamping:n),countStyle:.file) }
  var body:some View {
    Surface(inset:Layout.inset,spacing:12) {
      HStack(spacing:12) {
        BrandBadge(size:48).overlay(alignment:.topTrailing){UpdateDot(updates:updates)}
        VStack(alignment:.leading,spacing:4) { PanelTitle(title:"如流 · PhraseFlow"); Text("已安装 \(AppUpdates.installed.label)").font(.callout).foregroundStyle(.secondary) }
        Spacer()
      }
      if let offer=updates.offer {
        Divider()
        HStack { Text("新版 \(offer.label)").font(.headline); Spacer(); if offer.bytes>0 {Text(offer.package + " · " + size(offer.bytes)).monospacedDigit().foregroundStyle(.secondary)} }
        if !offer.notes.isEmpty {Text(offer.notes).font(.callout).fixedSize(horizontal:false,vertical:true)}
      }
      if updates.stage == .fetching || updates.stage == .preparing {
        HStack { Text(updates.stage == .fetching ? "正在下载 · \(size(updates.downloaded))" : "正在准备安装"); Spacer(); if let f=updates.fraction {Text(f.formatted(.percent.precision(.fractionLength(0))))} }.font(.callout.monospacedDigit())
        ProgressView(value:updates.fraction).progressViewStyle(.linear)
      }
      if let message { Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
      HStack {
        if updates.stage == .found { Button("忽略此版本"){updates.ignore()}.deskAction() }
        Spacer()
        switch updates.stage {
        case .idle,.current,.message: Button("检查更新"){updates.check()}.deskAction(primary:true)
        case .checking,.fetching: Button("取消"){updates.cancel()}.deskAction()
        case .found: Button(updates.installTitle){updates.install()}.deskAction(primary:true).disabled(!updates.canRestart)
        case .ready: Button("重启并更新"){updates.restart()}.deskAction(primary:true).disabled(!updates.canRestart)
        case .preparing,.restarting: EmptyView()
        }
      }
    }
  }
  private var message:String? {
    switch updates.stage {
    case .checking:return "正在检查更新…"; case .current:return "已是最新版本。"
    case .found:return updates.canRestart ? nil:"完成当前听写、修改或模型安装后即可更新。"
    case .ready:return updates.canRestart ? "已准备好重启。":"更新已准备好，请先完成当前操作。"
    case .restarting:return "正在重启…";case .message(let s):return s;default:return nil
    }
  }
}
