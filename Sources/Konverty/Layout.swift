import AppKit
import CoreGraphics
import CoreText
import Foundation

/// Разметка и отрисовка лицевой наклейки на конверт А4 (альбомный лист 297 × 210 мм).
/// Координаты повторяют эталон (фото реального конверта) и веб-версию (app.py).
enum Layout {
    static let ptPerMM: CGFloat = 72.0 / 25.4
    static let pageW: CGFloat = 297.0
    static let pageH: CGFloat = 210.0

    // --- шрифты и размеры разметки ---
    static let labelFont = font("Arial-ItalicMT", 9.3)
    static let valueFont = font("ArialMT", 10.0)
    static let indexFont = font("ArialMT", 22.0)

    static let labelSize: CGFloat = 9.3
    static let valueSize: CGFloat = 10.0
    static let rulePitch: CGFloat = 4.9
    static let baselineAboveRule: CGFloat = 1.0
    static let ruleGray = CGColor(gray: 0.62, alpha: 1)
    static let textBlack = CGColor(gray: 0.05, alpha: 1)

    // Блок отправителя — сверху слева
    static let senderX0: CGFloat = 22.5
    static let senderX1: CGFloat = 121.5
    static let senderRule1Y: CGFloat = 45.4
    static let senderBoxW: CGFloat = 41.1

    // Блок получателя — снизу справа
    static let recipX0: CGFloat = 161.0
    static let recipX1: CGFloat = 257.0
    static let recipRule1Y: CGFloat = 165.2
    static let recipBoxW: CGFloat = 40.6

    static let boxH: CGFloat = 8.9
    static let boxGap: CGFloat = 0.9
    static let indexFontSize: CGFloat = 22.0
    static let indexPad: CGFloat = 2.0

    // Трафарет индекса Почты России — внизу слева
    static let stencilX0: CGFloat = 29.0
    static let stencilBarsY: CGFloat = 179.4
    static let stencilCellW: CGFloat = 5.8
    static let stencilCellH: CGFloat = 9.7
    static let stencilGap: CGFloat = 1.8
    static let stencilBarH: CGFloat = 2.0
    static let stencilBarLift: CGFloat = 0.5

    static let segments: [Character: String] = [
        "0": "abcdef",
        "1": "bc",
        "2": "abged",
        "3": "abgcd",
        "4": "fgbc",
        "5": "afgcd",
        "6": "afgecd",
        "7": "abc",
        "8": "abcdefg",
        "9": "abcdfg",
    ]

    static func font(_ name: String, _ size: CGFloat) -> NSFont {
        if let f = NSFont(name: name, size: size) { return f }
        return NSFont.systemFont(ofSize: size)
    }

    static func x(_ mm: CGFloat) -> CGFloat { mm * ptPerMM }
    /// Перевод миллиметров от верхнего края в y-координату PDF (начало снизу)
    static func y(_ mm: CGFloat) -> CGFloat { (pageH - mm) * ptPerMM }

    static func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    static func mmWidth(_ text: String, _ font: NSFont) -> CGFloat {
        textWidth(text, font) / ptPerMM
    }

    static func drawText(_ text: String, font: NSFont, x xmm: CGFloat, baseline bmm: CGFloat,
                         ctx: CGContext, color: CGColor, alignCenter: Bool = false) {
        if text.isEmpty { return }
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var xx = x(xmm)
        if alignCenter {
            let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            xx -= w / 2.0
        }
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: xx, y: y(bmm))
        CTLineDraw(line, ctx)
    }

    static func fillRect(_ ctx: CGContext, _ xmm: CGFloat, _ topmm: CGFloat,
                         _ wmm: CGFloat, _ hmm: CGFloat, color: CGColor) {
        let r = CGRect(x: x(xmm), y: y(topmm + hmm), width: wmm * ptPerMM, height: hmm * ptPerMM)
        ctx.setFillColor(color)
        ctx.fill(r)
    }

    // MARK: - Перенос текста

    static func wrap(_ text: String, font: NSFont, maxWidth mm: CGFloat) -> [String] {
        let maxW = mm * ptPerMM
        var result: [String] = []
        for para in text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            let words = para.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if words.isEmpty { result.append(""); continue }
            var line = ""
            for rawWord in words {
                var word = String(rawWord)
                while textWidth(word, font) > maxW && word.count > 1 {
                    if !line.isEmpty { result.append(line); line = "" }
                    var cut = word.count
                    while cut > 1 && textWidth(String(word.prefix(cut)), font) > maxW { cut -= 1 }
                    result.append(String(word.prefix(cut)))
                    word = String(word.dropFirst(cut))
                }
                let trial = line.isEmpty ? word : line + " " + word
                if textWidth(trial, font) <= maxW {
                    line = trial
                } else {
                    if !line.isEmpty { result.append(line) }
                    line = word
                }
            }
            if !line.isEmpty { result.append(line) }
        }
        return result.isEmpty ? [""] : result
    }

    /// Первая строка уже (после подписи), остальные — во всю ширину.
    static func flow(_ text: String, font: NSFont, firstW: CGFloat, restW: CGFloat, maxLines: Int) -> [String] {
        var lines: [String] = []
        for para in text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            let width = lines.isEmpty ? firstW : restW
            lines.append(contentsOf: wrap(para, font: font, maxWidth: width))
        }
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            var last = lines[lines.count - 1]
            let w = (lines.count == 1 ? firstW : restW) * ptPerMM
            while !last.isEmpty && textWidth(last + "…", font) > w { last.removeLast() }
            lines[lines.count - 1] = last.trimmingCharacters(in: .whitespaces) + "…"
        }
        return lines
    }

    // MARK: - Рамка с индексом

    static func drawIndexBox(_ ctx: CGContext, left: CGFloat, top: CGFloat,
                             width: CGFloat, height: CGFloat, digits: String) {
        let r = CGRect(x: x(left), y: y(top + height), width: width * ptPerMM, height: height * ptPerMM)
        ctx.setStrokeColor(textBlack)
        ctx.setLineWidth(0.7)
        ctx.stroke(r)

        let chars = Array(digits.prefix(6))
        if chars.isEmpty { return }
        let cell = (width - 2 * indexPad) / 6.0
        let capMM = indexFont.capHeight / ptPerMM
        let baseline = top + (height + capMM) / 2.0
        for (i, ch) in chars.enumerated() {
            let cx = left + indexPad + cell * (CGFloat(i) + 0.5)
            drawText(String(ch), font: indexFont, x: cx, baseline: baseline, ctx: ctx,
                     color: textBlack, alignCenter: true)
        }
    }

    // MARK: - Блок «От кого/Откуда» или «Кому/Куда»

    static func drawAddressBlock(_ ctx: CGContext, xLeft: CGFloat, right: CGFloat,
                                 rule1Y: CGFloat, label1: String, name: String,
                                 label2: String, address: String, index: String,
                                 boxW: CGFloat, alignRight: Bool) {
        let spaceW = mmWidth(" ", valueFont)
        let lw1 = mmWidth(label1, labelFont) + spaceW
        let lw2 = mmWidth(label2, labelFont) + spaceW

        let nameLines = flow(name, font: valueFont, firstW: right - (xLeft + lw1),
                             restW: right - xLeft, maxLines: 2)
        let addrLines = flow(address, font: valueFont, firstW: right - (xLeft + lw2),
                             restW: right - xLeft, maxLines: 5)

        let used = nameLines.count + addrLines.count
        let rulesN = max(4, used + 1)
        let ruleYs = (0..<rulesN).map { rule1Y + CGFloat($0) * rulePitch }

        ctx.setStrokeColor(ruleGray)
        ctx.setLineWidth(0.45)
        for ry in ruleYs {
            ctx.move(to: CGPoint(x: x(xLeft), y: y(ry)))
            ctx.addLine(to: CGPoint(x: x(right), y: y(ry)))
        }
        ctx.strokePath()

        var items: [(String, String?, CGFloat)] = []
        for (i, ln) in nameLines.enumerated() { items.append((ln, i == 0 ? label1 : nil, lw1)) }
        for (i, ln) in addrLines.enumerated() { items.append((ln, i == 0 ? label2 : nil, lw2)) }

        for (i, item) in items.enumerated() where i < ruleYs.count {
            let base = ruleYs[i] - baselineAboveRule
            if let label = item.1 {
                drawText(label, font: labelFont, x: xLeft, baseline: base, ctx: ctx, color: textBlack)
            }
            if !item.0.isEmpty {
                drawText(item.0, font: valueFont, x: xLeft + (item.1 != nil ? item.2 : 0),
                         baseline: base, ctx: ctx, color: textBlack)
            }
        }

        let boxTop = ruleYs[ruleYs.count - 1] + boxGap
        let boxLeft = alignRight ? right - boxW : xLeft
        drawIndexBox(ctx, left: boxLeft, top: boxTop, width: boxW, height: boxH, digits: index)
    }

    // MARK: - Трафарет индекса Почты России

    static func dottedLine(_ ctx: CGContext, _ p0: (CGFloat, CGFloat), _ p1: (CGFloat, CGFloat),
                           step: CGFloat = 0.72, r: CGFloat = 0.25) {
        let dx = p1.0 - p0.0, dy = p1.1 - p0.1
        let len = hypot(dx, dy)
        let n = max(1, Int((len / step).rounded()))
        for i in 0...n {
            let k = CGFloat(i) / CGFloat(n)
            let cx = p0.0 + dx * k, cy = p0.1 + dy * k
            let rect = CGRect(x: x(cx - r), y: y(cy + r), width: 2 * r * ptPerMM, height: 2 * r * ptPerMM)
            ctx.fillEllipse(in: rect)
        }
    }

    static func segmentPoints(ix0: CGFloat, iyTop: CGFloat, ix1: CGFloat, iyBot: CGFloat,
                              t: CGFloat) -> [Character: ((CGFloat, CGFloat), (CGFloat, CGFloat))] {
        let mid = (iyTop + iyBot) / 2.0
        return [
            "a": ((ix0 + t, iyTop + t), (ix1 - t, iyTop + t)),
            "b": ((ix1 - t, iyTop + t), (ix1 - t, mid)),
            "c": ((ix1 - t, mid), (ix1 - t, iyBot - t)),
            "d": ((ix0 + t, iyBot - t), (ix1 - t, iyBot - t)),
            "e": ((ix0 + t, mid), (ix0 + t, iyBot - t)),
            "f": ((ix0 + t, iyTop + t), (ix0 + t, mid)),
            "g": ((ix0 + t + 0.45, mid), (ix1 - t - 0.45, mid)),
        ]
    }

    static func drawStencil(_ ctx: CGContext, digits: String) {
        let chars = Array(digits.prefix(6))

        // знак «=» перед трафаретом
        for dy in [CGFloat(0.2), CGFloat(1.8)] {
            fillRect(ctx, stencilX0 - 7.5, stencilBarsY + dy, 6.0, 1.0, color: textBlack)
        }

        let cellTop = stencilBarsY + stencilBarH + stencilBarLift
        for i in 0..<6 {
            let cx0 = stencilX0 + CGFloat(i) * (stencilCellW + stencilGap)
            fillRect(ctx, cx0, stencilBarsY, stencilCellW, stencilBarH, color: textBlack)

            let ix0 = cx0 + 1.0
            let ix1 = cx0 + stencilCellW - 1.0
            let iyTop = cellTop + 0.9
            let iyBot = cellTop + stencilCellH - 0.9
            let t: CGFloat = 0.78
            let pts = segmentPoints(ix0: ix0, iyTop: iyTop, ix1: ix1, iyBot: iyBot, t: t)

            // точечный шаблон — все сегменты (как «8»)
            ctx.setFillColor(CGColor(gray: 0.45, alpha: 1))
            for seg in ["a", "b", "c", "d", "e", "f", "g"] {
                if let p = pts[Character(seg)] { dottedLine(ctx, p.0, p.1) }
            }

            guard i < chars.count, let segs = segments[chars[i]] else { continue }
            ctx.setStrokeColor(textBlack)
            ctx.setLineWidth(0.9 * ptPerMM)
            ctx.setLineCap(.round)
            if chars[i] == "1" {
                // «1» почтового трафарета: наклонная от верха справа + правая стойка
                let midY = (iyTop + iyBot) / 2.0
                ctx.move(to: CGPoint(x: x(ix1 - t), y: y(iyTop + t)))
                ctx.addLine(to: CGPoint(x: x(ix0 + t), y: y(midY)))
                ctx.strokePath()
                ctx.move(to: CGPoint(x: x(ix1 - t), y: y(iyTop + t)))
                ctx.addLine(to: CGPoint(x: x(ix1 - t), y: y(iyBot - t)))
                ctx.strokePath()
            } else {
                for ch in segs {
                    if let p = pts[ch] {
                        ctx.move(to: CGPoint(x: x(p.0.0), y: y(p.0.1)))
                        ctx.addLine(to: CGPoint(x: x(p.1.0), y: y(p.1.1)))
                        ctx.strokePath()
                    }
                }
            }
            ctx.setLineCap(.butt)
        }
    }

    // MARK: - Страница целиком

    static func drawPage(_ ctx: CGContext, sender: Contact, recipient: Contact) {
        // белый фон
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: pageW * ptPerMM, height: pageH * ptPerMM))

        drawAddressBlock(ctx, xLeft: senderX0, right: senderX1, rule1Y: senderRule1Y,
                         label1: "От кого", name: sender.name,
                         label2: "Откуда", address: sender.address, index: sender.index,
                         boxW: senderBoxW, alignRight: true)

        drawAddressBlock(ctx, xLeft: recipX0, right: recipX1, rule1Y: recipRule1Y,
                         label1: "Кому", name: recipient.name,
                         label2: "Куда", address: recipient.address, index: recipient.index,
                         boxW: recipBoxW, alignRight: false)

        drawStencil(ctx, digits: recipient.index)
    }

    static func renderPDF(sender: Contact, recipient: Contact) -> Data? {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: pageW * ptPerMM, height: pageH * ptPerMM)
        let info: [CFString: Any] = [
            kCGPDFContextTitle: "Наклейка на конверт А4",
            kCGPDFContextCreator: "Конверты",
        ]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else {
            return nil
        }
        ctx.beginPDFPage(nil)
        drawPage(ctx, sender: sender, recipient: recipient)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }
}
