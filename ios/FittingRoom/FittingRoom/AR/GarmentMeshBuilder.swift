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
    wearMap: WearUVMap? = nil,
    towardCamera: SIMD3<Float>? = nil,
    tint: UIColor = UIColor(red: 0.86, green: 0.84, blue: 0.8, alpha: 0.94)
  ) -> ModelEntity? {
    if category == .bottom {
      return makeLegs(
        joints: joints, texture: texture, widthScale: widthScale, lengthScale: lengthScale, wearMap: wearMap, tint: tint
      )
    }
    return makeTorso(
      joints: joints,
      texture: texture,
      widthScale: widthScale,
      lengthScale: lengthScale,
      wearMap: wearMap,
      towardCamera: towardCamera,
      tint: tint
    )
  }

  private static func makeTorso(
    joints: JointSnapshot,
    texture: TextureResource?,
    widthScale: Float,
    lengthScale: Float,
    wearMap: WearUVMap?,
    towardCamera: SIMD3<Float>?,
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
    var down = hipMid - shoulderMid
    if down.y > -0.12 {
      down = SIMD3<Float>(0, -max(0.42, simd_length(across) * 1.35), 0)
    }
    let forward = chestForward(across: across, down: down, towardCamera: towardCamera)
    let skin: Float = 0.03

    let shoulderSpan = min(max(simd_length(across), 0.30), 0.52)
    let half = shoulderSpan * 0.5 * widthScale
    let right = simd_length(across) > 0.001 ? simd_normalize(across) : SIMD3<Float>(1, 0, 0)
    let torsoLen = min(max(simd_length(down), 0.32), shoulderSpan * 2.15) * lengthScale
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
    appendGrid(&positions, &uvs, &indices, grid, rows, cols, vMax: 0.62) { u, v in
      guard let wearMap else { return nil }
      let top = mix(wearMap.leftShoulder, wearMap.rightShoulder, t: u)
      let bottom = mix(wearMap.leftHip, wearMap.rightHip, t: u)
      return mix(top, bottom, t: v)
    }

    appendLimbTube(
      chain: limbChain(joints, upper: .leftShoulder, middle: .leftElbow, lower: .leftHand),
      chainUV: wearMap.map { [$0.leftShoulder, $0.leftElbow, $0.leftHand] },
      radius: min(0.07, 0.045 * widthScale),
      positions: &positions,
      uvs: &uvs,
      indices: &indices,
      u0: 0.02
    )
    appendLimbTube(
      chain: limbChain(joints, upper: .rightShoulder, middle: .rightElbow, lower: .rightHand),
      chainUV: wearMap.map { [$0.rightShoulder, $0.rightElbow, $0.rightHand] },
      radius: min(0.07, 0.045 * widthScale),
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
    wearMap: WearUVMap?,
    tint: UIColor
  ) -> ModelEntity? {
    var positions: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []
    let radius = min(0.09, 0.055 * widthScale)
    appendLimbTube(
      chain: scaledLeg(joints, left: true, lengthScale: lengthScale),
      chainUV: wearMap.map { [$0.leftHip, $0.leftKnee, $0.leftFoot] },
      radius: radius,
      positions: &positions,
      uvs: &uvs,
      indices: &indices,
      u0: 0.15
    )
    appendLimbTube(
      chain: scaledLeg(joints, left: false, lengthScale: lengthScale),
      chainUV: wearMap.map { [$0.rightHip, $0.rightKnee, $0.rightFoot] },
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
    chainUV: [SIMD2<Float>]?,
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
        let v0 = Float(r) / Float(rows)
        let v1 = Float(r + 1) / Float(rows)
        uvs.append(contentsOf: [
          limbUV(chainUV, u0: u0, t: v0, side: s, sides: sides),
          limbUV(chainUV, u0: u0, t: v0, side: s + 1, sides: sides),
          limbUV(chainUV, u0: u0, t: v1, side: s + 1, sides: sides),
          limbUV(chainUV, u0: u0, t: v1, side: s, sides: sides),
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
    return clampChain([a, b, c], maxSegment: 0.48)
  }

  private static func clampChain(_ chain: [SIMD3<Float>], maxSegment: Float) -> [SIMD3<Float>] {
    guard var previous = chain.first else { return [] }
    var clamped = [previous]
    for point in chain.dropFirst() {
      let delta = point - previous
      let len = simd_length(delta)
      let next = len > maxSegment && len > 0.001 ? previous + delta * (maxSegment / len) : point
      clamped.append(next)
      previous = next
    }
    return clamped
  }

  private static func scaledLeg(_ joints: JointSnapshot, left: Bool, lengthScale: Float) -> [SIMD3<Float>] {
    let hip = joints.point(left ? .leftHip : .rightHip) ?? joints.point(.hips)
    let knee = joints.point(left ? .leftKnee : .rightKnee)
    let foot = joints.point(left ? .leftFoot : .rightFoot)
    guard let hip, let foot else { return [] }
    let dir = simd_length(foot - hip) > 0.001 ? simd_normalize(foot - hip) : SIMD3<Float>(0, -1, 0)
    let len = min(simd_length(foot - hip), 1.05) * lengthScale
    let mid = hip + dir * len * (knee == nil ? 0.5 : 0.48)
    return [hip, mid, hip + dir * len]
  }

  private static func chestForward(
    across: SIMD3<Float>,
    down: SIMD3<Float>,
    towardCamera: SIMD3<Float>?
  ) -> SIMD3<Float> {
    let cross = simd_cross(across, down)
    var normal = simd_length(cross) < 0.0001 ? SIMD3<Float>(0, 0, 1) : simd_normalize(cross)
    if let towardCamera, simd_dot(normal, towardCamera) < 0 {
      normal = -normal
    }
    return normal
  }

  private static func mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, t: Float) -> SIMD2<Float> {
    a + (b - a) * t
  }

  private static func limbUV(
    _ chainUV: [SIMD2<Float>]?,
    u0: Float,
    t: Float,
    side: Int,
    sides: Int
  ) -> SIMD2<Float> {
    let ang = Float(side) / Float(sides) * 2 * .pi
    if let chainUV, chainUV.count >= 2 {
      let center = uvAlong(chainUV, t)
      let ahead = uvAlong(chainUV, min(1, t + 0.08))
      var tangent = ahead - center
      if simd_length(tangent) < 0.0001 { tangent = SIMD2<Float>(0, 1) }
      let perp = simd_normalize(SIMD2<Float>(-tangent.y, tangent.x))
      return center + perp * (cos(ang) * 0.018)
    }
    let u = u0 + Float(side % sides) / Float(sides) * 0.22
    return SIMD2<Float>(u, 0.55 + t * 0.4)
  }

  private static func uvAlong(_ chain: [SIMD2<Float>], _ t: Float) -> SIMD2<Float> {
    guard chain.count >= 2 else { return chain.first ?? .zero }
    let clamped = min(1, max(0, t))
    let scaled = clamped * Float(chain.count - 1)
    let index = min(chain.count - 2, Int(scaled))
    let local = scaled - Float(index)
    return chain[index] + (chain[index + 1] - chain[index]) * local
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
    vMax: Float,
    wornUV: (Float, Float) -> SIMD2<Float>?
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
        let v0 = Float(r) / Float(rows)
        let v1 = Float(r + 1) / Float(rows)
        let uv00 = wornUV(u0, v0) ?? SIMD2<Float>(u0, v0 * vMax)
        let uv10 = wornUV(u1, v0) ?? SIMD2<Float>(u1, v0 * vMax)
        let uv11 = wornUV(u1, v1) ?? SIMD2<Float>(u1, v1 * vMax)
        let uv01 = wornUV(u0, v1) ?? SIMD2<Float>(u0, v1 * vMax)
        uvs.append(contentsOf: [uv00, uv10, uv11, uv01])
        indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
      }
    }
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
    descriptor.primitives = .triangles(doubleSided(indices))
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
