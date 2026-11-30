import CoreGraphics
import Foundation
import simd

/// ARKit 관절(미터) + 사용자 키로 어깨·팔·다리 길이를 추정한다. 둘레는 추정하지 않는다.
enum BodyMeasurement {
  struct Estimate {
    var guide: String
    var confidence: Confidence?
    var shoulderCm: Int?
    var armLengthCm: Int?
    var inseamCm: Int?
  }

  static func estimate(joints: JointSnapshot, heightCm: Int) -> Estimate {
    guard heightCm >= 120, heightCm <= 220 else {
      return Estimate(guide: "키를 먼저 저장해 주세요 (120–220cm).", confidence: nil, shoulderCm: nil, armLengthCm: nil, inseamCm: nil)
    }
    guard
      let ls = joints.point(.leftShoulder),
      let rs = joints.point(.rightShoulder)
    else {
      return Estimate(guide: "전신이 나오게 서 주세요.", confidence: nil, shoulderCm: nil, armLengthCm: nil, inseamCm: nil)
    }

    let leftAnkle = joints.point(.leftFoot) ?? joints.point(.leftKnee)
    let rightAnkle = joints.point(.rightFoot) ?? joints.point(.rightKnee)
    let head = joints.point(.spine7) ?? mid(ls, rs)
    guard let leftAnkle, let rightAnkle else {
      return Estimate(guide: "발까지 화면에 나오게 서 주세요.", confidence: nil, shoulderCm: nil, armLengthCm: nil, inseamCm: nil)
    }

    let ankleMid = mid(leftAnkle, rightAnkle)
    let modelHeight = max(0.2, abs(head.y - ankleMid.y) * 1.12)
    let shoulderM = distance(ls, rs)
    var shoulderCm = Int((shoulderM / modelHeight * Float(heightCm)).rounded())
    shoulderCm = clamp(shoulderCm, 30, 60)

    var armCm: Int? = nil
    if let le = joints.point(.leftElbow), let lh = joints.point(.leftHand) {
      let armM = distance(ls, le) + distance(le, lh)
      armCm = clamp(Int((armM / modelHeight * Float(heightCm)).rounded()), 40, 90)
    } else if let re = joints.point(.rightElbow), let rh = joints.point(.rightHand) {
      let armM = distance(rs, re) + distance(re, rh)
      armCm = clamp(Int((armM / modelHeight * Float(heightCm)).rounded()), 40, 90)
    }

    var inseamCm: Int? = nil
    if let lh = joints.point(.leftHip) ?? joints.point(.hips),
       let rh = joints.point(.rightHip) ?? joints.point(.hips) {
      let hipMid = mid(lh, rh)
      let legM = max(distance(hipMid, leftAnkle), distance(hipMid, rightAnkle))
      let raw = Int((legM / modelHeight * Float(heightCm) - Float(heightCm) * 0.02).rounded())
      inseamCm = clamp(raw, 50, 100)
    }

    let confidence: Confidence = (armCm != nil && inseamCm != nil) ? .high : .medium
    return Estimate(
      guide: "추정값을 확인한 뒤 저장하세요. 둘레는 직접 입력만 씁니다.",
      confidence: confidence,
      shoulderCm: shoulderCm,
      armLengthCm: armCm,
      inseamCm: inseamCm
    )
  }

  /// 사용자가 맞춘 화면 점과 키로 어깨·팔·다리 비율을 잡는다.
  static func estimate(guides: [BodyJoint: CGPoint], heightCm: Int, viewport: CGSize) -> Estimate {
    guard heightCm >= 120, heightCm <= 220 else {
      return Estimate(guide: "키를 먼저 저장해 주세요 (120–220cm).", confidence: nil, shoulderCm: nil, armLengthCm: nil, inseamCm: nil)
    }
    guard
      let head = guides[.head] ?? guides[.neck],
      let leftFoot = guides[.leftFoot],
      let rightFoot = guides[.rightFoot],
      let leftShoulder = guides[.leftShoulder],
      let rightShoulder = guides[.rightShoulder]
    else {
      return Estimate(guide: "머리, 어깨, 발 점을 고정한 뒤 추정하세요.", confidence: nil, shoulderCm: nil, armLengthCm: nil, inseamCm: nil)
    }
    func px(_ point: CGPoint) -> CGPoint {
      CGPoint(x: point.x * viewport.width, y: point.y * viewport.height)
    }
    func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
      hypot(a.x - b.x, a.y - b.y)
    }
    let foot = CGPoint(
      x: (px(leftFoot).x + px(rightFoot).x) * 0.5,
      y: (px(leftFoot).y + px(rightFoot).y) * 0.5
    )
    let body = max(1, dist(px(head), foot))
    let shoulderCm = clamp(Int((dist(px(leftShoulder), px(rightShoulder)) / body * CGFloat(heightCm)).rounded()), 30, 60)
    var armCm: Int?
    if let elbow = guides[.leftElbow], let hand = guides[.leftHand] {
      let length = dist(px(leftShoulder), px(elbow)) + dist(px(elbow), px(hand))
      armCm = clamp(Int((length / body * CGFloat(heightCm)).rounded()), 40, 90)
    } else if let elbow = guides[.rightElbow], let hand = guides[.rightHand] {
      let length = dist(px(rightShoulder), px(elbow)) + dist(px(elbow), px(hand))
      armCm = clamp(Int((length / body * CGFloat(heightCm)).rounded()), 40, 90)
    }
    var inseamCm: Int?
    if let leftHip = guides[.leftHip], let rightHip = guides[.rightHip] {
      let hip = CGPoint(x: (px(leftHip).x + px(rightHip).x) * 0.5, y: (px(leftHip).y + px(rightHip).y) * 0.5)
      let leg = max(dist(hip, px(leftFoot)), dist(hip, px(rightFoot)))
      inseamCm = clamp(Int((leg / body * CGFloat(heightCm)).rounded()), 50, 100)
    }
    return Estimate(
      guide: "직접 맞춘 점 기준으로 추정했습니다.",
      confidence: (armCm != nil && inseamCm != nil) ? .high : .medium,
      shoulderCm: shoulderCm,
      armLengthCm: armCm,
      inseamCm: inseamCm
    )
  }

  private static func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    simd_length(a - b)
  }

  private static func mid(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
    (a + b) * 0.5
  }

  private static func clamp(_ value: Int, _ minV: Int, _ maxV: Int) -> Int {
    min(maxV, max(minV, value))
  }
}
