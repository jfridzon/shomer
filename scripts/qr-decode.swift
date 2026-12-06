import CoreImage
import Foundation
for path in CommandLine.arguments.dropFirst() {
  let img = CIImage(contentsOf: URL(fileURLWithPath: path))!
  let det = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
  let f = det.features(in: img).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
  print(f.first ?? "NONE")
}
