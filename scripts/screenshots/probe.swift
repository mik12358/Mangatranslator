// Temporary: which text recognition settings work here?
import CoreGraphics
import Foundation
import Vision
import PDFKit

let page = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!.page(at: 1)!
let image = page.thumbnail(of: CGSize(width: 1200, height: 1720), for: .mediaBox)
let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
func attempt(_ name: String, _ level: VNRequestTextRecognitionLevel, cpu: Bool, correct: Bool) {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = level
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = correct
    do {
        let stages = try request.supportedComputeStageDevices
        print(name, stages.map { "\($0.key.rawValue): \($0.value)" })
        if cpu { for (stage, devices) in stages {
            for device in devices { if case .cpu = device { request.setComputeDevice(device, for: stage) } }
        } }
        try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        print(name, "OK", (request.results ?? []).compactMap { $0.topCandidates(1).first?.string })
    } catch { print(name, "ERROR", error as NSError, (error as NSError).userInfo) }
}
attempt("accurate", .accurate, cpu: false, correct: true)
attempt("accurate-cpu", .accurate, cpu: true, correct: true)
attempt("accurate-cpu-plain", .accurate, cpu: true, correct: false)
attempt("fast", .fast, cpu: false, correct: true)
attempt("fast-cpu", .fast, cpu: true, correct: true)
