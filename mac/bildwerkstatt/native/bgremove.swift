// Bildwerkstatt: Hintergrund entfernen mit Apple Vision (ab macOS 14).
// Aufruf: bgremove <bild> <maske>
// Schreibt "Breite Hoehe" als erste Zeile, danach je Pixel ein Byte (255 = Motiv, 0 = Hintergrund).
// Rueckgabewerte: 0 ok, 2 Fehler, 4 kein Motiv gefunden, 64 falscher Aufruf.

import Foundation
import Vision
import CoreVideo

func fail(_ message: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let args = CommandLine.arguments
if args.count != 3 { fail("Aufruf: bgremove <bild> <maske>", 64) }

let handler = VNImageRequestHandler(url: URL(fileURLWithPath: args[1]), options: [:])
let request = VNGenerateForegroundInstanceMaskRequest()
do {
    try handler.perform([request])
} catch {
    fail("Vision: " + error.localizedDescription, 2)
}

guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
    fail("kein Motiv gefunden", 4)
}

let buffer: CVPixelBuffer
do {
    buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
} catch {
    fail("Maske: " + error.localizedDescription, 2)
}

CVPixelBufferLockBaseAddress(buffer, .readOnly)
let width = CVPixelBufferGetWidth(buffer)
let height = CVPixelBufferGetHeight(buffer)
let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
let format = CVPixelBufferGetPixelFormatType(buffer)
guard let base = CVPixelBufferGetBaseAddress(buffer) else { fail("Maske leer", 2) }

var mask = [UInt8](repeating: 0, count: width * height)
for y in 0..<height {
    let row = base.advanced(by: y * rowBytes)
    if format == kCVPixelFormatType_OneComponent32Float {
        let p = row.assumingMemoryBound(to: Float32.self)
        for x in 0..<width {
            let v = p[x] * 255 + 0.5
            mask[y * width + x] = v <= 0 ? 0 : (v >= 255 ? 255 : UInt8(v))
        }
    } else if format == kCVPixelFormatType_OneComponent8 {
        let p = row.assumingMemoryBound(to: UInt8.self)
        for x in 0..<width { mask[y * width + x] = p[x] }
    } else {
        fail("unbekanntes Maskenformat " + String(format), 2)
    }
}
CVPixelBufferUnlockBaseAddress(buffer, .readOnly)

var data = Data((String(width) + " " + String(height) + "\n").utf8)
data.append(contentsOf: mask)
do {
    try data.write(to: URL(fileURLWithPath: args[2]))
} catch {
    fail("Schreiben: " + error.localizedDescription, 2)
}
