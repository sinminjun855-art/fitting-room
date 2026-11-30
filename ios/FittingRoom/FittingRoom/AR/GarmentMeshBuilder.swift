import RealityKit
import simd
import UIKit

/// 어깨·엉덩이·팔 관절로 상의 메시를 매 프레임 다시 만든다. Canvas 2D 워프 대신 GPU 메시.
enum GarmentMeshBuilder {
  static func make(
    joints: JointSnapshot,
    texture: TextureResource?,
    category: GarmentCategory,
    widthScale: Float,
    tint: UIColor = UIColor(red: 0.82, green: 0.78, blue: 0.72, alpha: 0.92)
  ) -> ModelEntity? {
    if category == .bottom {
      return makeLegs(joints: joints, texture: texture, widthScale: widthScale, tint: tint)
    }
    return makeTorsoAndArms(joints: joints, texture: texture, widthScale: widthScale, tint: tint)
  }

  static func makeTorsoAndArms(
    joints: JointSnapshot,
    texture: TextureResource?,
    widthScale: Float = 1,
    tint: UIColor = UIColor(red: 0.82, green: 0.78, blue: 0.72, alpha: 0.92)
  ) -> ModelEntity? {
    guard
      var ls = joints.point(.leftShoulder),
      var rs = joints.point(.rightShoulder),
      var lh = joints.point(.leftHip) ?? joints.point(.hips),
      var rh = joints.point(.rightHip) ?? joints.point(.hips)
    else { return nil }

    // 사이즈 너비 배율: 몸통 중심 기준 좌우로 벌리거나 좁힌다.
    let center = (ls + rs + lh + rh) / 4
    func scaleX(_ p: SIMD3<Float>) -> SIMD3<Float> {
      SIMD3(center.x + (p.x - center.x) * widthScale, p.y, p.z)
    }
    ls = scaleX(ls)
    rs = scaleX(rs)
    lh = scaleX(lh)
    rh = scaleX(rh)

    var positions: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    func addQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>,
                 uvA: SIMD2<Float>, uvB: SIMD2<Float>, uvC: SIMD2<Float>, uvD: SIMD2<Float>) {
      let base = UInt32(positions.count)
      positions.append(contentsOf: [a, b, c, d])
      uvs.append(contentsOf: [uvA, uvB, uvC, uvD])
      indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }

    // 몸통: 어깨–엉덩이 격자 (가로 4, 세로 5)
    let rows = 5
    let cols = 4
    var grid: [[SIMD3<Float>]] = []
    for r in 0...rows {
      let v = Float(r) / Float(rows)
      var row: [SIMD3<Float>] = []
      for c in 0...cols {
        let u = Float(c) / Float(cols)
        let top = mix(ls, rs, t: u)
        let bottom = mix(lh, rh, t: u)
        row.append(mix(top, bottom, t: v))
      }
      grid.append(row)
    }
    for r in 0..<rows {
      for c in 0..<cols {
        let a = grid[r][c]
        let b = grid[r][c + 1]
        let d = grid[r + 1][c]
        let e = grid[r + 1][c + 1]
        let u0 = Float(c) / Float(cols)
        let u1 = Float(c + 1) / Float(cols)
        let v0 = Float(r) / Float(rows) * 0.55
        let v1 = Float(r + 1) / Float(rows) * 0.55
        addQuad(a, b, e, d,
                uvA: SIMD2<Float>(u0, v0), uvB: SIMD2<Float>(u1, v0),
                uvC: SIMD2<Float>(u1, v1), uvD: SIMD2<Float>(u0, v1))
      }
    }

    // 팔 띠
    appendArm(joints: joints, left: true, positions: &positions, uvs: &uvs, indices: &indices)
    appendArm(joints: joints, left: false, positions: &positions, uvs: &uvs, indices: &indices)

    var descriptor = MeshDescriptor(name: "garment")
    descriptor.positions = MeshBuffers.Positions(positions)
    descriptor.primitives = .triangles(indices)
    descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)

    guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return nil }

    var material = UnlitMaterial()
    if let texture {
      material.color = .init(texture: .init(texture))
    } else {
      material.color = .init(tint: tint)
    }

    let entity = ModelEntity(mesh: mesh, materials: [material])
    entity.name = "garment"
    return entity
  }

  static func makeLegs(
    joints: JointSnapshot,
    texture: TextureResource?,
    widthScale: Float,
    tint: UIColor
  ) -> ModelEntity? {
    guard
      let lh = joints.point(.leftHip) ?? joints.point(.hips),
      let rh = joints.point(.rightHip) ?? joints.point(.hips)
    else { return nil }

    var positions: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    func addBand(hip: SIMD3<Float>, knee: SIMD3<Float>?, ankle: SIMD3<Float>?, left: Bool) {
      let mid = knee ?? mix(hip, ankle ?? hip, t: 0.5)
      let tip = ankle ?? mix(hip, mid, t: 1.4)
      let chain = [hip, mid, tip]
      let half: Float = 0.06 * widthScale
      for r in 0..<6 {
        let t0 = Float(r) / 6
        let t1 = Float(r + 1) / 6
        let p0 = mix(chain[0], chain[min(2, Int(t0 * 2) + 1)], t: t0)
        // simplify: lerp along chain via pointAlong helper
        let a0 = pointAlong(chain, t0)
        let a1 = pointAlong(chain, t1)
        let side = left ? SIMD3<Float>(-1, 0, 0) : SIMD3<Float>(1, 0, 0)
        let base = UInt32(positions.count)
        let b0 = a0 + side * half
        let b1 = a0 - side * half * 0.35
        let b2 = a1 - side * half * 0.35
        let b3 = a1 + side * half
        positions.append(contentsOf: [b1, b0, b3, b2])
        let u: Float = left ? 0.2 : 0.6
        uvs.append(contentsOf: [
          SIMD2<Float>(u, t0), SIMD2<Float>(u + 0.15, t0),
          SIMD2<Float>(u + 0.15, t1), SIMD2<Float>(u, t1),
        ])
        indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        _ = p0
      }
    }

    let lk = joints.point(.leftKnee)
    let rk = joints.point(.rightKnee)
    let lf = joints.point(.leftFoot)
    let rf = joints.point(.rightFoot)
    addBand(hip: lh, knee: lk, ankle: lf, left: true)
    addBand(hip: rh, knee: rk, ankle: rf, left: false)

    guard !positions.isEmpty else { return nil }
    var descriptor = MeshDescriptor(name: "garment-legs")
    descriptor.positions = MeshBuffers.Positions(positions)
    descriptor.primitives = .triangles(indices)
    descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
    guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return nil }
    var material = UnlitMaterial()
    if let texture {
      material.color = .init(texture: .init(texture))
    } else {
      material.color = .init(tint: tint)
    }
    return ModelEntity(mesh: mesh, materials: [material])
  }

  private static func appendArm(
    joints: JointSnapshot,
    left: Bool,
    positions: inout [SIMD3<Float>],
    uvs: inout [SIMD2<Float>],
    indices: inout [UInt32]
  ) {
    let shoulder = joints.point(left ? .leftShoulder : .rightShoulder)
    let elbow = joints.point(left ? .leftElbow : .rightElbow)
    let hand = joints.point(left ? .leftHand : .rightHand)
    guard let shoulder, let hand else { return }
    let mid = elbow ?? mix(shoulder, hand, t: 0.5)
    let chain = [shoulder, mid, hand]
    let halfStart: Float = 0.045
    let halfEnd: Float = 0.028
    let rows = 6
    let cols = 3

    func outward(at i: Int) -> SIMD3<Float> {
      let a = chain[max(0, i - 1)]
      let b = chain[min(chain.count - 1, i + 1)]
      let dir = simd_normalize(b - a)
      // 대략 몸통에서 멀어지는 쪽(±X)
      let side = left ? SIMD3<Float>(-1, 0, 0) : SIMD3<Float>(1, 0, 0)
      let n = simd_normalize(simd_cross(dir, SIMD3<Float>(0, 0, 1)) + side * 0.01)
      return n
    }

    for r in 0..<rows {
      let t0 = Float(r) / Float(rows)
      let t1 = Float(r + 1) / Float(rows)
      let p0 = pointAlong(chain, t0)
      let p1 = pointAlong(chain, t1)
      let h0 = halfStart + (halfEnd - halfStart) * t0
      let h1 = halfStart + (halfEnd - halfStart) * t1
      let n0 = outward(at: Int(t0 * Float(chain.count - 1)))
      let n1 = outward(at: Int(t1 * Float(chain.count - 1)))
      for c in 0..<cols {
        let u0 = Float(c) / Float(cols)
        let u1 = Float(c + 1) / Float(cols)
        let a = p0 + n0 * (-h0 + 2 * h0 * u0)
        let b = p0 + n0 * (-h0 + 2 * h0 * u1)
        let d = p1 + n1 * (-h1 + 2 * h1 * u0)
        let e = p1 + n1 * (-h1 + 2 * h1 * u1)
        let base = UInt32(positions.count)
        positions.append(contentsOf: [a, b, e, d])
        let sleeveU: Float = left ? 0.05 : 0.75
        let uvA = SIMD2<Float>(sleeveU + u0 * 0.2, 0.55 + t0 * 0.4)
        let uvB = SIMD2<Float>(sleeveU + u1 * 0.2, 0.55 + t0 * 0.4)
        let uvC = SIMD2<Float>(sleeveU + u1 * 0.2, 0.55 + t1 * 0.4)
        let uvD = SIMD2<Float>(sleeveU + u0 * 0.2, 0.55 + t1 * 0.4)
        uvs.append(contentsOf: [uvA, uvB, uvC, uvD])
        indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
      }
    }
  }

  private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> {
    a + (b - a) * t
  }

  private static func pointAlong(_ chain: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
    guard chain.count >= 2 else { return chain.first ?? .zero }
    let clamped = max(0, min(1, t))
    var lengths: [Float] = []
    var total: Float = 0
    for i in 0..<(chain.count - 1) {
      let len = simd_length(chain[i + 1] - chain[i])
      lengths.append(len)
      total += len
    }
    var travel = clamped * max(total, 0.0001)
    for i in 0..<lengths.count {
      let span = lengths[i]
      if travel <= span || i == lengths.count - 1 {
        let local = span > 0 ? travel / span : 0
        return mix(chain[i], chain[i + 1], t: local)
      }
      travel -= span
    }
    return chain.last!
  }
}
