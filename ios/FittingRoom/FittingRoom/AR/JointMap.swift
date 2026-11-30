import ARKit
import simd

/// ARKit 바디 스켈레톤에서 피팅에 쓰는 관절만 고른다.
enum BodyJoint: String, CaseIterable {
  case hips = "hips_joint"
  case spine7 = "spine_7_joint"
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
