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

/// 한 프레임만 관절이 튀면 옷이 얼굴·바닥까지 커진다. 어깨너비를 사람 범위에 고정한다.
struct RigStabilizer {
  private var previous: [BodyJoint: SIMD3<Float>] = [:]
  private var shoulderSamples: [Float] = []
  private var lockedShoulder: Float?

  mutating func reset() {
    previous = [:]
    shoulderSamples = []
    lockedShoulder = nil
  }

  mutating func stabilize(_ raw: JointSnapshot) -> JointSnapshot {
    guard let ls = raw.point(.leftShoulder), let rs = raw.point(.rightShoulder) else { return raw }
    let span = simd_length(rs - ls)
    if span > 0.28 && span < 0.55 {
      shoulderSamples.append(span)
      if shoulderSamples.count > 24 { shoulderSamples.removeFirst() }
      if lockedShoulder == nil, shoulderSamples.count >= 6 {
        lockedShoulder = median(shoulderSamples)
      }
    }
    let reference = lockedShoulder ?? 0.38
    let factor = min(2.2, max(0.35, reference / max(span, 0.05)))
    var normalized = JointSnapshot()
    if abs(factor - 1) > 0.06 {
      for (joint, position) in raw.positions {
        normalized.positions[joint] = position * factor
      }
    } else {
      normalized = raw
    }
    normalized = limitTorso(normalized, shoulder: reference)
    return smooth(normalized)
  }

  private mutating func smooth(_ raw: JointSnapshot) -> JointSnapshot {
    var held = JointSnapshot()
    for (joint, position) in raw.positions {
      guard let prev = previous[joint] else {
        held.positions[joint] = position
        continue
      }
      let delta = position - prev
      let dist = simd_length(delta)
      if dist > 0.08 {
        held.positions[joint] = prev + delta * (0.08 / dist)
      } else {
        held.positions[joint] = prev + delta * 0.45
      }
    }
    previous = held.positions
    return held
  }

  /// 어깨는 정상인데 골반만 멀어지면 상의가 바닥까지 늘어난다.
  private func limitTorso(_ joints: JointSnapshot, shoulder: Float) -> JointSnapshot {
    guard
      let ls = joints.point(.leftShoulder),
      let rs = joints.point(.rightShoulder)
    else { return joints }
    let shoulderMid = (ls + rs) * 0.5
    let maxLen = shoulder * 2.15
    var copy = joints
    for joint in [BodyJoint.leftHip, .rightHip, .hips] {
      guard let hip = copy.point(joint) else { continue }
      let delta = hip - shoulderMid
      let len = simd_length(delta)
      if len > maxLen, len > 0.001 {
        copy.positions[joint] = shoulderMid + delta * (maxLen / len)
      }
    }
    return copy
  }

  private func median(_ values: [Float]) -> Float {
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
  }
}
