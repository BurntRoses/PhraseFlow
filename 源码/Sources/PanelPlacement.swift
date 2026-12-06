import AppKit

// Each display can be in a different Space. Use window bounds and levels, not titles or pixels.
final class PanelSpace {
  private struct Layer { let frame:CGRect, level:Int, owner:pid_t, order:Int }
  private var sampled = -Double.infinity, sampledOwner:pid_t?, layers:[Layer]=[]
  private var panelOrder: [Int:Int]?
  func isMissingFromScreen(_ panel:NSWindow) -> Bool {
    guard let panelOrder else {return false}
    return panelOrder[panel.windowNumber] == nil
  }
  func isCovered(_ panel:NSWindow, on screen:NSScreen) -> Bool {
    guard let order=panelOrder?[panel.windowNumber], let top=NSScreen.screens.first?.frame.maxY else {return false}
    let frame=panel.frame
    let quartz=CGRect(x:frame.minX,y:top-frame.maxY,width:frame.width,height:frame.height)
    return layers.contains { $0.order < order && $0.frame.contains(quartz) && $0.frame.width >= screen.frame.width*0.36 && $0.frame.height >= screen.frame.height*0.72 }
  }
  func invalidate() { sampled = -.infinity }
  private func sample(owner:pid_t?=nil) {
    let now=ProcessInfo.processInfo.systemUptime
    // A take can outlive its original app. Resolve the current presenter separately
    // from the recipient that will eventually receive the dictated text.
    let active=NSWorkspace.shared.frontmostApplication
    let front=active?.activationPolicy == .regular && active?.processIdentifier != getpid()
      ? active?.processIdentifier : owner ?? active?.processIdentifier
    guard now-sampled>0.7 || sampledOwner != front else {return}; sampled=now;sampledOwner=front
    guard let rows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else {
      panelOrder = nil; layers = []; return
    }
    var own=[Int:Int]()
    layers=rows.enumerated().compactMap { order,r in
      guard let pid=r[kCGWindowOwnerPID as String] as? pid_t,
            (r[kCGWindowAlpha as String] as? Double ?? 1)>0 else {return nil}
      if pid==getpid() {
        if let number=r[kCGWindowNumber as String] as? Int { own[number]=order }
        return nil
      }
      guard let level=r[kCGWindowLayer as String] as? Int, level>=0, level<NSWindow.Level.screenSaver.rawValue-1,
            let box=r[kCGWindowBounds as String] as? NSDictionary,let frame=CGRect(dictionaryRepresentation:box) else {return nil}
      // A presentation surface can belong to a second application while the editor
      // retains keyboard focus. Exclude status items, menus and system overlays.
      if level>0 && pid != front {
        guard frame.width>=160,frame.height>=100,
              NSRunningApplication(processIdentifier:pid)?.activationPolicy == .regular else {return nil}
      }
      return Layer(frame:frame,level:level,owner:pid,order:order)
    }
    panelOrder=own
  }
  static func display(for rect:CGRect, screens:[NSScreen]=NSScreen.screens)->NSScreen? {
    guard let top=screens.first?.frame.maxY else {return nil}
    let cocoa=CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height)
    return screens.compactMap { s -> (NSScreen,CGFloat)? in
      let area=cocoa.intersection(s.frame);return area.isEmpty ? nil : (s,area.width*area.height)
    }.max{$0.1<$1.1}?.0
  }
  func foregroundDisplay()->NSScreen? {
    sample();return layers.first { $0.owner==sampledOwner && $0.frame.width>=160 && $0.frame.height>=100 }.flatMap{Self.display(for:$0.frame)}
  }
  func bounds(on screen:NSScreen,owner:pid_t?=nil,nativeFullScreen:NSRect?=nil) -> PanelBounds {
    sample(owner:owner)
    let f=screen.frame, top=NSScreen.screens.first?.frame.maxY ?? f.maxY
    let display=CGRect(x:f.minX,y:top-f.maxY,width:f.width,height:f.height)
    let inset=screen.safeAreaInsets, strip=max(inset.top,f.maxY-screen.visibleFrame.maxY)
    let full=nativeFullScreen==f || Self.coversDisplay(display,strip:strip,windows:layers.map(\.frame)) ||
      (NSScreen.screens.count==1 && NSApp.currentSystemPresentationOptions.contains(.fullScreen))
    // A title strip, letterboxing or a revealed Dock need not match the display pixel for pixel.
    let foregroundLevel=layers.filter { layer in
      let overlap=layer.frame.intersection(display)
      return overlap.width>=display.width*0.36 && overlap.height>=display.height*0.72
    }.map(\.level).max() ?? 0
    let level=NSWindow.Level(rawValue:max((full ? NSWindow.Level.popUpMenu : .statusBar).rawValue,foregroundLevel+1))
    // A raised presentation may leave menu bar or Dock space. Keep IME candidates
    // reachable by using the lowest editing level above that surface in either layout.
    let editingLevel=NSWindow.Level(rawValue:max(NSWindow.Level.floating.rawValue,foregroundLevel+1))
    if !full {return PanelBounds(area:screen.visibleFrame,full:false,level:level,editingLevel:editingLevel)}
    let area=CGRect(x:f.minX+inset.left,y:f.minY+inset.bottom,width:f.width-inset.left-inset.right,height:f.height-inset.bottom)
    return PanelBounds(area:area,full:true,level:level,editingLevel:editingLevel,camera:inset.top,wings:[screen.auxiliaryTopLeftArea,screen.auxiliaryTopRightArea].compactMap{$0})
  }
  static func coversDisplay(_ display:CGRect,strip:CGFloat,windows:[CGRect])->Bool {
    let fullHeight=windows.filter { w in abs(w.maxY-display.maxY)<=2 && w.minY>=display.minY-2 && w.minY<=display.minY+strip+2 && w.width>=display.width*0.15 }
    // Native Split View leaves a thin divider between two full-height windows.
    var edge=display.minX
    for w in fullHeight.sorted(by:{$0.minX<$1.minX}) where w.minX>=display.minX-2 && w.maxX<=display.maxX+2 {
      if w.minX>edge+12 {break};edge=max(edge,w.maxX)
    }
    return edge>=display.maxX-2
  }
  static func key(_ screen:NSScreen,_ placement:Placement) -> String {
    let id=(screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    let display=CGDisplayCreateUUIDFromDisplayID(id).map{CFUUIDCreateString(nil,$0.takeRetainedValue()) as String} ?? String(id)
    return display+(placement == .top ? ".top" : ".bottom")
  }
}

struct PanelBounds: Equatable {
  let area:CGRect, full:Bool
  var level:NSWindow.Level = .statusBar
  var editingLevel:NSWindow.Level = .floating
  var camera:CGFloat=0, wings:[CGRect]=[]
  private var usable:CGRect {full ? area : area.insetBy(dx:min(6,area.width/4),dy:min(6,area.height/4))}
  func fitted(_ origin:CGPoint,size:CGSize)->CGRect {
    let b=usable,w=min(size.width,b.width),h=min(size.height,b.height)
    let x=min(max(origin.x.rounded(),b.minX),b.maxX-w)
    // Use the full height beside a camera cutout. Crossing behind it lowers only the
    // capsule, not the usable height of the entire display. Keep its grip reachable.
    let underCamera=full && camera>0 && !wings.contains{!$0.isEmpty && x >= $0.minX && x+w <= $0.maxX}
    let top=b.maxY-(underCamera ? camera : 0),height=min(h,max(1,top-b.minY))
    return CGRect(x:x,y:min(max(origin.y.rounded(),b.minY),top-height),width:w,height:height)
  }
  func anchor(_ rect:CGRect)->CapsuleAppearance.Anchor {
    let b=usable
    func unit(_ v:CGFloat,_ room:CGFloat)->Double {room>0 ? min(1,max(0,v/room)) : 0.5}
    return .init(x:unit(rect.minX-b.minX,b.width-rect.width),y:unit(rect.minY-b.minY,b.height-rect.height))
  }
  func frame(_ size:CGSize,placement:Placement,anchor:CapsuleAppearance.Anchor?)->CGRect {
    let b=usable,o:CGPoint
    if let a=anchor {o=CGPoint(x:b.minX+a.x*max(0,b.width-size.width),y:b.minY+a.y*max(0,b.height-size.height))}
    else if placement == .top {o=CGPoint(x:area.maxX-size.width-22,y:area.maxY-size.height-(full ? 4 : 22))}
    else {o=CGPoint(x:area.midX-size.width/2,y:area.minY+18)}
    return fitted(o,size:size)
  }
}
