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

  private var bodyAnchorEntity: AnchorEntity?
  private var garmentEntity: ModelEntity?
  private var bootstrapTexture: TextureResource?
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

  /// 웹 ‘움직임 테스트’와 동일: 현재 프레임을 텍스처로 고정한 뒤 바디 메시에 붙인다.
  func captureBootstrapTexture() {
    guard let frame = arView.session.currentFrame else { return }
    let ciImage = CIImage(cvPixelBuffer: frame.capturedImage)
    let context = CIContext()
    guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return }
    bootstrapTexture = try? TextureResource.generate(from: cgImage, options: .init(semantic: .color))
  }

  private func updateGarment(bodyAnchor: ARBodyAnchor) {
    guard let joints = JointSnapshot.from(bodyAnchor: bodyAnchor) else {
      bodyDetected = false
      return
    }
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
    guard let meshEntity = GarmentMeshBuilder.makeTorsoAndArms(joints: joints, texture: bootstrapTexture) else {
      return
    }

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
        self.trackedBodyID = nil
        self.bodyAnchorEntity = nil
        self.garmentEntity = nil
        self.arView.scene.anchors.removeAll()
      }
    }
  }
}
