import Foundation

enum Confidence: String, Codable {
  case high
  case medium
}

struct StoredMeasure: Codable, Equatable {
  var manualCm: Int?
  var estimatedCm: Int?
  var confidence: Confidence?

  var confirmedCm: Int? { manualCm ?? estimatedCm }
  var isEstimatedOnly: Bool { manualCm == nil && estimatedCm != nil }
}

struct BodyProfile: Codable, Equatable {
  var height: StoredMeasure
  var shoulder: StoredMeasure
  var chest: StoredMeasure
  var waist: StoredMeasure
  var hip: StoredMeasure
  var armLength: StoredMeasure
  var inseam: StoredMeasure
  var updatedAt: String

  static func empty() -> BodyProfile {
    let blank = StoredMeasure(manualCm: nil, estimatedCm: nil, confidence: nil)
    return BodyProfile(
      height: blank,
      shoulder: blank,
      chest: blank,
      waist: blank,
      hip: blank,
      armLength: blank,
      inseam: blank,
      updatedAt: ISO8601DateFormatter().string(from: Date())
    )
  }
}

enum GarmentCategory: String, Codable, CaseIterable, Identifiable {
  case top, bottom, outer, dress
  var id: String { rawValue }
  var label: String {
    switch self {
    case .top: return "상의"
    case .bottom: return "하의"
    case .outer: return "아우터"
    case .dress: return "원피스"
    }
  }
}

struct GarmentSize: Codable, Identifiable, Equatable {
  var id: String
  var label: String
  var chestCm: Int?
  var shoulderCm: Int?
  var waistCm: Int?
  var hipCm: Int?
  var lengthCm: Int?
  var sleeveCm: Int?
  var inseamCm: Int?
}

struct GarmentRecord: Codable, Identifiable, Equatable {
  var id: String
  var name: String
  var category: GarmentCategory
  var frontFileName: String
  var sideFileName: String?
  var backFileName: String?
  var sizes: [GarmentSize]
  var createdAt: String
  var updatedAt: String
}

enum FitLabel: String {
  case tight = "타이트"
  case ok = "적당"
  case roomy = "여유"
  case short = "짧음"
  case unknown = "판정 불가"
}

struct ZoneFit {
  var label: FitLabel
  var deltaCm: Int?
  var estimated: Bool
}

struct FitResult {
  var widthScale: Float
  var lengthScale: Float
  var waistRatio: Float
  var chest: ZoneFit
  var shoulder: ZoneFit
  var waist: ZoneFit
  var hip: ZoneFit
  var length: ZoneFit
  var sleeve: ZoneFit
  var inseam: ZoneFit
}
