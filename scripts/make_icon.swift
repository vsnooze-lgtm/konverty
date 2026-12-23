// Рисует иконку приложения 1024×1024: адресный лист A4 (297×210) с блоком
// получателя и трафаретом индекса на изумрудном фоне — не конверт и не почтовый клиент.
import AppKit
import CoreGraphics
import CoreText

let size: CGFloat = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size),
                          bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    exit(1)
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

let greenDark = color(8, 76, 55)      // основной тёмно-зелёный
let greenMid = color(22, 132, 94)     // линии отправителя
let paper = color(250, 252, 250)      // лист

// Фон: скруглённый квадрат с изумрудным градиентом (диагональ)
let bg = CGRect(x: 0, y: 0, width: size, height: size)
let bgPath = CGPath(roundedRect: bg.insetBy(dx: 36, dy: 36), cornerWidth: 232, cornerHeight: 232, transform: nil)
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
let bgColors = [color(46, 196, 132), color(7, 104, 78)] as CFArray
let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 1])!
ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 120, y: 1024), end: CGPoint(x: 900, y: 0), options: [])
// Мягкий блик сверху слева
let glowColors = [color(255, 255, 255, 0.20), color(255, 255, 255, 0.0)] as CFArray
let glow = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 300, y: 800), startRadius: 0,
                       endCenter: CGPoint(x: 300, y: 800), endRadius: 520, options: [])
ctx.restoreGState()

// Лист A4 (альбомный) — слегка повёрнут против часовой стрелки
ctx.saveGState()
ctx.translateBy(x: 512, y: 512)
ctx.rotate(by: 6.5 * .pi / 180)
ctx.translateBy(x: -512, y: -512)

let sheet = CGRect(x: 512 - 368, y: 512 - 252, width: 736, height: 504)
let sheetPath = CGPath(roundedRect: sheet, cornerWidth: 34, cornerHeight: 34, transform: nil)

// Тень под листом
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -26), blur: 46, color: color(0, 40, 28, 0.45))
ctx.setFillColor(paper)
ctx.addPath(sheetPath)
ctx.fillPath()
ctx.restoreGState()

// Содержимое листа в его локальных координатах (0…736 × 0…504, начало внизу слева)
ctx.translateBy(x: sheet.minX, y: sheet.minY)
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 736, height: 504),
                   cornerWidth: 34, cornerHeight: 34, transform: nil))
ctx.clip()

func bar(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, color c: CGColor, radius: CGFloat? = nil) {
    let r = radius ?? h / 2
    ctx.setFillColor(c)
    ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                       cornerWidth: r, cornerHeight: r, transform: nil))
    ctx.fillPath()
}

// Отправитель — мелкие светлые строки сверху слева
bar(x: 58, y: 396, w: 178, h: 15, color: greenMid, radius: 7)
bar(x: 58, y: 368, w: 148, h: 15, color: color(22, 132, 94, 0.62), radius: 7)
bar(x: 58, y: 340, w: 112, h: 15, color: color(22, 132, 94, 0.42), radius: 7)

// Получатель — крупные тёмные строки по центру
bar(x: 222, y: 248, w: 322, h: 26, color: greenDark, radius: 12)
bar(x: 222, y: 206, w: 252, h: 26, color: greenDark, radius: 12)
bar(x: 222, y: 164, w: 176, h: 22, color: color(8, 76, 55, 0.72), radius: 11)

// Трафарет индекса — 6 ячеек с цифрами внизу листа
let digits = ["1", "9", "0", "0", "0", "5"]
let cellW: CGFloat = 68, cellH: CGFloat = 84, gap: CGFloat = 14
let rowW = 6 * cellW + 5 * gap
var cx = (736 - rowW) / 2
let cy: CGFloat = 38
let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 60, nil)
for d in digits {
    let cell = CGRect(x: cx, y: cy, width: cellW, height: cellH)
    ctx.setStrokeColor(greenDark)
    ctx.setLineWidth(11)
    ctx.addPath(CGPath(roundedRect: cell, cornerWidth: 11, cornerHeight: 11, transform: nil))
    ctx.strokePath()

    let attr = NSAttributedString(string: d, attributes: [
        .font: font,
        .foregroundColor: NSColor(cgColor: greenDark)!,
    ])
    let line = CTLineCreateWithAttributedString(attr)
    let b = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    ctx.textPosition = CGPoint(x: cell.midX - b.width / 2 - b.minX,
                               y: cell.midY - b.height / 2 - b.minY)
    CTLineDraw(line, ctx)
    cx += cellW + gap
}
ctx.restoreGState()
ctx.restoreGState()

guard let img = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: img)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
try! png.write(to: URL(fileURLWithPath: out))
print("saved \(out)")
