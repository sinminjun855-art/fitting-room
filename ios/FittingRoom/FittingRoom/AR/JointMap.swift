import ARKit
import simd

/// ARKit 바디 스켈레톤에서 피팅에 쓰는 관절만 고른다.
enum BodyJoint: String, CaseIterable {
  case hips = "hips_joint"
  case spine7 = "spine_7_joint"
  case neck = "neck_1_joint"
  case head = "head_joint"
  case leftShoulder = "left_shoulder_1_joint"
  case rightShoulder = "right_shoulder_1_joint"
  case leftElbow = "left_forearm_joint"
  case rightElbow = "right_forearm_joint"
  case leftHand = "left_hand_joint"
  case rightHand = "right_hand_joint"
  case leftHip = "left_upLeg_joint"
  case rightHip = "right_upLeg_joint"
  case leftKnee = "left_leg_joint"
  case rightKnee = "right_leg_joint"
  case leftFoot = "left_foot_joint"
  case rightFoot = "right_foot_joint"
}

struct JointSnapshot {
  var positions: [BodyJoint: SIMD3<Float>] = [:]

  func point(_ joint: BodyJoint) -> SIMD3<Float>? {
    positions[joint]
  }

  static func from(bodyAnchor: ARBodyAnchor) -> JointSnapshot? {
    let skeleton = bodyAnchor.skeleton
    var positions: [BodyJoint: SIMD3<Float>] = [:]
    for joint in BodyJoint.allCases {
      let name = ARSkeleton.JointName(rawValue: joint.rawValue)
      let index = skeleton.definition.index(for: name)
      guard index != NSNotFound, index >= 0, index < skeleton.jointModelTransforms.count else {
        continue
      }
      let model = skeleton.jointModelTransforms[index]
      positions[joint] = SIMD3<Float>(model.columns.3.x, model.columns.3.y, model.columns.3.z)
    }
    guard positions[.leftShoulder] != nil, positions[.rightShoulder] != nil else { return nil }
    return JointSnapshot(positions: positions)
  }
}

/// Decart가 돌려준 입은 장면 안에서, 촬영 당시 관절이 있던 픽셀.
struct WearUVMap {
  var leftShoulder: SIMD2<Float>
  var rightShoulder: SIMD2<Float>
  var leftHip: SIMD2<Float>
  var rightHip: SIMD2<Float>
  var leftElbow: SIMD2<Float>
  var rightElbow: SIMD2<Float>
  var leftHand: SIMD2<Float>
  var rightHand: SIMD2<Float>
  var leftKnee: SIMD2<Float>
  var rightKnee: SIMD2<Float>
  var leftFoot: SIMD2<Float>
  var rightFoot: SIMD2<Float>
  var neck: SIMD2<Float>
  var head: SIMD2<Float>
}

/// 거울·바닥으로 튄 관절은 따라가지 않고, 마지막 정상 위치를 유지한다.
struct RigStabilizer {
  private var previous: [BodyJoint: SIMD3<Float>] = [:]
  private var shoulderSamples: [Float] = []
  private var lockedShoulder: Float?

  private static let maxFromHip: [BodyJoint: Float] = [
    .hips: 0.15,
    .spine7: 0.72,
    .neck: 0.86,
    .head: 0.98,
    .leftShoulder: 0.62,
    .rightShoulder: 0.62,
    .leftElbow: 0.98,
    .rightElbow: 0.98,
    .leftHand: 1.22,
    .rightHand: 1.22,
    .leftHip: 0.32,
    .rightHip: 0.32,
    .leftKnee: 0.82,
    .rightKnee: 0.82,
    .leftFoot: 1.22,
    .rightFoot: 1.22,
  ]

  mutating func reset() {
    previous = [:]
    shoulderSamples = []
    lockedShoulder = nil
  }

  mutating func stabilize(_ raw: JointSnapshot) -> JointSnapshot {
    let hip = raw.point(.hips) ?? .zero
    var accepted = JointSnapshot()
    for (joint, position) in raw.positions {
      guard position.x.isFinite, position.y.isFinite, position.z.isFinite else { continue }
      let limit = Self.maxFromHip[joint] ?? 1.2
      let nearBody = simd_length(position - hip) <= limit
      let upright = verticallyPlausible(joint, position, hip: hip)
      if nearBody && upright {
        accepted.positions[joint] = position
      } else if let kept = previous[joint] {
        accepted.positions[joint] = kept
      }
    }
    let normalized = rescale(accepted)
    return holdOutliers(normalized)
  }

  private func verticallyPlausible(_ joint: BodyJoint, _ position: SIMD3<Float>, hip: SIMD3<Float>) -> Bool {
    switch joint {
    case .leftFoot, .rightFoot, .leftKnee, .rightKnee:
      return position.y < hip.y + 0.05
    case .head, .neck, .spine7:
      return position.y > hip.y + 0.12
    case .leftShoulder, .rightShoulder:
      return position.y > hip.y + 0.05
    default:
      return true
    }
  }

  private mutating func rescale(_ raw: JointSnapshot) -> JointSnapshot {
    guard let left = raw.point(.leftShoulder), let right = raw.point(.rightShoulder) else { return raw }
    let span = simd_length(right - left)
    if span > 0.28 && span < 0.55 {
      shoulderSamples.append(span)
      if shoulderSamples.count > 24 { shoulderSamples.removeFirst() }
      if lockedShoulder == nil, shoulderSamples.count >= 6 {
        lockedShoulder = median(shoulderSamples)
      }
    }
    let reference = lockedShoulder ?? 0.38
    let factor = min(1.8, max(0.45, reference / max(span, 0.05)))
    guard abs(factor - 1) > 0.08 else { return raw }
    var scaled = JointSnapshot()
    for (joint, position) in raw.positions {
      scaled.positions[joint] = position * factor
    }
    return scaled
  }

  /// 한 프레임에 12cm 넘게 움직이면 거울·바닥으로 튄 값이다. 이전 관절을 유지한다.
  private mutating func holdOutliers(_ raw: JointSnapshot) -> JointSnapshot {
    var held = JointSnapshot()
    for (joint, position) in raw.positions {
      guard let prev = previous[joint] else {
        held.positions[joint] = position
        continue
      }
      if simd_length(position - prev) > 0.12 {
        held.positions[joint] = prev
      } else {
        held.positions[joint] = prev + (position - prev) * 0.5
      }
    }
    for (joint, position) in previous where held.positions[joint] == nil {
      held.positions[joint] = position
    }
    previous = held.positions
    return held
  }

  private func median(_ values: [Float]) -> Float {
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
  }
}
