import ARKit
import CoreGraphics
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

  var guideTitle: String {
    switch self {
    case .head: return "머리"
    case .neck: return "목"
    case .leftShoulder: return "왼어깨"
    case .rightShoulder: return "오른어깨"
    case .leftElbow: return "왼팔"
    case .rightElbow: return "오른팔"
    case .leftHand: return "왼손"
    case .rightHand: return "오른손"
    case .leftHip: return "왼골반"
    case .rightHip: return "오른골반"
    case .leftKnee: return "왼무릎"
    case .rightKnee: return "오른무릎"
    case .leftFoot: return "왼발"
    case .rightFoot: return "오른발"
    default: return ""
    }
  }

  static let guideOrder: [BodyJoint] = [
    .head, .neck,
    .leftShoulder, .rightShoulder,
    .leftElbow, .rightElbow,
    .leftHand, .rightHand,
    .leftHip, .rightHip,
    .leftKnee, .rightKnee,
    .leftFoot, .rightFoot,
  ]

  /// 거울 앞에서 처음 띄우는 기본 위치. 어깨는 좁게, 발은 바닥이 아니라 신발 쪽에 둔다.
  static var guideTemplate: [BodyJoint: CGPoint] {
    [
      .head: CGPoint(x: 0.50, y: 0.18),
      .neck: CGPoint(x: 0.50, y: 0.24),
      .leftShoulder: CGPoint(x: 0.42, y: 0.28),
      .rightShoulder: CGPoint(x: 0.58, y: 0.28),
      .leftElbow: CGPoint(x: 0.38, y: 0.40),
      .rightElbow: CGPoint(x: 0.62, y: 0.40),
      .leftHand: CGPoint(x: 0.36, y: 0.50),
      .rightHand: CGPoint(x: 0.64, y: 0.50),
      .leftHip: CGPoint(x: 0.44, y: 0.52),
      .rightHip: CGPoint(x: 0.56, y: 0.52),
      .leftKnee: CGPoint(x: 0.45, y: 0.70),
      .rightKnee: CGPoint(x: 0.55, y: 0.70),
      .leftFoot: CGPoint(x: 0.46, y: 0.86),
      .rightFoot: CGPoint(x: 0.54, y: 0.86),
    ]
  }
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

/// 입은 사진 안에서, 촬영 당시 관절이 있던 위치. 0–1.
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

  var guidePoints: [BodyJoint: CGPoint] {
    func point(_ uv: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(uv.x), y: CGFloat(uv.y)) }
    return [
      .leftShoulder: point(leftShoulder),
      .rightShoulder: point(rightShoulder),
      .leftHip: point(leftHip),
      .rightHip: point(rightHip),
      .leftElbow: point(leftElbow),
      .rightElbow: point(rightElbow),
      .leftHand: point(leftHand),
      .rightHand: point(rightHand),
      .leftKnee: point(leftKnee),
      .rightKnee: point(rightKnee),
      .leftFoot: point(leftFoot),
      .rightFoot: point(rightFoot),
      .neck: point(neck),
      .head: point(head),
    ]
  }
}

/// 몸통에서 벗어난 관절은 그 프레임에서 버린다. 이전 위치를 붙잡아 두면 거울에 남는다.
struct RigStabilizer {
  private var previous: [BodyJoint: SIMD3<Float>] = [:]

  private static let maxFromHip: [BodyJoint: Float] = [
    .hips: 0.2,
    .spine7: 0.7,
    .neck: 0.85,
    .head: 0.95,
    .leftShoulder: 0.75,
    .rightShoulder: 0.75,
    .leftElbow: 0.85,
    .rightElbow: 0.85,
    .leftHand: 1.05,
    .rightHand: 1.05,
    .leftHip: 0.28,
    .rightHip: 0.28,
    .leftKnee: 0.75,
    .rightKnee: 0.75,
    .leftFoot: 1.15,
    .rightFoot: 1.15,
  ]

  mutating func reset() {
    previous = [:]
  }

  mutating func stabilize(_ raw: JointSnapshot) -> JointSnapshot {
    let hip = raw.point(.hips)
      ?? raw.point(.leftHip).flatMap { left in raw.point(.rightHip).map { (left + $0) * 0.5 } }
      ?? .zero
    var accepted = JointSnapshot()
    for (joint, position) in raw.positions {
      guard position.x.isFinite, position.y.isFinite, position.z.isFinite else { continue }
      if verticallyPlausible(joint, position, hip: hip) {
        accepted.positions[joint] = position
      }
    }
    let pinned = pinToTorso(accepted)
    var onBody = JointSnapshot()
    for (joint, position) in pinned.positions {
      let limit = Self.maxFromHip[joint] ?? 1.0
      if simd_length(position - hip) <= limit {
        onBody.positions[joint] = position
      }
    }
    return holdOutliers(onBody)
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

  /// 위·양옆 관절이 골반 폭보다 밖으로 나가면 몸통 쪽으로 당긴다. 다리는 그대로 둔다.
  private func pinToTorso(_ raw: JointSnapshot) -> JointSnapshot {
    guard
      let leftHip = raw.point(.leftHip),
      let rightHip = raw.point(.rightHip)
    else { return raw }
    var lateral = rightHip - leftHip
    lateral.y = 0
    let hipSpan = simd_length(lateral)
    guard hipSpan > 0.08 else { return raw }
    let axis = lateral / hipSpan
    let center = (leftHip + rightHip) * 0.5
    func lateralRange(_ joint: BodyJoint) -> (min: Float, max: Float)? {
      switch joint {
      case .head: return (0, min(0.12, hipSpan * 0.4))
      case .neck, .spine7: return (0, min(0.1, hipSpan * 0.35))
      case .leftShoulder, .rightShoulder: return (hipSpan * 0.26, min(0.19, hipSpan * 0.58))
      case .leftElbow, .rightElbow: return (hipSpan * 0.16, min(0.28, hipSpan * 0.9))
      case .leftHand, .rightHand: return (0, min(0.32, hipSpan * 1.05))
      default: return nil
      }
    }
    func side(_ joint: BodyJoint) -> Float {
      switch joint {
      case .leftShoulder, .leftElbow, .leftHand: return -1
      case .rightShoulder, .rightElbow, .rightHand: return 1
      default: return 0
      }
    }
    var pinned = raw
    for (joint, position) in raw.positions {
      guard let range = lateralRange(joint) else { continue }
      let offset = simd_dot(position - center, axis)
      let sign = side(joint)
      let clamped: Float
      if sign == 0 {
        clamped = min(range.max, max(-range.max, offset))
      } else {
        let magnitude = min(range.max, max(range.min, abs(offset)))
        clamped = sign * magnitude
      }
      var next = position + axis * (clamped - offset)
      switch joint {
      case .head:
        next.y = min(center.y + 0.82, max(center.y + 0.42, next.y))
      case .neck:
        next.y = min(center.y + 0.68, max(center.y + 0.32, next.y))
      case .spine7:
        next.y = min(center.y + 0.55, max(center.y + 0.18, next.y))
      case .leftShoulder, .rightShoulder:
        next.y = min(center.y + 0.55, max(center.y + 0.2, next.y))
      case .leftElbow, .rightElbow:
        next.y = min(center.y + 0.5, max(center.y + 0.02, next.y))
      case .leftHand, .rightHand:
        next.y = min(center.y + 0.55, max(center.y - 0.15, next.y))
      default:
        break
      }
      pinned.positions[joint] = next
    }
    liftFoot(&pinned, .leftFoot, toward: .leftKnee, fraction: 0.28)
    liftFoot(&pinned, .rightFoot, toward: .rightKnee, fraction: 0.28)
    return pinned
  }

  /// 발 관절은 바닥 접점에 붙는다. 신발 쪽으로 정강이를 따라 올린다.
  private func liftFoot(_ snapshot: inout JointSnapshot, _ foot: BodyJoint, toward knee: BodyJoint, fraction: Float) {
    guard let footPoint = snapshot.positions[foot], let kneePoint = snapshot.positions[knee] else { return }
    snapshot.positions[foot] = footPoint + (kneePoint - footPoint) * fraction
  }

  /// 한 프레임에 12cm 넘게 튀면 그 관절은 버린다.
  private mutating func holdOutliers(_ raw: JointSnapshot) -> JointSnapshot {
    var held = JointSnapshot()
    for (joint, position) in raw.positions {
      guard let prev = previous[joint] else {
        held.positions[joint] = position
        continue
      }
      if simd_length(position - prev) > 0.12 {
        continue
      }
      held.positions[joint] = prev + (position - prev) * 0.5
    }
    previous = held.positions
    return held
  }
}
