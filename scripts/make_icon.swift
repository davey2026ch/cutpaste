import Cocoa
import CoreGraphics

// 生成 App 图标：蓝色渐变圆角底 + 一把剪刀（手柄在上、刀刃向下剪开纸）
// 用法：make_icon <输出 .iconset 目录>

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "./AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let s = size / 1024.0
    let inset = 96 * s
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let card = CGPath(roundedRect: rect, cornerWidth: 224 * s, cornerHeight: 224 * s, transform: nil)

    ctx.saveGState()
    ctx.addPath(card)
    ctx.clip()
    let colors = [
        CGColor(red: 0.24, green: 0.49, blue: 0.98, alpha: 1.0),
        CGColor(red: 0.44, green: 0.29, blue: 0.93, alpha: 1.0)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(gradient,
                               start: CGPoint(x: rect.minX, y: rect.maxY),
                               end: CGPoint(x: rect.maxX, y: rect.minY),
                               options: [])
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(card)
    ctx.clip()
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
    ctx.fillEllipse(in: CGRect(x: rect.minX - rect.width * 0.2,
                               y: rect.maxY - rect.height * 0.45,
                               width: rect.width * 1.3, height: rect.height * 0.8))
    ctx.restoreGState()

    let cx = size * 0.5
    let cy = size * 0.5

    // ---- 被剪开的两片纸（横贯中部，被剪口切成左右两半）
    let paperW = 286 * s
    let paperH = 210 * s
    let gap = 26 * s
    func paper(half: Int) {
        let x: CGFloat = half == 0 ? cx - gap / 2 - paperW : cx + gap / 2
        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.17))
        ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: cy - paperH / 2, width: paperW, height: paperH),
                           cornerWidth: 20 * s, cornerHeight: 20 * s, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
    }
    paper(half: 0)
    paper(half: 1)

    // ---- 剪刀：手柄在上、轴心居中、刀刃向下
    let pivot = CGPoint(x: cx, y: cy + 96 * s)

    // 刀刃（从轴心往下方外撇，两片交叉成 X 的下半部）
    func blade(sign: CGFloat) {
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.setLineWidth(50 * s)
        ctx.setLineCap(.round)
        ctx.move(to: pivot)
        ctx.addLine(to: CGPoint(x: pivot.x + sign * 250 * s, y: pivot.y - 300 * s))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // 手柄：从轴心往上方外撇，末端一个圆环
    func handle(sign: CGFloat) {
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
        ctx.setLineWidth(48 * s)
        ctx.setLineCap(.round)
        let bend = CGPoint(x: pivot.x + sign * 92 * s, y: pivot.y + 112 * s)
        ctx.move(to: pivot)
        ctx.addLine(to: bend)
        ctx.strokePath()

        // 圆环：用「粗描边圆」而不是填充+挖空，避免透明挖洞产生黑斑
        let ringCenter = CGPoint(x: pivot.x + sign * 168 * s, y: pivot.y + 214 * s)
        let ringR = 74 * s
        ctx.setLineWidth(48 * s)
        ctx.addEllipse(in: CGRect(x: ringCenter.x - ringR, y: ringCenter.y - ringR,
                                  width: ringR * 2, height: ringR * 2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    blade(sign: -1)
    blade(sign: 1)
    handle(sign: -1)
    handle(sign: 1)

    // ---- 轴心
    let pr = 34 * s
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: pivot.x - pr, y: pivot.y - pr, width: pr * 2, height: pr * 2))
    let pr2 = 15 * s
    ctx.setFillColor(CGColor(red: 0.40, green: 0.34, blue: 0.95, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: pivot.x - pr2, y: pivot.y - pr2, width: pr2 * 2, height: pr2 * 2))

    image.unlockFocus()
    return image
}

let variants: [(String, CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]

for (name, px) in variants {
    let image = drawIcon(size: px)
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { continue }
    try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
}

let preview = drawIcon(size: 1024)
if let tiff = preview.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
   let png = rep.representation(using: .png, properties: [:]) {
    let parent = URL(fileURLWithPath: outDir).deletingLastPathComponent()
    try? png.write(to: parent.appendingPathComponent("AppIcon-preview.png"))
}
print("图标已生成到 \(outDir)")
