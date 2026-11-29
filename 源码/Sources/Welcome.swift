import SwiftUI

struct SuggestionPreference: View {
  @Binding var ask:Bool
  var body:some View {
    HStack {
      Text("输入后有其他写法时"); Spacer(minLength:8)
      Picker("输入后有其他写法时",selection:$ask) {
        Text("询问是否查看").tag(true); Text("直接收起浮窗").tag(false)
      }.labelsHidden().fixedSize().keyCue()
    }.frame(minHeight:Layout.row)
  }
}

struct WelcomeView: View {
  static let size = CGSize(width: 460, height: 384)
  @ObservedObject var d: Desk
  let complete: () -> Void

  private enum Step: Int, CaseIterable {
    case welcome, permissions, preferences
    var title: String {
      switch self {
      case .welcome: return "欢迎使用如流本地语音输入"
      case .permissions: return "听写权限"
      case .preferences: return "记录与偏好"
      }
    }
    var action: String {
      switch self {
      case .welcome: return "设置权限"
      case .permissions: return "设置偏好"
      case .preferences: return "开始使用"
      }
    }
  }
  @LocalState private var step: Step = .welcome

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) {
        BrandBadge(size: 48).accessibilityHidden(true)
        Text(step.title).font(.system(size: 22, weight: .semibold)).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        Text("\(step.rawValue + 1) / \(Step.allCases.count)")
          .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
          .accessibilityLabel("第 \(step.rawValue + 1) 步，共 \(Step.allCases.count) 步")
      }.frame(minHeight: 48)

      // Only the body scrolls if a permission note or larger system text needs more room.
      ScrollView(.vertical) {
        page.frame(maxWidth: .infinity, alignment: .topLeading)
      }.scrollBounceBehavior(.basedOnSize).id(step)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

      HStack(spacing: 12) {
        if step != .welcome {
          navigationButton("上一步") { step = step == .preferences ? .permissions : .welcome }
        }
        Spacer(minLength: 0)
        navigationButton(step.action, primary: true) {
          switch step {
          case .welcome: step = .permissions
          case .permissions: step = .preferences
          case .preferences: complete()
          }
        }.keyboardShortcut(.defaultAction)
      }
    }
    .padding(22)
    .frame(width: Self.size.width, height: Self.size.height)
    .background(Layout.canvas).tint(.inkMint).workspaceKeyboard()
  }

  // Expand the label inside the style so the visible capsule and its hit area reach the same edge.
  private func navigationButton(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(title).lineLimit(1).frame(maxWidth: .infinity) }
      .deskAction(primary: primary, large: true).frame(width: primary ? 112 : 86)
  }

  @ViewBuilder private var page: some View {
    switch step {
    case .welcome:
      Surface(inset: 16, spacing: 12) {
        HStack(spacing: 10) {
          Image(systemName: "keyboard").foregroundStyle(Color.inkMint)
          Text(d.options.trigger.rawValue).font(.system(size: 24, weight: .semibold, design: .rounded))
        }
        VStack(alignment: .leading, spacing: 4) {
          Text("按住说话，松开输入").font(.headline)
          if d.options.shortToggle { Text("连续听写：短按开始，再按结束。").font(.callout).foregroundStyle(.secondary) }
        }
        Divider()
        SuggestionPreference(ask: $d.options.askAboutSuggestions)
        HStack(spacing: 24) {
          Label("离线听写", systemImage: "waveform")
          Label("本地存储", systemImage: "internaldrive")
        }.font(.callout).foregroundStyle(.secondary)
      }
    case .permissions:
      Surface(inset: 16) { PermissionRows(d: d) }
    case .preferences:
      Surface(inset: 16) {
        guideToggle("保存文字", $d.options.keepText); Divider()
        guideToggle("保存录音", $d.options.keepAudio); Divider()
        guideToggle("按语境校对用词", $d.options.proofWords); Divider()
        guideToggle("记住改词", $d.options.learning); Divider()
        guideToggle("收录常用词", $d.options.collectFrequent).disabled(!d.options.keepText); Divider()
        guideToggle("关联连续听写", $d.options.linkContext).disabled(!d.options.keepText)
      }
    }
  }
  private func guideToggle(_ title: String, _ value: Binding<Bool>) -> some View {
    Toggle(isOn: value) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
      .toggleStyle(.switch).keyCue().frame(minHeight: 29)
  }
}

struct ReleaseSheet:View {
  @ObservedObject var d:Desk
  @ObservedObject var updates:AppUpdates
  let highlights:Bool, close:()->Void
  var body:some View {
    VStack(alignment:.leading,spacing:16) {
      if highlights {
        HStack { BrandBadge(size:50); VStack(alignment:.leading,spacing:4){ Text("如流已更新").font(.title2.bold());Text(AppUpdates.installed.label).foregroundStyle(.secondary) } }
        Divider();Text(AppUpdates.installed.notes).font(.body).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
      } else {UpdatePane(d:d,updates:updates)}
      HStack {Spacer();Button(highlights ? "开始使用" : updates.stage == .found ? "稍后再说" : "关闭"){close()}.deskAction(primary:highlights)}
    }.padding(20).frame(width:444).fixedSize(horizontal:false,vertical:true).tint(.inkMint).workspaceKeyboard()
      .onChange(of:updates.stage){old,new in if !highlights && old == .found && new == .idle {close()} }
  }
}
