import RealityKit
import simd
import UIKit

/// 관절 뼈 위에 옷을 붙인다. 사이즈 배율은 뼈를 옮기지 않고 천의 폭·기장만 바꾼다.
enum GarmentMeshBuilder {
  static func make(
    joints: JointSnapshot,
    texture: TextureResource?,
    category: GarmentCategory,
    widthScale: Float,
    lengthScale: Float,
    tint: UIColor = UIColor(red: 0.86, green: 0.84, blue: 0.8, alpha: 0.94)
  ) -> ModelEntity? {
    if category == .bottom {
      return makeLegs(joints: joints, texture: texture, widthScale: widthScale, lengthScale: lengthScale, tint: tint)
    }
    return makeTorso(joints: joints, texture: texture, widthScale: widthScale, lengthScale: lengthScale, tint: tint)
  }

  private static func makeTorso(
    joints: JointSnapshot,
    texture: TextureResource?,
    widthScale: Float,
    lengthScale: Float,
    tint: UIColor
  ) -> ModelEntity? {
    guard
      let ls = joints.point(.leftShoulder),
      let rs = joints.point(.rightShoulder)
    else { return nil }
    let lh = joints.point(.leftHip) ?? joints.point(.hips) ?? (ls + SIMD3<Float>(0, -0.45, 0))
    let rh = joints.point(.rightHip) ?? joints.point(.hips) ?? (rs + SIMD3<Float>(0, -0.45, 0))

    let shoulderMid = (ls + rs) * 0.5
    let hipMid = (lh + rh) * 0.5
    let across = rs - ls
    let down = hipMid - shoulderMid
    let forward = chestForward(across: across, down: down)
    let skin: Float = 0.035

    let shoulderSpan = max(simd_length(across), 0.2)
    let half = shoulderSpan * 0.5 * widthScale
    let right = simd_length(across) > 0.001 ? simd_normalize(across) : SIMD3<Float>(1, 0, 0)
    let torsoLen = max(simd_length(down), 0.25) * lengthScale
    let downDir = simd_length(down) > 0.001 ? simd_normalize(down) : SIMD3<Float>(0, -1, 0)

    var positions: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    let rows = 6
    let cols = 5
    var grid: [[SIMD3<Float>]] = []
    for r in 0...rows {
      let v = Float(r) / Float(rows)
      let center = shoulderMid + downDir * (torsoLen * v) + forward * skin
      var row: [SIMD3<Float>] = []
      for c in 0...cols {
        let u = Float(c) / Float(cols)
        let side = (u - 0.5) * 2 * half
        row.append(center + right * side)
      }
      grid.append(row)
    }
    appendGrid(&positions, &uvs, &indices, grid, rows, cols, vMax: 0.62)

    appendLimbTube(
      chain: limbChain(joints, upper: .leftShoulder, middle: .leftElbow, lower: .leftHand),
      radius: 0.045 * widthScale,
      positions: &positions,
      uvs: &uvs,
      indices: &indices,
      u0: 0.02
    )
    appendLimbTube(
      chain: limbChain(joints, upper: .rightShoulder, middle: .rightElbow, lower: .rightHand),
      radius: 0.045 * widthScale,
      positions: &positions,
      uvs: &uvs,
      indices: &indices,
      u0: 0.72
    )

    return entity(positions: positions, uvs: uvs, indices: indices, texture: texture, tint: tint, name: "top")
  }

  private static func makeLegs(
    joints: JointSnapshot,
    texture: TextureResource?,
    widthScale: Float,
    lengthScale: Float,
    tint: UIColor
  ) -> ModelEntity? {
    var positions: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []
    let radius = 0.055 * widthScale
    appendLimbTube(
      chain: scaledLeg(joints, left: true, lengthScale: lengthScale),
      radius: radius,
      positions: &positions,
      uvs: &uvs,
      indices: &indices,
      u0: 0.15
    )
    appendLimbTube(
      chain: scaledLeg(joints, left: false, lengthScale: lengthScale),
      radius: radius,
      positions: &positions,
      uvs: &uvs,
      indices: &indices,
      u0: 0.55
    )
    return entity(positions: positions, uvs: uvs, indices: indices, texture: texture, tint: tint, name: "bottom")
  }

  /// 뼈 중심선을 축으로 한 관. 중심은 관절 위에 있고, 반지름만 사이즈로 바뀐다.
  private static func appendLimbTube(
    chain: [SIMD3<Float>],
    radius: Float,
    positions: inout [SIMD3<Float>],
    uvs: inout [SIMD2<Float>],
    indices: inout [UInt32],
    u0: Float
  ) {
    guard chain.count >= 2 else { return }
    let sides = 6
    let rows = 8
    var rings: [[SIMD3<Float>]] = []
    for r in 0...rows {
      let t = Float(r) / Float(rows)
      let center = pointAlong(chain, t)
      let tangent = tangentAlong(chain, t)
      let (n, b) = frame(tangent)
      var ring: [SIMD3<Float>] = []
      for s in 0..<sides {
        let ang = Float(s) / Float(sides) * 2 * .pi
        ring.append(center + (n * cos(ang) + b * sin(ang)) * radius)
      }
      rings.append(ring)
    }
    for r in 0..<rows {
      for s in 0..<sides {
        let s2 = (s + 1) % sides
        let a = rings[r][s]
        let bpt = rings[r][s2]
        let d = rings[r + 1][s]
        let e = rings[r + 1][s2]
        let base = UInt32(positions.count)
        positions.append(contentsOf: [a, bpt, e, d])
        let ua = u0 + Float(s) / Float(sides) * 0.22
        let ub = u0 + Float(s + 1) / Float(sides) * 0.22
        let v0 = Float(r) / Float(rows)
        let v1 = Float(r + 1) / Float(rows)
        uvs.append(contentsOf: [
          SIMD2<Float>(ua, 0.55 + v0 * 0.4),
          SIMD2<Float>(ub, 0.55 + v0 * 0.4),
          SIMD2<Float>(ub, 0.55 + v1 * 0.4),
          SIMD2<Float>(ua, 0.55 + v1 * 0.4),
        ])
        indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
      }
    }
  }

  private static func limbChain(
    _ joints: JointSnapshot,
    upper: BodyJoint,
    middle: BodyJoint,
    lower: BodyJoint
  ) -> [SIMD3<Float>] {
    guard let a = joints.point(upper), let c = joints.point(lower) else { return [] }
    let b = joints.point(middle) ?? (a + c) * 0.5
    return [a, b, c]
  }

  private static func scaledLeg(_ joints: JointSnapshot, left: Bool, lengthScale: Float) -> [SIMD3<Float>] {
    let hip = joints.point(left ? .leftHip : .rightHip) ?? joints.point(.hips)
    let knee = joints.point(left ? .leftKnee : .rightKnee)
    let foot = joints.point(left ? .leftFoot : .rightFoot)
    guard let hip, let foot else { return [] }
    let dir = simd_length(foot - hip) > 0.001 ? simd_normalize(foot - hip) : SIMD3<Float>(0, -1, 0)
    let len = simd_length(foot - hip) * lengthScale
    let mid = hip + dir * len * (knee == nil ? 0.5 : 0.48)
    return [hip, mid, hip + dir * len]
  }

  private static func chestForward(across: SIMD3<Float>, down: SIMD3<Float>) -> SIMD3<Float> {
    let cross = simd_cross(across, down)
    if simd_length(cross) < 0.0001 { return SIMD3<Float>(0, 0, 1) }
    return simd_normalize(cross)
  }

  private static func frame(_ tangent: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
    let t = simd_length(tangent) > 0.0001 ? simd_normalize(tangent) : SIMD3<Float>(0, -1, 0)
    let helper: SIMD3<Float> = abs(t.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
    let n = simd_normalize(simd_cross(helper, t))
    let b = simd_normalize(simd_cross(t, n))
    return (n, b)
  }

  private static func tangentAlong(_ chain: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
    let a = pointAlong(chain, max(0, t - 0.05))
    let b = pointAlong(chain, min(1, t + 0.05))
    return b - a
  }

  private static func pointAlong(_ chain: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
    guard chain.count >= 2 else { return chain.first ?? .zero }
    var lengths: [Float] = []
    var total: Float = 0
    for i in 0..<(chain.count - 1) {
      let len = simd_length(chain[i + 1] - chain[i])
      lengths.append(len)
      total += len
    }
    var travel = min(1, max(0, t)) * max(total, 0.0001)
    for i in 0..<lengths.count {
      let span = lengths[i]
      if travel <= span || i == lengths.count - 1 {
        let local = span > 0 ? travel / span : 0
        return chain[i] + (chain[i + 1] - chain[i]) * local
      }
      travel -= span
    }
    return chain.last ?? .zero
  }

  private static func appendGrid(
    _ positions: inout [SIMD3<Float>],
    _ uvs: inout [SIMD2<Float>],
    _ indices: inout [UInt32],
    _ grid: [[SIMD3<Float>]],
    _ rows: Int,
    _ cols: Int,
    vMax: Float
  ) {
    for r in 0..<rows {
      for c in 0..<cols {
        let a = grid[r][c]
        let b = grid[r][c + 1]
        let d = grid[r + 1][c]
        let e = grid[r + 1][c + 1]
        let base = UInt32(positions.count)
        positions.append(contentsOf: [a, b, e, d])
        let u0 = Float(c) / Float(cols)
        let u1 = Float(c + 1) / Float(cols)
        let v0 = Float(r) / Float(rows) * vMax
        let v1 = Float(r + 1) / Float(rows) * vMax
        uvs.append(contentsOf: [
          SIMD2<Float>(u0, v0), SIMD2<Float>(u1, v0),
          SIMD2<Float>(u1, v1), SIMD2<Float>(u0, v1),
        ])
        indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
      }
    }
  }

  private static func entity(
    positions: [SIMD3<Float>],
    uvs: [SIMD2<Float>],
    indices: [UInt32],
    texture: TextureResource?,
    tint: UIColor,
    name: String
  ) -> ModelEntity? {
    guard positions.count >= 3 else { return nil }
    var descriptor = MeshDescriptor(name: name)
    descriptor.positions = MeshBuffers.Positions(positions)
    descriptor.primitives = .triangles(indices)
    descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
    guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return nil }
    var material = UnlitMaterial()
    if let texture {
      material.color = .init(tint: .white, texture: .init(texture))
    } else {
      material.color = .init(tint: tint)
    }
    let entity = ModelEntity(mesh: mesh, materials: [material])
    entity.name = name
    return entity
  }
}
