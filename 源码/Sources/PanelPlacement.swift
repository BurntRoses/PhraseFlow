import AppKit

// Each display can be in a different Space. Use window bounds and levels, not titles or pixels.
final class PanelSpace {
  private var sampled = -Double.infinity, covers: [CGRect] = []
  func invalidate() { sampled = -.infinity }
  func bounds(on screen:NSScreen) -> PanelBounds {
    let now=ProcessInfo.processInfo.systemUptime
    if now-sampled>0.7 {
      sampled=now
      let front=NSWorkspace.shared.frontmostApplication?.processIdentifier
      let info=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] ?? []
      covers=info.compactMap { item in
        guard let layer=item[kCGWindowLayer as String] as? Int, let pid=item[kCGWindowOwnerPID as String] as? pid_t,
              layer==0 || (pid==front && layer>0 && layer<NSWindow.Level.popUpMenu.rawValue),
              (item[kCGWindowAlpha as String] as? Double ?? 1)>0,
              let b=item[kCGWindowBounds as String] as? [String:CGFloat],
              let x=b["X"],let y=b["Y"],let w=b["Width"],let h=b["Height"] else {return nil}
        return CGRect(x:x,y:y,width:w,height:h)
      }
    }
    let f=screen.frame, top=NSScreen.screens.first?.frame.maxY ?? f.maxY
    let display=CGRect(x:f.minX,y:top-f.maxY,width:f.width,height:f.height)
    let inset=screen.safeAreaInsets, strip=max(inset.top,f.maxY-screen.visibleFrame.maxY)
    let full=Self.coversDisplay(display,strip:strip,windows:covers) ||
      (NSScreen.screens.count==1 && NSApp.currentSystemPresentationOptions.contains(.fullScreen))
    if !full {return PanelBounds(area:screen.visibleFrame,full:false)}
    let area=CGRect(x:f.minX+inset.left,y:f.minY+inset.bottom,width:f.width-inset.left-inset.right,height:f.height-inset.bottom)
    return PanelBounds(area:area,full:true,camera:inset.top,wings:[screen.auxiliaryTopLeftArea,screen.auxiliaryTopRightArea].compactMap{$0})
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

struct PanelBounds {
  let area:CGRect, full:Bool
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
