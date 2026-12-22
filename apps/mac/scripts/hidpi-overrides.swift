// Usage: swift scripts/hidpi-overrides.swift <output dir>
// Writes a display override (DisplayVendorID-xxx/DisplayProductID-yyy) for every connected external
// display, adding HiDPI modes at 50 %, 62.5 %, 75 %, 80 % and 100 % of its native size (each rendered at
// twice the pixels). Plan 4 spike: whether macOS honours them on Apple silicon. Installing the result in
// /Library/Displays/Contents/Resources/Overrides needs an administrator; the owner decides.
import CoreGraphics
import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "hidpi-overrides")
var ids = [CGDirectDisplayID](repeating: 0, count: 16)
var count: UInt32 = 0
CGGetActiveDisplayList(16, &ids, &count)

func even(_ value: Double) -> Int { Int((value / 2).rounded()) * 2 }

func entry(pixelWidth: Int, pixelHeight: Int) -> Data {
    var data = Data()
    for value in [UInt32(pixelWidth), UInt32(pixelHeight), 0x0000_0001, 0x0020_0000] {
        withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
    }
    return data
}

for id in ids.prefix(Int(count)) where CGDisplayIsBuiltin(id) == 0 {
    let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
    let modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    guard let native = modes.max(by: { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }) else {
        continue
    }
    let ratio = Double(native.pixelWidth) / Double(native.pixelHeight)
    let logicalWidths = [0.5, 0.625, 0.75, 0.8, 1.0].map { even(Double(native.pixelWidth) * $0) }
    let resolutions = logicalWidths.map { width in
        entry(pixelWidth: width * 2, pixelHeight: even(Double(width) / ratio) * 2)
    }
    let vendor = CGDisplayVendorNumber(id)
    let product = CGDisplayModelNumber(id)
    let plist: [String: Any] = [
        "DisplayVendorID": vendor, "DisplayProductID": product,
        "DisplayProductName": "Display \(String(vendor, radix: 16))-\(String(product, radix: 16)) (HiDPI)",
        "scale-resolutions": resolutions,
    ]
    let folder = output.appendingPathComponent("DisplayVendorID-\(String(vendor, radix: 16))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("DisplayProductID-\(String(product, radix: 16))")
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file)
    print("\(file.path): native \(native.pixelWidth)×\(native.pixelHeight), HiDPI " +
          logicalWidths.map { "\($0)×\(even(Double($0) / ratio))" }.joined(separator: ", "))
}
