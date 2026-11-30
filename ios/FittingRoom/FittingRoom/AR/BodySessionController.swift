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
  @Published private(set) var latestJoints: JointSnapshot?

  private var bodyAnchorEntity: AnchorEntity?
  private var garmentEntity: ModelEntity?
  private var garmentTexture: TextureResource?
  private var widthScale: Float = 1
  private var lengthScale: Float = 1
  private var category: GarmentCategory = .top
  private var frameTimes: [CFTimeInterval] = []
  private var skeletonDots: [ModelEntity] = []
  private var trackedBodyID: UUID?

  func start() {
    guard ARBodyTrackingConfiguration.isSupported else {
      unsupported = true
      return
    }

    arView.renderOptions.insert(.disableMotionBlur)
    arView.renderOptions.insert(.disableDepthOfField)

    let config = ARBodyTrackingConfiguration()
    config.automaticSkeletonScaleEstimationEnabled = true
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
    setWornImage(image)
  }

  func updateFit(category: GarmentCategory, widthScale: Float, lengthScale: Float) {
    self.category = category
    self.widthScale = max(0.82, min(1.45, widthScale))
    self.lengthScale = max(0.85, min(1.35, lengthScale))
  }

  func setWornImage(_ image: UIImage?) {
    if let image, let cgImage = image.cgImage {
      garmentTexture = try? TextureResource.generate(from: cgImage, options: .init(semantic: .color))
    }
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
    latestJoints = joints
    bodyDetected = true

    if trackedBodyID != bodyAnchor.identifier {
      arView.scene.anchors.removeAll()
      let anchor = AnchorEntity(anchor: bodyAnchor)
      anchor.name = "body-anchor"
      arView.scene.addAnchor(anchor)
      bodyAnchorEntity = anchor
      trackedBodyID = bodyAnchor.identifier
      garmentEntity = nil
      clearSkeleton()
    }

    guard let parent = bodyAnchorEntity else { return }
    guard let meshEntity = GarmentMeshBuilder.make(
      joints: joints,
      texture: garmentTexture,
      category: category,
      widthScale: widthScale,
      lengthScale: lengthScale
    ) else { return }

    garmentEntity?.removeFromParent()
    parent.addChild(meshEntity)
    garmentEntity = meshEntity

    if showSkeleton {
      drawSkeleton(joints: joints, parent: parent)
    } else {
      clearSkeleton()
    }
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
      for anchor in anchors {
        guard let body = anchor as? ARBodyAnchor else { continue }
        self.updateGarment(bodyAnchor: body)
      }
    }
  }

  nonisolated func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
    Task { @MainActor in
      let removed = anchors.contains { $0.identifier == self.trackedBodyID }
      if removed {
        self.bodyDetected = false
        self.latestJoints = nil
        self.trackedBodyID = nil
        self.bodyAnchorEntity = nil
        self.garmentEntity = nil
        self.arView.scene.anchors.removeAll()
      }
    }
  }
}
