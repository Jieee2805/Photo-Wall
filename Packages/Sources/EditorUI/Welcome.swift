import Core
import SwiftUI

struct Welcome: View {
  let s: Session
  var body: some View {
    VStack(spacing: 20) {
      ZStack {
        ForEach(0..<3) { i in
          Canvas { c, size in
            let w = size.width
            let h = size.height
            let skies = [0x94aeb6, 0xced9d1, 0xd8b39f]
            let shade = [0x496d75, 0x53736a, 0x926253]
            c.fill(
              Path(CGRect(origin: .zero, size: size)),
              with: .linearGradient(
                Gradient(colors: [Color(hex: skies[i]), Color(hex: 0xffebd3)]), startPoint: .zero,
                endPoint: CGPoint(x: w * 0.4, y: h)))
            c.fill(
              Path(ellipseIn: CGRect(x: w * 0.54, y: h * 0.2, width: 20, height: 20)),
              with: .color(.white.opacity(0.77)))
            for j in 0..<3 {
              let y = h * (0.4 + Double(j) * 0.14)
              var path = Path()
              path.move(to: CGPoint(x: 0, y: y))
              path.addCurve(
                to: CGPoint(x: w, y: y + CGFloat(i - j) * 14),
                control1: CGPoint(x: w * 0.45, y: y - 55 + Double(i) * 20),
                control2: CGPoint(x: w * 0.74, y: y + 55 - Double(j) * 30))
              path.addLine(to: CGPoint(x: w, y: h))
              path.addLine(to: CGPoint(x: 0, y: h))
              path.closeSubpath()
              c.fill(path, with: .color(Color(hex: shade[i]).opacity(0.4 + 0.23 * Double(j))))
            }
          }.frame(width: 108, height: 132).padding(7).padding(.bottom, 13).background(.white)
            .shadow(color: .black.opacity(0.15), radius: 8, y: 5).rotationEffect(
              .degrees([-11, 2, 12][i])
            ).offset(x: CGFloat(i - 1) * 86, y: i == 1 ? -10 : 10).zIndex(i == 1 ? 2 : 1)
        }
      }.frame(width: 322, height: 196).accessibilityHidden(true)
      Text("余白").font(.system(size: 34, weight: .medium, design: .serif)).tracking(6)
      Text("将照片或文件夹拖到这里").foregroundStyle(.secondary)
      WelcomeActions(s: s)
      if let first = NSDocumentController.shared.recentDocumentURLs.first {
        Button("最近    " + first.deletingPathExtension().lastPathComponent) { s.open(first) }
          .buttonStyle(.link)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct WelcomeActions: View {
  let s: Session

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) { actions }
      VStack(spacing: 10) { actions }
    }
    .controlSize(.extraLarge)
  }

  @ViewBuilder private var actions: some View {
    Button { s.open() } label: {
      Text("打开作品").frame(minWidth: 80)
    }
    .buttonStyle(.bordered)
    Button { s.presentImport(.folder) } label: {
      Text("选择文件夹").frame(minWidth: 80)
    }
    .buttonStyle(.borderedProminent)
  }
}
