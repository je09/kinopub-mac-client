import AVFoundation
import CoreImage

nonisolated enum ThreeDVideoComposition {
  static func make(for asset: AVAsset, mode: ThreeDMode) -> AVVideoComposition? {
    guard mode != .off else { return nil }
    return AVMutableVideoComposition(asset: asset) { request in
      let source = request.sourceImage
      let extent = source.extent
      let eyes = eyeImages(source: source, mode: mode)
      let output: CIImage

      if mode.isAnaglyph {
        let left = eyes.left.applyingFilter(
          "CIColorMatrix",
          parameters: [
            "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
          ])
        let right = eyes.right.applyingFilter(
          "CIColorMatrix",
          parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 1, w: 0),
          ])
        output = left.applyingFilter(
          "CIAdditionCompositing",
          parameters: [kCIInputBackgroundImageKey: right])
      } else {
        output = eyes.left
      }
      request.finish(with: output.cropped(to: extent), context: nil)
    }
  }

  static func eyeImages(source: CIImage, mode: ThreeDMode) -> (left: CIImage, right: CIImage) {
    let extent = source.extent
    if mode.isSideBySide {
      let left = source
        .cropped(to: CGRect(x: extent.minX, y: extent.minY, width: extent.width / 2, height: extent.height))
        .transformed(by: CGAffineTransform(scaleX: 2, y: 1))
      let right = source
        .cropped(to: CGRect(x: extent.midX, y: extent.minY, width: extent.width / 2, height: extent.height))
        .transformed(by: CGAffineTransform(translationX: -extent.width / 2, y: 0))
        .transformed(by: CGAffineTransform(scaleX: 2, y: 1))
      return (left, right)
    }

    let left = source
      .cropped(to: CGRect(x: extent.minX, y: extent.midY, width: extent.width, height: extent.height / 2))
      .transformed(by: CGAffineTransform(translationX: 0, y: -extent.height / 2))
      .transformed(by: CGAffineTransform(scaleX: 1, y: 2))
    let right = source
      .cropped(to: CGRect(x: extent.minX, y: extent.minY, width: extent.width, height: extent.height / 2))
      .transformed(by: CGAffineTransform(scaleX: 1, y: 2))
    return (left, right)
  }
}
