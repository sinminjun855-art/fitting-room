import ARKit
import RealityKit
import SwiftUI
import UIKit

@MainActor
final class BodySessionController: NSObject, ObservableObject {
  let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)

  @Published var bodyDetected = false
  @Published var fps: Double = 0
  @Published var unsupported = false
  @Published var showSkeleton = false
  @Published var framingNote = "머리부터 발끝까지, 거울 속 정면이 나오게 서 주세요."
  @Published private(set) var latestJoints: JointSnapshot?

  private var bodyAnchorEntity: AnchorEntity?
  private var videoAnchor: AnchorEntity?
  private var garmentEntity: ModelEntity?
  private var garmentTexture: TextureResource?
  private var widthScale: Float = 1
  private var lengthScale: Float = 1
  private var category: GarmentCategory = .top
  private var frameTimes: [CFTimeInterval] = []
  private var skeletonDots: [ModelEntity] = []
  private var trackedBodyID: UUID?
  private var lastTrackedAt: CFTimeInterval = 0
  private var wearMap: WearUVMap?
  private var stabilizer = RigStabilizer()
  @Published var guideNorm: [BodyJoint: CGPoint] = [:]
  @Published var liveNorm: [BodyJoint: CGPoint] = [:]
  @Published var guideEditing = false
  @Published var guideLocked = false
  @Published var placeDetail: String?
  @Published var photoPlaying = false
  private var photoPoseNorm: [BodyJoint: CGPoint] = [:]
  private var photoArkitNorm: [BodyJoint: CGPoint] = [:]
  private var capturedPerson: UIImage?
  private var trackingJoints: JointSnapshot?
  private var lockHipMid = CGPoint(x: 0.5, y: 0.52)
  private var lockHipSpan: CGFloat = 0.12
  private var frameBusy = false
  private var dragStart: [BodyJoint: CGPoint] = [:]

  func start() {
    guard ARBodyTrackingConfiguration.isSupported else {
      unsupported = true
      return
    }

    arView.renderOptions.insert(.disableMotionBlur)
    arView.renderOptions.insert(.disableDepthOfField)

    let config = ARBodyTrackingConfiguration()
    config.automaticSkeletonScaleEstimationEnabled = false
    config.isAutoFocusEnabled = true
    arView.session.delegate = self
    arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
  }

  func stop() {
    arView.session.pause()
  }

  func applyGarment(image: UIImage?, category: GarmentCategory, widthScale: Float, lengthScale: Float) {
    self.category = category
    self.widthScale = max(0.82, min(1.45, widthScale))
    self.lengthScale = max(0.85, min(1.35, lengthScale))
    _ = image
    wearMap = nil
    garmentTexture = nil
    photoPlaying = false
    photoPoseNorm = [:]
    photoArkitNorm = [:]
    garmentEntity?.removeFromParent()
    garmentEntity = nil
  }

  @discardableResult
  func applyWornFrame(
    image: UIImage,
    map: WearUVMap,
    category: GarmentCategory,
    widthScale: Float,
    lengthScale: Float
  ) -> Bool {
    self.category = category
    self.widthScale = max(0.82, min(1.45, widthScale))
    self.lengthScale = max(0.85, min(1.35, lengthScale))
    wearMap = map
    guard setWornImage(image, fromIkawn: true) else {
      placeDetail = "받은 사진을 화면에 올리지 못했습니다."
      return false
    }
    guard let frame = arView.session.currentFrame, arView.bounds.width > 2 else {
      placeDetail = "사진은 받아 두었습니다. 카메라가 보이면 바로 붙입니다."
      return false
    }
    let bodies = frame.anchors.compactMap { $0 as? ARBodyAnchor }
    if let body = chooseBody(bodies, camera: frame.camera.transform) ?? bodies.first {
      updateGarment(bodyAnchor: body)
    }
    presentMovingPhoto()
    if garmentEntity != nil {
      placeDetail = "받은 옷 모양을 유지한 채 몸 움직임만 따라갑니다."
      return true
    }
    placeDetail = "사진은 받아 두었지만 아직 화면에 올리지 못했습니다."
    return false
  }

  func updateFit(category: GarmentCategory, widthScale: Float, lengthScale: Float) {
    self.category = category
    self.widthScale = max(0.82, min(1.45, widthScale))
    self.lengthScale = max(0.85, min(1.35, lengthScale))
  }

  @discardableResult
  func setWornImage(_ image: UIImage?, fromIkawn: Bool = false) -> Bool {
    guard let image else {
      garmentTexture = nil
      return false
    }
    let prepared = fromIkawn ? garmentComposite(rotateCounterClockwise(image)) : image
    guard let cgImage = rasterized(prepared, opaque: !fromIkawn) else {
      garmentTexture = nil
      return false
    }
    guard let texture = try? TextureResource.generate(from: cgImage, options: .init(semantic: .color)) else {
      garmentTexture = nil
      return false
    }
    garmentTexture = texture
    return true
  }

  /// 받은 사진은 화면에서 시계 방향으로 90도 돌아가 있다. 픽셀을 되돌려 둔다.
  private func rotateCounterClockwise(_ image: UIImage) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let size = CGSize(width: image.size.height, height: image.size.width)
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    return renderer.image { ctx in
      ctx.cgContext.translateBy(x: 0, y: size.height)
      ctx.cgContext.rotate(by: -.pi / 2)
      image.draw(in: CGRect(x: 0, y: 0, width: image.size.width, height: image.size.height))
    }
  }

  /// 보낸 사진과 받은 사진을 비교해, 실제로 바뀐 옷 픽셀만 남긴다. 관절 다각형으로 자르지 않는다.
  private func garmentComposite(_ worn: UIImage) -> UIImage {
    guard let base = capturedPerson else { return worn }
    let canvas = base.size
    guard canvas.width > 2, canvas.height > 2 else { return worn }
    let aligned = aspectFilled(worn, canvas: canvas)
    let hull = expandedHull(in: canvas)
    if let masked = changedGarment(base: base, worn: aligned, canvas: canvas, hull: hull) {
      return masked
    }
    return clipToHull(aligned, canvas: canvas, hull: hull)
  }

  private func aspectFilled(_ image: UIImage, canvas: CGSize) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
    return renderer.image { ctx in
      UIColor.black.setFill()
      ctx.fill(CGRect(origin: .zero, size: canvas))
      let scale = max(canvas.width / max(image.size.width, 1), canvas.height / max(image.size.height, 1))
      let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
      let origin = CGPoint(x: (canvas.width - drawSize.width) / 2, y: (canvas.height - drawSize.height) / 2)
      image.draw(in: CGRect(origin: origin, size: drawSize))
    }
  }

  private func regionJoints() -> [BodyJoint] {
    switch category {
    case .bottom:
      return [.leftHip, .rightHip, .leftKnee, .rightKnee, .leftFoot, .rightFoot]
    case .dress:
      return [.neck, .leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftHand, .rightHand, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftFoot, .rightFoot]
    default:
      return [.neck, .leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftHand, .rightHand, .leftHip, .rightHip]
    }
  }

  private func expandedHull(in canvas: CGSize) -> [CGPoint] {
    let points = regionJoints().compactMap { joint -> CGPoint? in
      guard let norm = photoPoseNorm[joint] else { return nil }
      return CGPoint(x: norm.x * canvas.width, y: norm.y * canvas.height)
    }
    let hull = convexHull(points)
    guard hull.count >= 3 else { return hull }
    let center = hull.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
    let count = CGFloat(hull.count)
    let mid = CGPoint(x: center.x / count, y: center.y / count)
    return hull.map { point in
      CGPoint(x: mid.x + (point.x - mid.x) * 1.42, y: mid.y + (point.y - mid.y) * 1.42)
    }
  }

  private func convexHull(_ points: [CGPoint]) -> [CGPoint] {
    let sorted = points.sorted { lhs, rhs in
      lhs.x == rhs.x ? lhs.y < rhs.y : lhs.x < rhs.x
    }
    guard sorted.count >= 3 else { return sorted }
    func cross(_ origin: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
      (a.x - origin.x) * (b.y - origin.y) - (a.y - origin.y) * (b.x - origin.x)
    }
    var lower: [CGPoint] = []
    for point in sorted {
      while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 {
        lower.removeLast()
      }
      lower.append(point)
    }
    var upper: [CGPoint] = []
    for point in sorted.reversed() {
      while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 {
        upper.removeLast()
      }
      upper.append(point)
    }
    lower.removeLast()
    upper.removeLast()
    return lower + upper
  }

  private func contains(_ point: CGPoint, hull: [CGPoint]) -> Bool {
    guard hull.count >= 3 else { return true }
    var inside = false
    var previous = hull[hull.count - 1]
    for current in hull {
      let crosses = (current.y > point.y) != (previous.y > point.y)
      let x = (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y + 0.0001) + current.x
      if crosses, point.x < x {
        inside.toggle()
      }
      previous = current
    }
    return inside
  }

  /// 피부·배경처럼 거의 그대로인 픽셀은 지우고, 니트처럼 크게 바뀐 픽셀만 남긴다.
  private func changedGarment(base: UIImage, worn: UIImage, canvas: CGSize, hull: [CGPoint]) -> UIImage? {
    let width = Int(canvas.width.rounded(.down))
    let height = Int(canvas.height.rounded(.down))
    guard width > 2, height > 2,
          let before = bitmap(base, width: width, height: height),
          var after = bitmap(worn, width: width, height: height)
    else { return nil }
    var alpha = [UInt8](repeating: 0, count: width * height)
    var kept = 0
    for y in 0..<height {
      for x in 0..<width {
        let topLeft = CGPoint(x: CGFloat(x), y: CGFloat(y))
        guard contains(topLeft, hull: hull) else { continue }
        let pixel = ((height - 1 - y) * width + x) * 4
        let distance = max(
          abs(Int(before[pixel]) - Int(after[pixel])),
          abs(Int(before[pixel + 1]) - Int(after[pixel + 1])),
          abs(Int(before[pixel + 2]) - Int(after[pixel + 2]))
        )
        guard distance > 46 else { continue }
        let strength = min(255, (distance - 46) * 6)
        alpha[y * width + x] = UInt8(strength)
        kept += 1
      }
    }
    guard kept > width * height / 80 else { return nil }
    blurAlpha(&alpha, width: width, height: height, radius: 2)
    for index in alpha.indices where alpha[index] < 36 {
      alpha[index] = 0
    }
    for y in 0..<height {
      for x in 0..<width {
        let pixel = ((height - 1 - y) * width + x) * 4
        let cover = Float(alpha[y * width + x]) / 255
        after[pixel] = UInt8(Float(after[pixel]) * cover)
        after[pixel + 1] = UInt8(Float(after[pixel + 1]) * cover)
        after[pixel + 2] = UInt8(Float(after[pixel + 2]) * cover)
        after[pixel + 3] = alpha[y * width + x]
      }
    }
    return image(from: after, width: width, height: height)
  }

  private func blurAlpha(_ alpha: inout [UInt8], width: Int, height: Int, radius: Int) {
    var horizontal = alpha
    for y in 0..<height {
      for x in 0..<width {
        var sum = 0
        var count = 0
        for offset in -radius...radius {
          let sample = min(width - 1, max(0, x + offset))
          sum += Int(alpha[y * width + sample])
          count += 1
        }
        horizontal[y * width + x] = UInt8(sum / count)
      }
    }
    for x in 0..<width {
      for y in 0..<height {
        var sum = 0
        var count = 0
        for offset in -radius...radius {
          let sample = min(height - 1, max(0, y + offset))
          sum += Int(horizontal[sample * width + x])
          count += 1
        }
        alpha[y * width + x] = UInt8(sum / count)
      }
    }
  }

  private func clipToHull(_ image: UIImage, canvas: CGSize, hull: [CGPoint]) -> UIImage {
    guard hull.count >= 3 else { return image }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
    return renderer.image { ctx in
      let path = UIBezierPath()
      path.move(to: hull[0])
      for point in hull.dropFirst() { path.addLine(to: point) }
      path.close()
      ctx.cgContext.addPath(path.cgPath)
      ctx.cgContext.clip()
      image.draw(in: CGRect(origin: .zero, size: canvas))
    }
  }

  private func bitmap(_ image: UIImage, width: Int, height: Int) -> [UInt8]? {
    guard let cgImage = image.cgImage else { return nil }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let wrote = bytes.withUnsafeMutableBytes { raw -> Bool in
      guard let context = CGContext(
        data: raw.baseAddress,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      context.interpolationQuality = .high
      context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return wrote ? bytes : nil
  }

  private func image(from bytes: [UInt8], width: Int, height: Int) -> UIImage? {
    let data = Data(bytes)
    guard let provider = CGDataProvider(data: data as CFData),
          let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
          )
    else { return nil }
    return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
  }

  /// 받은 JPEG의 방향을 픽셀에 구워서 RealityKit이 그대로 붙이게 한다.
  private func rasterized(_ image: UIImage, opaque: Bool = true) -> CGImage? {
    let longest = max(image.size.width, image.size.height)
    let scale = min(1, 1280 / max(longest, 1))
    let size = CGSize(
      width: max(2, floor(image.size.width * scale)),
      height: max(2, floor(image.size.height * scale))
    )
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = opaque
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    let rendered = renderer.image { _ in
      if opaque {
        UIColor.black.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
      }
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    return rendered.cgImage
  }

  private func snapshotCanvas() -> (image: UIImage, map: WearUVMap)? {
    guard let frame = arView.session.currentFrame, arView.bounds.width > 2 else { return nil }
    let viewport = arView.bounds.size
    let bodies = frame.anchors.compactMap { $0 as? ARBodyAnchor }
    let body = chooseBody(bodies, camera: frame.camera.transform) ?? bodies.first
    let joints = body.flatMap { JointSnapshot.from(bodyAnchor: $0) }
    guard body != nil || guideLocked || guideEditing else { return nil }
    let ciImage = CIImage(cvPixelBuffer: frame.capturedImage)
    let context = CIContext()
    guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
    let upright = UIImage(cgImage: cgImage, scale: 1, orientation: .right)
    let canvasSize = CGSize(width: 720, height: max(720, floor(720 * viewport.height / viewport.width)))
    let canvas = UIGraphicsImageRenderer(size: canvasSize).image { _ in
      UIColor.black.setFill()
      UIRectFill(CGRect(origin: .zero, size: canvasSize))
      let scale = max(canvasSize.width / upright.size.width, canvasSize.height / upright.size.height)
      let drawSize = CGSize(width: upright.size.width * scale, height: upright.size.height * scale)
      let origin = CGPoint(x: (canvasSize.width - drawSize.width) / 2, y: (canvasSize.height - drawSize.height) / 2)
      upright.draw(in: CGRect(origin: origin, size: drawSize))
    }
    let screens = guidePixels(viewport: viewport)
    func uv(_ joint: BodyJoint, fallback: SIMD2<Float>) -> SIMD2<Float> {
      if let placed = screens[joint] {
        return SIMD2(
          min(0.98, max(0.02, Float(placed.x / viewport.width))),
          min(0.98, max(0.02, Float(placed.y / viewport.height)))
        )
      }
      if let body, let joints, let pixel = projectView(joints, body: body, joint: joint, frame: frame, viewport: viewport) {
        return SIMD2(
          min(0.98, max(0.02, Float(pixel.x / viewport.width))),
          min(0.98, max(0.02, Float(pixel.y / viewport.height)))
        )
      }
      return fallback
    }
    let shoulderUV = (SIMD2<Float>(0.42, 0.28) + SIMD2<Float>(0.58, 0.28)) * 0.5
    let hipUV = (SIMD2<Float>(0.44, 0.52) + SIMD2<Float>(0.56, 0.52)) * 0.5
    let map = WearUVMap(
      leftShoulder: uv(.leftShoulder, fallback: SIMD2(0.42, 0.28)),
      rightShoulder: uv(.rightShoulder, fallback: SIMD2(0.58, 0.28)),
      leftHip: uv(.leftHip, fallback: SIMD2(0.44, 0.52)),
      rightHip: uv(.rightHip, fallback: SIMD2(0.56, 0.52)),
      leftElbow: uv(.leftElbow, fallback: SIMD2(0.38, 0.40)),
      rightElbow: uv(.rightElbow, fallback: SIMD2(0.62, 0.40)),
      leftHand: uv(.leftHand, fallback: SIMD2(0.36, 0.50)),
      rightHand: uv(.rightHand, fallback: SIMD2(0.64, 0.50)),
      leftKnee: uv(.leftKnee, fallback: SIMD2(0.45, 0.70)),
      rightKnee: uv(.rightKnee, fallback: SIMD2(0.55, 0.70)),
      leftFoot: uv(.leftFoot, fallback: SIMD2(0.46, 0.86)),
      rightFoot: uv(.rightFoot, fallback: SIMD2(0.54, 0.86)),
      neck: uv(.neck, fallback: shoulderUV + (shoulderUV - hipUV) * 0.22),
      head: uv(.head, fallback: SIMD2(0.50, 0.18))
    )
    return (canvas, map)
  }

  private func shoulderCenter(_ joints: JointSnapshot) -> SIMD3<Float>? {
    guard let ls = joints.point(.leftShoulder), let rs = joints.point(.rightShoulder) else { return nil }
    return (ls + rs) * 0.5
  }

  private func cameraDirection(bodyAnchor: ARBodyAnchor, shoulderMid: SIMD3<Float>?) -> SIMD3<Float>? {
    guard let shoulderMid, let frame = arView.session.currentFrame else { return nil }
    let camera = frame.camera.transform.columns.3
    let local = bodyAnchor.transform.inverse * SIMD4<Float>(camera.x, camera.y, camera.z, 1)
    let dir = SIMD3<Float>(local.x, local.y, local.z) - shoulderMid
    let len = simd_length(dir)
    guard len > 0.001 else { return nil }
    return dir / len
  }

  func capturePersonJPEG() -> Data? {
    guard let frame = arView.session.currentFrame else { return nil }
    let ciImage = CIImage(cvPixelBuffer: frame.capturedImage)
    let context = CIContext()
    guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
    let image = UIImage(cgImage: cgImage, scale: 1, orientation: .right)
    return image.jpegData(compressionQuality: 0.85)
  }

  /// 움직임 테스트: 현재 카메라 프레임을 텍스처로 쓴다.
  func captureBootstrapTexture() {
    guard let frame = arView.session.currentFrame else { return }
    let ciImage = CIImage(cvPixelBuffer: frame.capturedImage)
    let context = CIContext()
    guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return }
    garmentTexture = try? TextureResource.generate(from: cgImage, options: .init(semantic: .color))
  }

  private func updateGarment(bodyAnchor: ARBodyAnchor) {
    guard let joints = JointSnapshot.from(bodyAnchor: bodyAnchor) else {
      bodyDetected = false
      latestJoints = nil
      return
    }
    if trackedBodyID != bodyAnchor.identifier {
      stabilizer.reset()
      trackedBodyID = bodyAnchor.identifier
      clearSkeleton()
    }
    trackingJoints = joints
    let stable = clipToBody(stabilizer.stabilize(joints), body: bodyAnchor)
    latestJoints = stable
    bodyDetected = true

    if showSkeleton {
      ensureBodyAnchor(bodyAnchor)
      if let parent = bodyAnchorEntity {
        drawSkeleton(joints: stable, parent: parent)
      }
    } else {
      clearSkeleton()
    }
    if !guideEditing, arView.bounds.width > 2 {
      if garmentTexture != nil, !photoPoseNorm.isEmpty {
        liveNorm = motionNorm(viewport: arView.bounds.size)
      } else if guideLocked {
        liveNorm = followedNorm(viewport: arView.bounds.size)
      }
    }

  }

  /// 받은 사진 전체를 현재 화면 앞에 두고, 촬영 뒤 움직인 만큼만 픽셀을 옮긴다.
  private func presentMovingPhoto() {
    guard let texture = garmentTexture, let frame = arView.session.currentFrame, arView.bounds.width > 2 else { return }
    let viewport = arView.bounds.size
    let rest = restPose()
    let current = motionPixels(viewport: viewport)
    guard let mesh = WornFrameWarp.movingPhoto(
      frame: frame,
      viewport: viewport,
      texture: texture,
      rest: rest,
      current: current,
      category: category
    ) else { return }
    let anchor = ensureCameraScreen()
    anchor.addChild(mesh)
    garmentEntity?.removeFromParent()
    garmentEntity = mesh
    photoPlaying = true
  }

  private func rememberMotionBaseline() {
    let viewport = arView.bounds.size
    guard viewport.width > 2 else { return }
    if guideEditing {
      photoPoseNorm = guideNorm
    } else if guideLocked {
      photoPoseNorm = followedNorm(viewport: viewport)
    } else if let map = wearMap {
      photoPoseNorm = map.guidePoints
    }
    photoArkitNorm = arkitNorm(viewport: viewport)
  }

  private func restPose() -> [BodyJoint: SIMD2<Float>] {
    let source = photoPoseNorm.isEmpty ? (wearMap?.guidePoints ?? [:]) : photoPoseNorm
    return source.mapValues { SIMD2(Float($0.x), Float($0.y)) }
  }

  private func motionNorm(viewport: CGSize) -> [BodyJoint: CGPoint] {
    let now = arkitNorm(viewport: viewport)
    var result: [BodyJoint: CGPoint] = [:]
    let basePose = photoPoseNorm.isEmpty ? followedNorm(viewport: viewport) : photoPoseNorm
    for (joint, base) in basePose {
      var point = base
      if let ref = photoArkitNorm[joint], let current = now[joint] {
        let dx = current.x - ref.x
        let dy = current.y - ref.y
        if abs(dx) < 0.45, abs(dy) < 0.45 {
          point = CGPoint(x: base.x + dx, y: base.y + dy)
        }
      }
      result[joint] = CGPoint(x: min(0.98, max(0.02, point.x)), y: min(0.98, max(0.02, point.y)))
    }
    return result
  }

  private func motionPixels(viewport: CGSize) -> [BodyJoint: CGPoint] {
    let norms = photoPoseNorm.isEmpty && garmentTexture == nil ? guidePixels(viewport: viewport) : motionNorm(viewport: viewport)
    var pixels: [BodyJoint: CGPoint] = [:]
    let source: [BodyJoint: CGPoint]
    if photoPoseNorm.isEmpty {
      source = guideLocked ? followedNorm(viewport: viewport) : guideNorm
    } else {
      source = norms
    }
    for (joint, norm) in source {
      pixels[joint] = CGPoint(x: norm.x * viewport.width, y: norm.y * viewport.height)
    }
    return pixels
  }

  private func arkitNorm(viewport: CGSize) -> [BodyJoint: CGPoint] {
    guard
      let frame = arView.session.currentFrame,
      let joints = trackingJoints ?? latestJoints,
      let bodyID = trackedBodyID,
      let body = frame.anchors.compactMap({ $0 as? ARBodyAnchor }).first(where: { $0.identifier == bodyID })
    else { return [:] }
    var result: [BodyJoint: CGPoint] = [:]
    for joint in BodyJoint.guideOrder {
      guard let pixel = projectView(joints, body: body, joint: joint, frame: frame, viewport: viewport) else { continue }
      result[joint] = CGPoint(x: pixel.x / viewport.width, y: pixel.y / viewport.height)
    }
    return result
  }

  /// 거울 프레임에 붙은 뼈는 버리고, 머리부터 발끝까지 정면인 몸만 고른다.
  func chooseBody(_ bodies: [ARBodyAnchor], camera: simd_float4x4?) -> ARBodyAnchor? {
    guard let frame = arView.session.currentFrame, arView.bounds.width > 2 else {
      framingNote = "카메라가 아직 없습니다."
      return nil
    }
    let viewport = arView.bounds.size
    var valid: [(body: ARBodyAnchor, span: Float, frontal: Bool)] = []
    var rejection = "머리부터 발끝까지, 거울 속 정면이 나오게 서 주세요."
    for body in bodies {
      guard let joints = JointSnapshot.from(bodyAnchor: body) else { continue }
      let check = frameCheck(body: body, joints: joints, frame: frame, viewport: viewport, camera: camera)
      if check.ok {
        valid.append((body, check.span ?? 0, check.frontal))
      } else {
        rejection = check.note
      }
    }
    guard var best = valid.max(by: { lhs, rhs in
      if lhs.frontal != rhs.frontal { return !lhs.frontal && rhs.frontal }
      return lhs.span < rhs.span
    }) else {
      framingNote = rejection
      return nil
    }
    if let id = trackedBodyID, let current = valid.first(where: { $0.body.identifier == id }) {
      if current.frontal || !best.frontal {
        best = current
      }
    }
    framingNote = best.frontal
      ? "정면 전신이 잡혔습니다. 이 상태에서 한 장만 보냅니다."
      : "몸은 잡혔습니다. 거울 속 가슴이 카메라를 보게 서 주세요."
    let chosen = best.body
    if trackedBodyID != chosen.identifier {
      stabilizer.reset()
      trackedBodyID = chosen.identifier
    }
    lastTrackedAt = CACurrentMediaTime()
    return chosen
  }

  private func frameCheck(
    body: ARBodyAnchor,
    joints: JointSnapshot,
    frame: ARFrame,
    viewport: CGSize,
    camera: simd_float4x4?
  ) -> (ok: Bool, note: String, span: Float?, frontal: Bool) {
    guard
      let leftShoulder = joints.point(.leftShoulder),
      let rightShoulder = joints.point(.rightShoulder),
      let leftHip = joints.point(.leftHip) ?? joints.point(.hips),
      let rightHip = joints.point(.rightHip) ?? joints.point(.hips)
    else {
      return (false, "어깨와 골반이 보여야 합니다. 전신이 나오게 서 주세요.", nil, false)
    }
    let shoulderY = (leftShoulder.y + rightShoulder.y) * 0.5
    let hipY = (leftHip.y + rightHip.y) * 0.5
    let shoulderMeters = simd_length(rightShoulder - leftShoulder)
    if let head = joints.point(.head), head.y < shoulderY + 0.02 {
      return (false, "관절 순서가 사람이 아닙니다. 거울 테두리에 붙은 점은 무시합니다.", nil, false)
    }
    if shoulderY < hipY + 0.06 {
      return (false, "관절 순서가 사람이 아닙니다. 거울 테두리에 붙은 점은 무시합니다.", nil, false)
    }
    if shoulderMeters < 0.08 || shoulderMeters > 0.9 {
      return (false, "어깨 간격이 사람 비율이 아닙니다.", nil, false)
    }
    if let leftFoot = joints.point(.leftFoot), let rightFoot = joints.point(.rightFoot),
       leftFoot.y > hipY + 0.05, rightFoot.y > hipY + 0.05 {
      return (false, "발이 골반보다 위에 있습니다.", nil, false)
    }
    var frontal = true
    if let camera {
      let cam = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
      let hip = SIMD3<Float>(body.transform.columns.3.x, body.transform.columns.3.y, body.transform.columns.3.z)
      let toward = simd_normalize(cam - hip)
      let chest = SIMD3<Float>(body.transform.columns.2.x, body.transform.columns.2.y, body.transform.columns.2.z)
      let facing = max(simd_dot(-chest, toward), simd_dot(chest, toward))
      frontal = facing > 0.12
    }
    _ = frame
    _ = viewport
    let top = joints.point(.head)?.y ?? joints.point(.neck)?.y ?? shoulderY
    return (true, "전신", top - hipY, frontal)
  }

  func capturePlacementFrame() -> (image: UIImage, map: WearUVMap)? {
    guard let shot = snapshotCanvas() else { return nil }
    capturedPerson = shot.image
    rememberMotionBaseline()
    return shot
  }

  func beginGuideEdit() {
    if guideLocked, !liveNorm.isEmpty {
      guideNorm = liveNorm
    } else {
      guideNorm = suggestedGuides()
    }
    guideEditing = true
    guideLocked = false
    showSkeleton = false
    placeDetail = "어깨는 몸 안쪽, 발은 신발 위로 옮긴 뒤 고정하세요. 고정 전에는 사진을 보내지 않습니다."
  }

  @discardableResult
  func lockGuides() -> String {
    guard
      guideNorm[.leftShoulder] != nil,
      guideNorm[.rightShoulder] != nil,
      guideNorm[.leftHip] != nil,
      guideNorm[.rightHip] != nil,
      guideNorm[.leftFoot] != nil,
      guideNorm[.rightFoot] != nil
    else {
      let message = "어깨, 골반, 발 점이 있어야 고정할 수 있습니다."
      placeDetail = message
      return message
    }
    let hip = hipMetrics(left: guideNorm[.leftHip] ?? CGPoint(x: 0.44, y: 0.52), right: guideNorm[.rightHip] ?? CGPoint(x: 0.56, y: 0.52), viewport: arView.bounds.size)
    lockHipMid = hip.mid
    lockHipSpan = max(0.02, hip.span)
    guideLocked = true
    guideEditing = false
    liveNorm = guideNorm
    let message = "점을 고정했습니다. 몸은 골반을 따라 움직이고, 어깨 너비와 발 위치는 지금 간격으로 유지됩니다."
    placeDetail = message
    return message
  }

  func dragGuide(_ joint: BodyJoint, translation: CGSize, in size: CGSize) {
    guard guideEditing, size.width > 2, size.height > 2 else { return }
    if dragStart[joint] == nil {
      dragStart[joint] = guideNorm[joint]
    }
    guard let origin = dragStart[joint] else { return }
    setGuide(
      joint,
      CGPoint(
        x: origin.x + translation.width / size.width,
        y: origin.y + translation.height / size.height
      )
    )
  }

  func endGuideDrag() {
    dragStart = [:]
  }

  func setGuide(_ joint: BodyJoint, _ point: CGPoint) {
    guard guideEditing else { return }
    var next = guideNorm
    next[joint] = CGPoint(
      x: min(0.98, max(0.02, point.x)),
      y: min(0.98, max(0.02, point.y))
    )
    guideNorm = next
  }

  private func suggestedGuides() -> [BodyJoint: CGPoint] {
    var points = BodyJoint.guideTemplate
    let viewport = arView.bounds.size
    guard viewport.width > 2, let frame = arView.session.currentFrame else { return tighten(points) }
    let bodies = frame.anchors.compactMap { $0 as? ARBodyAnchor }
    let body = chooseBody(bodies, camera: frame.camera.transform) ?? bodies.first
    guard let body, let joints = JointSnapshot.from(bodyAnchor: body) else { return tighten(points) }
    for joint in BodyJoint.guideOrder {
      if let pixel = projectView(joints, body: body, joint: joint, frame: frame, viewport: viewport) {
        points[joint] = CGPoint(x: pixel.x / viewport.width, y: pixel.y / viewport.height)
      }
    }
    return tighten(points)
  }

  private func tighten(_ points: [BodyJoint: CGPoint]) -> [BodyJoint: CGPoint] {
    var points = points
    guard let left = points[.leftShoulder], let right = points[.rightShoulder] else { return points }
    let mid = (left.x + right.x) * 0.5
    points[.leftShoulder] = CGPoint(x: mid + (left.x - mid) * 0.68, y: left.y)
    points[.rightShoulder] = CGPoint(x: mid + (right.x - mid) * 0.68, y: right.y)
    for joint in [BodyJoint.leftElbow, .rightElbow, .leftHand, .rightHand] {
      if let point = points[joint] {
        points[joint] = CGPoint(x: mid + (point.x - mid) * 0.78, y: point.y)
      }
    }
    pull(&points, .leftFoot, toward: .leftKnee, fraction: 0.26)
    pull(&points, .rightFoot, toward: .rightKnee, fraction: 0.26)
    return points
  }

  private func pull(_ points: inout [BodyJoint: CGPoint], _ joint: BodyJoint, toward other: BodyJoint, fraction: CGFloat) {
    guard let from = points[joint], let to = points[other] else { return }
    points[joint] = CGPoint(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction)
  }

  private func guidePixels(viewport: CGSize) -> [BodyJoint: CGPoint] {
    let source = guideEditing ? guideNorm : followedNorm(viewport: viewport)
    guard guideEditing || guideLocked else { return [:] }
    var pixels: [BodyJoint: CGPoint] = [:]
    for (joint, norm) in source {
      pixels[joint] = CGPoint(x: norm.x * viewport.width, y: norm.y * viewport.height)
    }
    return pixels
  }

  private func followedNorm(viewport: CGSize) -> [BodyJoint: CGPoint] {
    guard guideLocked else { return [:] }
    let hip = projectedHipMetrics(viewport: viewport)
    let mid = hip?.mid ?? lockHipMid
    let span = hip?.span ?? lockHipSpan
    let scale = min(1.35, max(0.72, span / max(lockHipSpan, 0.02)))
    var result: [BodyJoint: CGPoint] = [:]
    for (joint, norm) in guideNorm {
      result[joint] = CGPoint(
        x: min(0.98, max(0.02, mid.x + (norm.x - lockHipMid.x) * scale)),
        y: min(0.98, max(0.02, mid.y + (norm.y - lockHipMid.y) * scale))
      )
    }
    return result
  }

  private func projectedHipMetrics(viewport: CGSize) -> (mid: CGPoint, span: CGFloat)? {
    guard
      let frame = arView.session.currentFrame,
      let joints = latestJoints,
      let bodyID = trackedBodyID,
      let body = frame.anchors.compactMap({ $0 as? ARBodyAnchor }).first(where: { $0.identifier == bodyID }),
      let left = projectView(joints, body: body, joint: .leftHip, frame: frame, viewport: viewport),
      let right = projectView(joints, body: body, joint: .rightHip, frame: frame, viewport: viewport)
    else { return nil }
    return hipMetrics(
      left: CGPoint(x: left.x / viewport.width, y: left.y / viewport.height),
      right: CGPoint(x: right.x / viewport.width, y: right.y / viewport.height),
      viewport: viewport
    )
  }

  private func hipMetrics(left: CGPoint, right: CGPoint, viewport: CGSize) -> (mid: CGPoint, span: CGFloat) {
    let mid = CGPoint(x: (left.x + right.x) * 0.5, y: (left.y + right.y) * 0.5)
    let span = hypot((left.x - right.x) * viewport.width, (left.y - right.y) * viewport.height) / max(viewport.height, 1)
    return (mid, span)
  }

  private func projectView(
    _ joints: JointSnapshot,
    body: ARBodyAnchor,
    joint: BodyJoint,
    frame: ARFrame,
    viewport: CGSize
  ) -> CGPoint? {
    guard let local = joints.point(joint) else { return nil }
    let world = body.transform * SIMD4<Float>(local.x, local.y, local.z, 1)
    let point = frame.camera.projectPoint(
      SIMD3<Float>(world.x, world.y, world.z),
      orientation: .portrait,
      viewportSize: viewport
    )
    guard point.x.isFinite, point.y.isFinite else { return nil }
    return point
  }

  private func ensureBodyAnchor(_ bodyAnchor: ARBodyAnchor) {
    if bodyAnchorEntity == nil || trackedBodyID != bodyAnchor.identifier {
      bodyAnchorEntity?.removeFromParent()
      let anchor = AnchorEntity(anchor: bodyAnchor)
      anchor.name = "body-anchor"
      arView.scene.addAnchor(anchor)
      bodyAnchorEntity = anchor
    }
  }

  private func ensureCameraScreen() -> AnchorEntity {
    if let videoAnchor { return videoAnchor }
    let anchor = AnchorEntity(.camera)
    anchor.name = "worn-screen"
    arView.scene.addAnchor(anchor)
    videoAnchor = anchor
    return anchor
  }

  /// 골반이 화면 가운데 있을 때, 화면 가장자리나 골반에서 너무 먼 점은 그리지 않는다.
  private func clipToBody(_ joints: JointSnapshot, body: ARBodyAnchor) -> JointSnapshot {
    guard let frame = arView.session.currentFrame, arView.bounds.width > 2 else { return joints }
    let viewport = arView.bounds.size
    func project(_ local: SIMD3<Float>) -> CGPoint? {
      let world = body.transform * SIMD4<Float>(local.x, local.y, local.z, 1)
      let point = frame.camera.projectPoint(
        SIMD3<Float>(world.x, world.y, world.z),
        orientation: .portrait,
        viewportSize: viewport
      )
      guard point.x.isFinite, point.y.isFinite else { return nil }
      return point
    }
    guard
      let leftLocal = joints.point(.leftHip),
      let rightLocal = joints.point(.rightHip),
      let leftHip = project(leftLocal),
      let rightHip = project(rightLocal)
    else { return joints }
    let midX = (leftHip.x + rightHip.x) * 0.5
    guard midX > viewport.width * 0.15, midX < viewport.width * 0.85 else { return joints }
    let hipW = max(viewport.width * 0.08, hypot(leftHip.x - rightHip.x, leftHip.y - rightHip.y))
    var kept = JointSnapshot()
    for (joint, local) in joints.positions {
      guard let screen = project(local) else { continue }
      let onEdge = screen.x < viewport.width * 0.05 || screen.x > viewport.width * 0.95
        || screen.y < viewport.height * 0.04 || screen.y > viewport.height * 0.96
      let besideBody = abs(screen.x - midX) > hipW * 2.1
      if onEdge || besideBody { continue }
      kept.positions[joint] = local
    }
    guard kept.point(.leftHip) != nil, kept.point(.rightHip) != nil else { return joints }
    return kept
  }

  private func drawSkeleton(joints: JointSnapshot, parent: Entity) {
    clearSkeleton()
    for (_, position) in joints.positions {
      let dot = ModelEntity(
        mesh: .generateSphere(radius: 0.012),
        materials: [UnlitMaterial(color: .systemGreen)]
      )
      dot.position = position
      parent.addChild(dot)
      skeletonDots.append(dot)
    }
  }

  private func clearSkeleton() {
    for dot in skeletonDots {
      dot.removeFromParent()
    }
    skeletonDots.removeAll()
  }

  private func tickFPS() {
    let now = CACurrentMediaTime()
    frameTimes.append(now)
    frameTimes = frameTimes.filter { now - $0 < 1 }
    fps = Double(frameTimes.count)
  }
}

extension BodySessionController: ARSessionDelegate {
  nonisolated func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
    Task { @MainActor in
      guard !self.frameBusy else { return }
      self.frameBusy = true
      defer { self.frameBusy = false }
      self.tickFPS()
      let bodies = (session.currentFrame?.anchors ?? anchors).compactMap { $0 as? ARBodyAnchor }
      let camera = session.currentFrame?.camera.transform
      if let body = self.chooseBody(bodies, camera: camera) {
        self.updateGarment(bodyAnchor: body)
      } else {
        self.clearSkeleton()
        self.bodyDetected = false
      }
      self.presentMovingPhoto()
    }
  }

  nonisolated func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
    Task { @MainActor in
      let removed = anchors.contains { $0.identifier == self.trackedBodyID }
      if removed {
        self.bodyDetected = false
        self.latestJoints = nil
        self.trackedBodyID = nil
        self.lastTrackedAt = 0
        self.bodyAnchorEntity?.removeFromParent()
        self.bodyAnchorEntity = nil
        self.stabilizer.reset()
      }
    }
  }
}
