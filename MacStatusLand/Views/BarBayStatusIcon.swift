import AppKit
import SwiftUI

/// BarBay 自定义状态栏图标（矢量绘制，完美适配 Retina、深浅色与系统壁纸着色）
enum BarBayStatusIcon {
    /// 用于 macOS 顶部菜单栏主图标的 Template NSImage（19 × 16 pt，胶囊主体 16.8 × 9.4 pt）
    static func makeMenuBarImage() -> NSImage {
        let size = NSSize(width: 19, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            drawCapsule(in: ctx, size: size, tint: NSColor.black)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawCapsule(in ctx: CGContext, size: CGSize, tint: NSColor) {
        ctx.saveGState()

        let capsuleH: CGFloat = 9.4
        let capsuleW: CGFloat = 16.8
        let capsuleX = (size.width - capsuleW) / 2.0
        let capsuleY = (size.height - capsuleH) / 2.0
        let capsuleRect = CGRect(x: capsuleX, y: capsuleY, width: capsuleW, height: capsuleH)
        let capsulePath = CGPath(
            roundedRect: capsuleRect,
            cornerWidth: capsuleH / 2.0,
            cornerHeight: capsuleH / 2.0,
            transform: nil
        )

        // 外圈胶囊边框
        ctx.addPath(capsulePath)
        ctx.setStrokeColor(tint.withAlphaComponent(0.95).cgColor)
        ctx.setLineWidth(1.15)
        ctx.strokePath()

        let midY = capsuleRect.midY

        // 左侧弱化圆点（代表折叠隐藏的图标）
        let leftDot = CGRect(x: capsuleX + 2.55, y: midY - 1.0, width: 2.0, height: 2.0)
        ctx.setFillColor(tint.withAlphaComponent(0.42).cgColor)
        ctx.fillEllipse(in: leftDot)

        // 中左竖向分界胶囊（呼应 AppIcon 发光分界条）
        let dividerRect = CGRect(x: capsuleX + 6.0, y: midY - 2.6, width: 1.25, height: 5.2)
        let dividerPath = CGPath(roundedRect: dividerRect, cornerWidth: 0.625, cornerHeight: 0.625, transform: nil)
        ctx.addPath(dividerPath)
        ctx.setFillColor(tint.withAlphaComponent(1.0).cgColor)
        ctx.fillPath()

        // 右侧可见圆角方块图标
        let squareRect = CGRect(x: capsuleX + 8.75, y: midY - 1.25, width: 2.5, height: 2.5)
        let squarePath = CGPath(roundedRect: squareRect, cornerWidth: 0.65, cornerHeight: 0.65, transform: nil)
        ctx.addPath(squarePath)
        ctx.setFillColor(tint.withAlphaComponent(1.0).cgColor)
        ctx.fillPath()

        // 右侧可见圆形图标
        let circleRect = CGRect(x: capsuleX + 12.15, y: midY - 1.25, width: 2.5, height: 2.5)
        ctx.setFillColor(tint.withAlphaComponent(1.0).cgColor)
        ctx.fillEllipse(in: circleRect)

        ctx.restoreGState()
    }
}

/// SwiftUI 版本的 BarBay 胶囊状态栏图标（用于设置页示意图与首次引导气泡）
@available(macOS 14.0, *)
struct BarBayStatusGlyph: View {
    var width: CGFloat = 20
    var height: CGFloat = 11.5

    var body: some View {
        ZStack {
            Capsule()
                .strokeBorder(lineWidth: max(1.15, height * 0.12))

            HStack(spacing: width * 0.085) {
                Circle()
                    .opacity(0.42)
                    .frame(width: height * 0.23, height: height * 0.23)

                Capsule()
                    .frame(width: max(1.3, width * 0.072), height: height * 0.56)

                RoundedRectangle(cornerRadius: height * 0.075, style: .continuous)
                    .frame(width: height * 0.27, height: height * 0.27)

                Circle()
                    .frame(width: height * 0.27, height: height * 0.27)
            }
        }
        .frame(width: width, height: height)
    }
}
