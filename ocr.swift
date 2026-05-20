import Vision
import Foundation
import CoreImage

struct OCRResult: Codable {
    let path: String
    let text: String?
    let confidence: Double?
    let error: String?
}

// Preprocess with CoreImage before handing to Vision:
// - convert to grayscale (removes color noise)
// - boost contrast (helps faded or unevenly lit documents)
// - sharpen (improves edge definition on blurry scans)
// - reduce noise (removes scanner grain)
func preprocessImage(_ cgImage: CGImage) -> CGImage {
    let ci = CIImage(cgImage: cgImage)
    let ctx = CIContext()
    var img = ci

    // Grayscale + contrast boost
    if let f = CIFilter(name: "CIColorControls") {
        f.setValue(img, forKey: kCIInputImageKey)
        f.setValue(0.0, forKey: kCIInputSaturationKey)   // grayscale
        f.setValue(1.25, forKey: kCIInputContrastKey)    // boost contrast
        if let out = f.outputImage { img = out }
    }

    // Unsharp mask (sharpening)
    if let f = CIFilter(name: "CIUnsharpMask") {
        f.setValue(img, forKey: kCIInputImageKey)
        f.setValue(1.5, forKey: kCIInputRadiusKey)
        f.setValue(0.8, forKey: kCIInputIntensityKey)
        if let out = f.outputImage { img = out }
    }

    // Noise reduction
    if let f = CIFilter(name: "CINoiseReduction") {
        f.setValue(img, forKey: kCIInputImageKey)
        f.setValue(0.02, forKey: "inputNoiseLevel")
        f.setValue(0.4,  forKey: "inputSharpness")
        if let out = f.outputImage { img = out }
    }

    return ctx.createCGImage(img, from: img.extent) ?? cgImage
}

func recognizeText(in imagePath: String) -> OCRResult {
    let url = URL(fileURLWithPath: (imagePath as NSString).expandingTildeInPath)
    guard let imageData = try? Data(contentsOf: url),
          let src = CGImageSourceCreateWithData(imageData as CFData, nil),
          let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        return OCRResult(path: imagePath, text: nil, confidence: nil, error: "Cannot load image")
    }

    let cgImage = preprocessImage(raw)

    var fullText = ""
    var totalConfidence = 0.0
    var lineCount = 0
    let semaphore = DispatchSemaphore(value: 0)

    let request = VNRecognizeTextRequest { req, err in
        defer { semaphore.signal() }
        if let err = err {
            fullText = "__ERROR__: \(err.localizedDescription)"
            return
        }
        let observations = req.results as? [VNRecognizedTextObservation] ?? []

        // Sort top-to-bottom, left-to-right
        let sorted = observations.sorted {
            let a = $0.boundingBox, b = $1.boundingBox
            if abs(a.minY - b.minY) > 0.02 { return a.minY > b.minY }
            return a.minX < b.minX
        }

        var lines: [String] = []
        for obs in sorted {
            guard let candidate = obs.topCandidates(1).first else { continue }
            totalConfidence += Double(candidate.confidence)
            lineCount += 1
            // Flag low-confidence lines rather than silently passing garbled text
            if candidate.confidence < 0.45 {
                lines.append("[不清晰]")
            } else {
                lines.append(candidate.string)
            }
        }
        fullText = lines.joined(separator: "\n")
    }

    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
    request.automaticallyDetectsLanguage = true
    request.usesLanguageCorrection = true

    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    try? handler.perform([request])
    semaphore.wait()

    if fullText.hasPrefix("__ERROR__") {
        return OCRResult(path: imagePath, text: nil, confidence: nil,
                         error: String(fullText.dropFirst(11)))
    }
    if fullText.isEmpty {
        return OCRResult(path: imagePath, text: nil, confidence: nil, error: "No text detected")
    }

    let avgConfidence = lineCount > 0 ? (totalConfidence / Double(lineCount)) : 0
    return OCRResult(path: imagePath, text: fullText,
                     confidence: (avgConfidence * 1000).rounded() / 1000, error: nil)
}

let args = CommandLine.arguments.dropFirst()
if args.isEmpty {
    fputs("Usage: swift ocr.swift <image1> [image2 ...]\n", stderr)
    exit(1)
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted]

for path in args {
    let result = recognizeText(in: path)
    if let data = try? encoder.encode(result),
       let json = String(data: data, encoding: .utf8) {
        print(json)
    }
}
