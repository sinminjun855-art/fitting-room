import ARKit
import RealityKit
import simd
import UIKit

/// 입은 사진 한 장을 카메라 평면에 붙이고, 관절이 화면에서 움직인 만큼만 옷 픽셀을 옮긴다.
enum WornFrameWarp {
  static func make(
    joints: JointSnapshot,
    bodyAnchor: ARBodyAnchor,
    frame: ARFrame,
    viewport: CGSize,
    base: WearUVMap,
    texture: TextureResource,
    category: GarmentCategory,
    widthScale: Float,
    lengthScale: Float,
    screenPoints: [BodyJoint: CGPoint] = [:]
  ) -> ModelEntity? {
    let projector = Projector(
      joints: joints,
      body: bodyAnchor,
      frame: frame,
      viewport: viewport,
      screenPoints: screenPoints
    )
    var positions: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []
    let span = shoulderSpan(projector) ?? 80
    let half = min(72, max(10, span * 0.16 * CGFloat(widthScale)))

    if category == .bottom {
      addLeg(projector, .leftHip, .leftKnee, .leftFoot, base.leftHip, base.leftKnee, base.leftFoot, lengthScale, half, &positions, &uvs, &indices)
      addLeg(projector, .rightHip, .rightKnee, .rightFoot, base.rightHip, base.rightKnee, base.rightFoot, lengthScale, half, &positions, &uvs, &indices)
    } else {
      guard let shirt = shirtQuad(projector, base: base, widthScale: widthScale, lengthScale: lengthScale, toFeet: category == .dress) else {
        return nil
      }
      guard addGrid(shirt, projector, &positions, &uvs, &indices) else { return nil }
      addRibbon(
        points: chain(projector, .leftShoulder, .leftElbow, .leftHand),
        uvs: [base.leftShoulder, base.leftElbow, mix2(base.leftElbow, base.leftHand, 0.42)],
        halfWidth: half,
        projector: projector,
        positions: &positions,
        uvs: &uvs,
        indices: &indices
      )
      addRibbon(
        points: chain(projector, .rightShoulder, .rightElbow, .rightHand),
        uvs: [base.rightShoulder, base.rightElbow, mix2(base.rightElbow, base.rightHand, 0.42)],
        halfWidth: half,
        projector: projector,
        positions: &positions,
        uvs: &uvs,
        indices: &indices
      )
      if category == .dress {
        addLeg(projector, .leftHip, .leftKnee, .leftFoot, base.leftHip, base.leftKnee, base.leftFoot, lengthScale, half, &positions, &uvs, &indices)
        addLeg(projector, .rightHip, .rightKnee, .rightFoot, base.rightHip, base.rightKnee, base.rightFoot, lengthScale, half, &positions, &uvs, &indices)
      }
    }

    return entity(positions: positions, uvs: uvs, indices: indices, texture: texture)
  }

  /// 받은 사진은 화면과 1:1로 두고, 몸 전체 이동은 따르되 부위별 변형은 작게 제한한다.
  static func movingPhoto(
    frame: ARFrame,
    viewport: CGSize,
    texture: TextureResource,
    rest: [BodyJoint: SIMD2<Float>],
    current: [BodyJoint: CGPoint],
    category: GarmentCategory
  ) -> ModelEntity? {
    guard viewport.width > 2, viewport.height > 2 else { return nil }
    var controls: [(joint: BodyJoint, uv: SIMD2<Float>, screen: SIMD2<Float>)] = []
    for (joint, uv) in rest {
      let pixel = current[joint] ?? CGPoint(x: CGFloat(uv.x) * viewport.width, y: CGFloat(uv.y) * viewport.height)
      let screen = SIMD2(
        Float(min(1.15, max(-0.15, pixel.x / viewport.width))),
        Float(min(1.15, max(-0.15, pixel.y / viewport.height)))
      )
      controls.append((joint, uv, screen))
    }
    guard controls.count >= 4 else { return nil }

    let columns = 16
    let rows = 24
    var positions: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []
    var ids: [[UInt32]] = []
    for row in 0...rows {
      let v = Float(row) / Float(rows)
      var line: [UInt32] = []
      for col in 0...columns {
        let u = Float(col) / Float(columns)
        let uv = SIMD2<Float>(u, v)
        let placed = warp(uv, controls: controls, category: category)
        line.append(UInt32(positions.count))
        positions.append(cameraPoint(placed.x, placed.y, projection: frame.camera.projectionMatrix(
          for: .portrait,
          viewportSize: viewport,
          zNear: 0.05,
          zFar: 5
        )))
        uvs.append(SIMD2(u, 1 - v))
      }
      ids.append(line)
    }
    for row in 0..<rows {
      for col in 0..<columns {
        let a = ids[row][col]
        let b = ids[row][col + 1]
        let d = ids[row + 1][col]
        let e = ids[row + 1][col + 1]
        indices.append(contentsOf: [a, b, e, a, e, d])
      }
    }
    return entity(positions: positions, uvs: uvs, indices: indices, texture: texture, transparent: true)
  }

  /// 사진 전체가 몸통과 함께 움직이고, 관절 차이는 화면의 9%까지만 더한다.
  private static func warp(
    _ uv: SIMD2<Float>,
    controls: [(joint: BodyJoint, uv: SIMD2<Float>, screen: SIMD2<Float>)],
    category: GarmentCategory
  ) -> SIMD2<Float> {
    let drivers = controls.filter { drives($0.joint, category: category) }
    let used = drivers.count >= 3 ? drivers : controls
    let torsoPoints = used.filter { isTorso($0.joint, category: category) }
    let anchors = torsoPoints.isEmpty ? used : torsoPoints
    var torso = SIMD2<Float>(repeating: 0)
    for item in anchors {
      torso += item.screen - item.uv
    }
    torso /= Float(anchors.count)

    var weight: Float = 0
    var residual = SIMD2<Float>(repeating: 0)
    let limit: Float = 0.09
    for item in used {
      var local = (item.screen - item.uv) - torso
      let localLength = simd_length(local)
      if localLength > limit {
        local *= limit / localLength
      }
      let distance = simd_distance(uv, item.uv)
      let influence = 1 / (distance * distance + 0.0025)
      residual += local * influence
      weight += influence
    }
    if weight > 0 {
      residual /= weight
    }
    return uv + torso + residual
  }

  private static func drives(_ joint: BodyJoint, category: GarmentCategory) -> Bool {
    switch category {
    case .bottom:
      return [.hips, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftFoot, .rightFoot].contains(joint)
    case .dress:
      return joint != .head && joint != .spine7
    default:
      return [.neck, .leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftHand, .rightHand, .hips, .leftHip, .rightHip].contains(joint)
    }
  }

  private static func isTorso(_ joint: BodyJoint, category: GarmentCategory) -> Bool {
    if category == .bottom {
      return joint == .hips || joint == .leftHip || joint == .rightHip
    }
    return joint == .neck || joint == .leftShoulder || joint == .rightShoulder || joint == .leftHip || joint == .rightHip || joint == .hips
  }

  /// 받은 사진의 픽셀이 촬영 화면과 같은 자리에 있게 한다. 좌표는 카메라 로컬이다.
  private static func cameraPoint(_ sx: Float, _ sy: Float, projection: simd_float4x4) -> SIMD3<Float> {
    let cover: Float = 1
    let depth: Float = 0.55
    let ndcX = (sx * 2 - 1) * cover
    let ndcY = (1 - sy * 2) * cover
    let xScale = max(abs(projection.columns.0.x), 0.01)
    let yScale = max(abs(projection.columns.1.y), 0.01)
    return SIMD3(ndcX * depth / xScale, ndcY * depth / yScale, -depth)
  }

  private static func onPlane(frame: ARFrame, viewport: CGSize, point: CGPoint) -> SIMD3<Float>? {
    let clamped = CGPoint(
      x: min(viewport.width - 1, max(1, point.x)),
      y: min(viewport.height - 1, max(1, point.y))
    )
    let camera = frame.camera.transform
    let forward = simd_normalize(-SIMD3<Float>(camera.columns.2.x, camera.columns.2.y, camera.columns.2.z))
    var plane = matrix_identity_float4x4
    plane.columns.0 = camera.columns.0
    plane.columns.1 = camera.columns.1
    plane.columns.2 = camera.columns.2
    let origin = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z) + forward * 1.2
    plane.columns.3 = SIMD4<Float>(origin.x, origin.y, origin.z, 1)
    if let hit = frame.camera.unprojectPoint(clamped, ontoPlane: plane, orientation: .portrait, viewportSize: viewport),
       hit.x.isFinite, hit.y.isFinite, hit.z.isFinite {
      return hit
    }
    let ndcX = Float(clamped.x / viewport.width) * 2 - 1
    let ndcY = 1 - Float(clamped.y / viewport.height) * 2
    let right = SIMD3<Float>(camera.columns.0.x, camera.columns.0.y, camera.columns.0.z)
    let up = SIMD3<Float>(camera.columns.1.x, camera.columns.1.y, camera.columns.1.z)
    let halfHeight: Float = 0.78
    let halfWidth = halfHeight * Float(viewport.width / max(viewport.height, 1))
    return origin + right * ndcX * halfWidth + up * ndcY * halfHeight
  }

  private struct Quad {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomLeft: CGPoint
    var bottomRight: CGPoint
    var uvTopLeft: SIMD2<Float>
    var uvTopRight: SIMD2<Float>
    var uvBottomLeft: SIMD2<Float>
    var uvBottomRight: SIMD2<Float>
  }

  /// 상의 윗단은 목 아래, 아랫단은 골반(원피스는 발 쪽)에만 둔다. 얼굴 위로 올리지 않는다.
  private static func shirtQuad(
    _ projector: Projector,
    base: WearUVMap,
    widthScale: Float,
    lengthScale: Float,
    toFeet: Bool
  ) -> Quad? {
    guard var left = projector.screen(.leftShoulder), var right = projector.screen(.rightShoulder) else { return nil }
    guard
      let rawLeftHip = projector.screen(.leftHip) ?? projector.screen(.hips),
      let rawRightHip = projector.screen(.rightHip) ?? projector.screen(.hips)
    else { return nil }

    let shoulderY = (left.y + right.y) * 0.5
    let hipY = (rawLeftHip.y + rawRightHip.y) * 0.5
    let bodyH = max(hipY - shoulderY, 36)
    if let neck = projector.screen(.neck) ?? projector.screen(.head) {
      let collar = neck.y + bodyH * 0.10
      left.y = max(left.y, collar)
      right.y = max(right.y, collar)
    }

    let scale = CGFloat(min(1.35, max(0.85, widthScale)))
    let midX = (left.x + right.x) * 0.5
    left.x = midX + (left.x - midX) * scale
    right.x = midX + (right.x - midX) * scale
    var hipLeft = rawLeftHip
    var hipRight = rawRightHip
    let hipMid = (hipLeft.x + hipRight.x) * 0.5
    hipLeft.x = hipMid + (hipLeft.x - hipMid) * scale
    hipRight.x = hipMid + (hipRight.x - hipMid) * scale

    let farLeft = toFeet ? (projector.screen(.leftFoot) ?? hipLeft) : hipLeft
    let farRight = toFeet ? (projector.screen(.rightFoot) ?? hipRight) : hipRight
    let fraction = CGFloat(min(1.15, max(0.62, lengthScale)))
    var hemLeft = mix(left, farLeft, toFeet ? min(fraction, 1) : fraction)
    var hemRight = mix(right, farRight, toFeet ? min(fraction, 1) : fraction)
    if !toFeet, fraction > 1,
       let kneeLeft = projector.screen(.leftKnee),
       let kneeRight = projector.screen(.rightKnee) {
      let extra = min(fraction - 1, 0.28)
      hemLeft = mix(hipLeft, kneeLeft, extra)
      hemRight = mix(hipRight, kneeRight, extra)
    }
    let lowestTop = (left.y + right.y) * 0.5 + bodyH * 0.40
    hemLeft.y = max(hemLeft.y, lowestTop)
    hemRight.y = max(hemRight.y, lowestTop)

    let sample = min(1, Float(toFeet ? min(fraction, 1) : min(fraction, 1)))
    let farUVLeft = toFeet ? base.leftFoot : base.leftHip
    let farUVRight = toFeet ? base.rightFoot : base.rightHip
    return Quad(
      topLeft: left,
      topRight: right,
      bottomLeft: hemLeft,
      bottomRight: hemRight,
      uvTopLeft: base.leftShoulder,
      uvTopRight: base.rightShoulder,
      uvBottomLeft: mix2(base.leftShoulder, farUVLeft, sample),
      uvBottomRight: mix2(base.rightShoulder, farUVRight, sample)
    )
  }

  private static func addLeg(
    _ projector: Projector,
    _ hip: BodyJoint,
    _ knee: BodyJoint,
    _ foot: BodyJoint,
    _ hipUV: SIMD2<Float>,
    _ kneeUV: SIMD2<Float>,
    _ footUV: SIMD2<Float>,
    _ lengthScale: Float,
    _ halfWidth: CGFloat,
    _ positions: inout [SIMD3<Float>],
    _ uvs: inout [SIMD2<Float>],
    _ indices: inout [UInt32]
  ) {
    guard let hipPoint = projector.screen(hip), let footPoint = projector.screen(foot) else { return }
    let fraction = CGFloat(min(1.1, max(0.62, lengthScale)))
    let end = mix(hipPoint, footPoint, fraction)
    let kneePoint = projector.screen(knee) ?? mix(hipPoint, end, 0.5)
    let useKnee = kneePoint.y > hipPoint.y && kneePoint.y < end.y
    let bend = useKnee ? kneePoint : mix(hipPoint, end, 0.5)
    let endUV = mix2(hipUV, footUV, Float(min(fraction, 1)))
    let bendUV = useKnee ? kneeUV : mix2(hipUV, endUV, 0.5)
    addRibbon(
      points: [hipPoint, bend, end],
      uvs: [hipUV, bendUV, endUV],
      halfWidth: halfWidth,
      projector: projector,
      positions: &positions,
      uvs: &uvs,
      indices: &indices
    )
  }

  private static func addGrid(
    _ quad: Quad,
    _ projector: Projector,
    _ positions: inout [SIMD3<Float>],
    _ uvs: inout [SIMD2<Float>],
    _ indices: inout [UInt32]
  ) -> Bool {
    let rows = 8
    let cols = 6
    var ids: [[UInt32]] = []
    for row in 0...rows {
      let v = CGFloat(row) / CGFloat(rows)
      let left = mix(quad.topLeft, quad.bottomLeft, v)
      let right = mix(quad.topRight, quad.bottomRight, v)
      let uvLeft = mix2(quad.uvTopLeft, quad.uvBottomLeft, Float(v))
      let uvRight = mix2(quad.uvTopRight, quad.uvBottomRight, Float(v))
      var line: [UInt32] = []
      for col in 0...cols {
        let u = CGFloat(col) / CGFloat(cols)
        guard let world = projector.world(mix(left, right, u)) else { return false }
        line.append(UInt32(positions.count))
        positions.append(world)
        uvs.append(mix2(uvLeft, uvRight, Float(u)))
      }
      ids.append(line)
    }
    for row in 0..<rows {
      for col in 0..<cols {
        let a = ids[row][col]
        let b = ids[row][col + 1]
        let d = ids[row + 1][col]
        let e = ids[row + 1][col + 1]
        indices.append(contentsOf: [a, b, e, a, e, d])
      }
    }
    return true
  }

  private static func addRibbon(
    points: [CGPoint],
    uvs source: [SIMD2<Float>],
    halfWidth: CGFloat,
    projector: Projector,
    positions: inout [SIMD3<Float>],
    uvs: inout [SIMD2<Float>],
    indices: inout [UInt32]
  ) {
    guard points.count >= 2, points.count == source.count else { return }
    var sideA: [UInt32] = []
    var sideB: [UInt32] = []
    for index in 0..<points.count {
      let previous = points[max(0, index - 1)]
      let next = points[min(points.count - 1, index + 1)]
      var direction = CGPoint(x: next.x - previous.x, y: next.y - previous.y)
      let length = hypot(direction.x, direction.y)
      if length < 0.001 {
        direction = CGPoint(x: 0, y: 1)
      } else {
        direction = CGPoint(x: direction.x / length, y: direction.y / length)
      }
      let normal = CGPoint(x: -direction.y, y: direction.x)
      let left = CGPoint(x: points[index].x + normal.x * halfWidth, y: points[index].y + normal.y * halfWidth)
      let right = CGPoint(x: points[index].x - normal.x * halfWidth, y: points[index].y - normal.y * halfWidth)
      guard let worldLeft = projector.world(left), let worldRight = projector.world(right) else { return }
      sideA.append(UInt32(positions.count))
      positions.append(worldLeft)
      uvs.append(source[index])
      sideB.append(UInt32(positions.count))
      positions.append(worldRight)
      uvs.append(source[index])
    }
    guard sideA.count >= 2 else { return }
    for index in 0..<(sideA.count - 1) {
      let a = sideA[index]
      let b = sideB[index]
      let d = sideA[index + 1]
      let e = sideB[index + 1]
      indices.append(contentsOf: [a, b, e, a, e, d])
    }
  }

  private static func chain(
    _ projector: Projector,
    _ upper: BodyJoint,
    _ middle: BodyJoint,
    _ lower: BodyJoint
  ) -> [CGPoint] {
    guard let a = projector.screen(upper), let hand = projector.screen(lower) else { return [] }
    let b = projector.screen(middle) ?? mix(a, hand, 0.5)
    let forearm = mix(b, hand, 0.42)
    return [a, b, forearm]
  }

  private static func shoulderSpan(_ projector: Projector) -> CGFloat? {
    guard let left = projector.screen(.leftShoulder), let right = projector.screen(.rightShoulder) else { return nil }
    return max(24, hypot(right.x - left.x, right.y - left.y))
  }

  private static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
  }

  private static func mix2(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> {
    a + (b - a) * t
  }

  private static func entity(
    positions: [SIMD3<Float>],
    uvs: [SIMD2<Float>],
    indices: [UInt32],
    texture: TextureResource,
    transparent: Bool = false
  ) -> ModelEntity? {
    guard positions.count >= 3, positions.count == uvs.count, indices.count >= 3 else { return nil }
    guard positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && abs($0.x) < 30 && abs($0.y) < 30 && abs($0.z) < 30 }) else {
      return nil
    }
    var descriptor = MeshDescriptor(name: "worn-video")
    descriptor.positions = MeshBuffers.Positions(positions)
    descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
    descriptor.primitives = .triangles(doubleSided(indices))
    guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return nil }
    var material = UnlitMaterial()
    material.color = .init(tint: .white, texture: .init(texture))
    if transparent {
      material.blending = .transparent(opacity: .init(scale: 1))
    }
    let model = ModelEntity(mesh: mesh, materials: [material])
    model.name = "worn-video"
    return model
  }

  private static func doubleSided(_ indices: [UInt32]) -> [UInt32] {
    var both = indices
    var index = 0
    while index + 2 < indices.count {
      both.append(indices[index])
      both.append(indices[index + 2])
      both.append(indices[index + 1])
      index += 3
    }
    return both
  }

  private struct Projector {
    let joints: JointSnapshot
    let body: ARBodyAnchor
    let frame: ARFrame
    let viewport: CGSize
    let plane: simd_float4x4
    let screenPoints: [BodyJoint: CGPoint]

    init(joints: JointSnapshot, body: ARBodyAnchor, frame: ARFrame, viewport: CGSize, screenPoints: [BodyJoint: CGPoint]) {
      self.joints = joints
      self.body = body
      self.frame = frame
      self.viewport = viewport
      self.screenPoints = screenPoints
      let camera = frame.camera.transform
      let forward = simd_normalize(-SIMD3<Float>(camera.columns.2.x, camera.columns.2.y, camera.columns.2.z))
      var plane = matrix_identity_float4x4
      plane.columns.0 = camera.columns.0
      plane.columns.1 = camera.columns.1
      plane.columns.2 = camera.columns.2
      let origin = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z) + forward * 1.15
      plane.columns.3 = SIMD4<Float>(origin.x, origin.y, origin.z, 1)
      self.plane = plane
    }

    func screen(_ joint: BodyJoint) -> CGPoint? {
      if let placed = screenPoints[joint], placed.x.isFinite, placed.y.isFinite {
        return placed
      }
      guard let local = joints.point(joint) else { return nil }
      let world = body.transform * SIMD4<Float>(local.x, local.y, local.z, 1)
      let point = frame.camera.projectPoint(
        SIMD3<Float>(world.x, world.y, world.z),
        orientation: .portrait,
        viewportSize: viewport
      )
      guard point.x.isFinite, point.y.isFinite else { return nil }
      let margin = max(viewport.width, viewport.height) * 0.45
      if point.x < -margin || point.y < -margin || point.x > viewport.width + margin || point.y > viewport.height + margin {
        return nil
      }
      return point
    }

    func world(_ point: CGPoint) -> SIMD3<Float>? {
      guard let hit = frame.camera.unprojectPoint(point, ontoPlane: plane, orientation: .portrait, viewportSize: viewport) else {
        return nil
      }
      guard hit.x.isFinite, hit.y.isFinite, hit.z.isFinite else { return nil }
      let camera = SIMD3<Float>(frame.camera.transform.columns.3.x, frame.camera.transform.columns.3.y, frame.camera.transform.columns.3.z)
      guard simd_length(hit - camera) < 4 else { return nil }
      return hit
    }
  }
}
