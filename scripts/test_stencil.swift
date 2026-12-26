// swiftc Sources/Konverty/{Models,Layout}.swift scripts/test_stencil.swift -o "$TMPDIR/test-stencil" && "$TMPDIR/test-stencil"
import Foundation
import CoreGraphics

@main struct StencilTests {
    static func main() throws {
        enum Failure: Error { case rendering }
        func unwrap<T>(_ value: T?) throws -> T {
            guard let value else { throw Failure.rendering }
            return value
        }
        // Rasterize just the lower-left stencil region of the output PDF.
        func pixels(_ from: String, _ to: String) throws -> Data {
            let pdf = try unwrap(Layout.renderPDF(
                sender: Contact(name: "A", index: from, address: "A"),
                recipient: Contact(name: "B", index: to, address: "B")))
            let provider = try unwrap(CGDataProvider(data: pdf as CFData))
            let document = try unwrap(CGPDFDocument(provider))
            let page = try unwrap(document.page(at: 1))
            let ctx = try unwrap(CGContext(data: nil, width: 480, height: 128,
                bitsPerComponent: 8, bytesPerRow: 480, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
            ctx.scaleBy(x: 3, y: 3)
            ctx.translateBy(x: -Layout.x(20), y: -Layout.y(193))
            ctx.drawPDFPage(page)
            return Data(bytes: try unwrap(ctx.data), count: 480 * 128)
        }
        for to in ["190000", "012345", ""] {
            let actual = try pixels("101000", to)
            guard actual == (try pixels(to, to)), actual != (try pixels("101000", "101000")) else {
                print("Wrong stencil for \(to)")
                exit(1)
            }
        }
        print("PDF stencil OK")
    }
}
