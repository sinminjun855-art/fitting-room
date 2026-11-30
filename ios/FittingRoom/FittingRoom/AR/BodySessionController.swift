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
    guard setWornImage(image) else { return false }
    guard let frame = arView.session.currentFrame else { return false }
    let bodies = frame.anchors.compactMap { $0 as? ARBodyAnchor }
    guard let body = chooseBody(bodies, camera: frame.camera.transform) else { return false }
    updateGarment(bodyAnchor: body)
    return garmentEntity != nil
  }

  func updateFit(category: GarmentCategory, widthScale: Float, lengthScale: Float) {
    self.category = category
    self.widthScale = max(0.82, min(1.45, widthScale))
    self.lengthScale = max(0.85, min(1.35, lengthScale))
  }

  @discardableResult
  func setWornImage(_ image: UIImage?) -> Bool {
    guard let image, let cgImage = rasterized(image) else {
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

  /// 받은 JPEG의 방향을 픽셀에 구워서 RealityKit이 그대로 붙이게 한다.
  private func rasterized(_ image: UIImage) -> CGImage? {
    let longest = max(image.size.width, image.size.height)
    let scale = min(1, 1280 / max(longest, 1))
    let size = CGSize(
      width: max(2, floor(image.size.width * scale)),
      height: max(2, floor(image.size.height * scale))
    )
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    let rendered = renderer.image { _ in
      UIColor.black.setFill()
      UIRectFill(CGRect(origin: .zero, size: size))
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    return rendered.cgImage
  }

  private func snapshotCanvas() -> (image: UIImage, map: WearUVMap)? {
    guard
      let frame = arView.session.currentFrame,
      let body = chooseBody(frame.anchors.compactMap { $0 as? ARBodyAnchor }, camera: frame.camera.transform),
      let joints = JointSnapshot.from(bodyAnchor: body)
    else { return nil }
    let ciImage = CIImage(cvPixelBuffer: frame.capturedImage)
    let context = CIContext()
    guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
    let upright = UIImage(cgImage: cgImage, scale: 1, orientation: .right)
    let canvasSize = CGSize(width: 720, height: 1280)
    let fitted = fittedRect(imageSize: upright.size, canvas: canvasSize)
    let canvas = UIGraphicsImageRenderer(size: canvasSize).image { _ in
      UIColor.black.setFill()
      UIRectFill(CGRect(origin: .zero, size: canvasSize))
      upright.draw(in: fitted)
    }
    let viewport = CGSize(width: upright.size.width * upright.scale, height: upright.size.height * upright.scale)
    func project(_ joint: BodyJoint, fallback: SIMD2<Float>) -> SIMD2<Float> {
      guard let local = joints.point(joint) else { return fallback }
      let world = body.transform * SIMD4<Float>(local.x, local.y, local.z, 1)
      let point = frame.camera.projectPoint(
        SIMD3<Float>(world.x, world.y, world.z),
        orientation: .portrait,
        viewportSize: viewport
      )
      let x = fitted.minX + (point.x / max(viewport.width, 1)) * fitted.width
      let y = fitted.minY + (point.y / max(viewport.height, 1)) * fitted.height
      return SIMD2(
        min(0.98, max(0.02, Float(x / canvasSize.width))),
        min(0.98, max(0.02, Float(y / canvasSize.height)))
      )
    }
    let shoulderUV = (SIMD2<Float>(0.32, 0.32) + SIMD2<Float>(0.68, 0.32)) * 0.5
    let hipUV = (SIMD2<Float>(0.38, 0.58) + SIMD2<Float>(0.62, 0.58)) * 0.5
    let map = WearUVMap(
      leftShoulder: project(.leftShoulder, fallback: SIMD2(0.32, 0.32)),
      rightShoulder: project(.rightShoulder, fallback: SIMD2(0.68, 0.32)),
      leftHip: project(.leftHip, fallback: SIMD2(0.38, 0.58)),
      rightHip: project(.rightHip, fallback: SIMD2(0.62, 0.58)),
      leftElbow: project(.leftElbow, fallback: SIMD2(0.22, 0.46)),
      rightElbow: project(.rightElbow, fallback: SIMD2(0.78, 0.46)),
      leftHand: project(.leftHand, fallback: SIMD2(0.16, 0.60)),
      rightHand: project(.rightHand, fallback: SIMD2(0.84, 0.60)),
      leftKnee: project(.leftKnee, fallback: SIMD2(0.40, 0.74)),
      rightKnee: project(.rightKnee, fallback: SIMD2(0.60, 0.74)),
      leftFoot: project(.leftFoot, fallback: SIMD2(0.40, 0.92)),
      rightFoot: project(.rightFoot, fallback: SIMD2(0.60, 0.92)),
      neck: project(.neck, fallback: shoulderUV + (shoulderUV - hipUV) * 0.22),
      head: project(.head, fallback: shoulderUV + (shoulderUV - hipUV) * 0.48)
    )
    return (canvas, map)
  }

  private func fittedRect(imageSize: CGSize, canvas: CGSize) -> CGRect {
    guard imageSize.width > 1, imageSize.height > 1 else {
      return CGRect(origin: .zero, size: canvas)
    }
    let scale = min(canvas.width / imageSize.width, canvas.height / imageSize.height)
    let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    return CGRect(
      x: (canvas.width - size.width) / 2,
      y: (canvas.height - size.height) / 2,
      width: size.width,
      height: size.height
    )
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

    guard
      let texture = garmentTexture,
      let map = wearMap,
      let frame = arView.session.currentFrame,
      arView.bounds.width > 2
    else { return }
    let viewport = arView.bounds.size
    let mesh = WornFrameWarp.make(
      joints: stable,
      bodyAnchor: bodyAnchor,
      frame: frame,
      viewport: viewport,
      base: map,
      texture: texture,
      category: category,
      widthScale: widthScale,
      lengthScale: lengthScale
    )
    guard let mesh else { return }
    garmentEntity?.removeFromParent()
    let anchor = ensureVideoAnchor()
    anchor.addChild(mesh)
    garmentEntity = mesh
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
    snapshotCanvas()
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

  private func ensureVideoAnchor() -> AnchorEntity {
    if let videoAnchor { return videoAnchor }
    let anchor = AnchorEntity(world: matrix_identity_float4x4)
    anchor.name = "worn-video"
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
      self.tickFPS()
      let bodies = (session.currentFrame?.anchors ?? anchors).compactMap { $0 as? ARBodyAnchor }
      let camera = session.currentFrame?.camera.transform
      guard let body = self.chooseBody(bodies, camera: camera) else {
        self.clearSkeleton()
        self.bodyDetected = false
        return
      }
      self.updateGarment(bodyAnchor: body)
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
        self.bodyAnchorEntity = nil
        self.videoAnchor = nil
        self.garmentEntity = nil
        self.stabilizer.reset()
        self.arView.scene.anchors.removeAll()
      }
    }
  }
}
