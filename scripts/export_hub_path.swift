import Foundation
import CoreText
import CoreGraphics

// Export the same Material hub_rounded glyph used by the original app header.
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as! [CTFontDescriptor]
let font = CTFontCreateWithFontDescriptor(descriptors[0], 1024, nil)
let text = NSAttributedString(string: String(UnicodeScalar(0xf0335)!), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
let line = CTLineCreateWithAttributedString(text)
let run = (CTLineGetGlyphRuns(line) as! [CTRun])[0]
var glyph = CGGlyph()
CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else {
    fatalError("Material hub glyph is unavailable")
}
let bounds = outline.boundingBox
let scale = 560 / max(bounds.width, bounds.height)
var transform = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale,
    tx: 512 - bounds.midX * scale, ty: 512 + bounds.midY * scale)
let path = outline.copy(using: &transform)!
var commands = [String]()
func point(_ p: CGPoint) -> String { String(format: "%.4f,%.4f", Double(p.x), Double(p.y)) }
path.applyWithBlock { element in
    let item = element.pointee
    switch item.type {
    case .moveToPoint: commands.append("M" + point(item.points[0]))
    case .addLineToPoint: commands.append("L" + point(item.points[0]))
    case .addQuadCurveToPoint: commands.append("Q" + point(item.points[0]) + " " + point(item.points[1]))
    case .addCurveToPoint: commands.append("C" + point(item.points[0]) + " " + point(item.points[1]) + " " + point(item.points[2]))
    case .closeSubpath: commands.append("Z")
    @unknown default: fatalError("Unsupported glyph path")
    }
}
print(commands.joined(separator: " "))
