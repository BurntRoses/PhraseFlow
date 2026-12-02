import SwiftUI

enum ProjectLinks {
  static let author = URL(string: "https://github.com/BurntRoses")!
  static let home = author.appendingPathComponent("PhraseFlow")

  static func copy(to board: NSPasteboard = .general) -> Bool {
    InputTarget.copy(home.absoluteString, to: board)
  }
}

struct AboutProjectCard: View {
  private enum Feedback { case idle, copied, failed }
  @LocalState private var feedback: Feedback = .idle
  @LocalState private var copyCount = 0

  var body: some View {
    Surface(spacing: 14) {
      HStack(spacing: 12) {
        BrandBadge(size: 48)
        VStack(alignment: .leading, spacing: 4) {
          PanelTitle(title: "如流 · PhraseFlow")
          Link(destination: ProjectLinks.author) {
            HStack(spacing: 4) {
              Text("BurntRoses")
              Image(systemName: "arrow.up.right").imageScale(.small)
            }
          }.font(.callout).foregroundStyle(.secondary).keyCue()
            .accessibilityLabel("作者 BurntRoses 的 GitHub 主页").help("打开作者的 GitHub 主页")
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { actions }
        VStack(spacing: 8) { actions }
      }
    }
    .task(id: copyCount) {
      guard copyCount > 0 else { return }
      do { try await Task.sleep(for: .seconds(2)); feedback = .idle } catch {}
    }
  }

  @ViewBuilder private var actions: some View {
    Link(destination: ProjectLinks.home) {
      label("GitHub 项目", "arrow.up.right.square")
    }.deskAction().help("打开如流的 GitHub 项目主页")

    Button {
      feedback = ProjectLinks.copy() ? .copied : .failed
      copyCount += 1
    } label: {
      switch feedback {
      case .idle: label("复制链接", "link")
      case .copied: label("已复制", "checkmark")
      case .failed: label("复制失败", "exclamationmark.circle")
      }
    }.deskAction().help("复制如流的项目链接")

    ShareLink(item: ProjectLinks.home, preview: SharePreview("如流 · PhraseFlow")) {
      label("分享…", "square.and.arrow.up")
    }.deskAction().help("通过系统分享菜单分享如流")
  }

  private func label(_ title: String, _ symbol: String) -> some View {
    Label(title, systemImage: symbol).fixedSize().frame(minWidth: 75, maxWidth: .infinity)
  }
}
