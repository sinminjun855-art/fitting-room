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
