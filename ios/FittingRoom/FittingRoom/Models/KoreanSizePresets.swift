import Foundation

enum KoreanSizeLabel: String, CaseIterable {
  case XS, S, M, L, XL, XXL
  var number: Int {
    switch self {
    case .XS: return 85
    case .S: return 90
    case .M: return 95
    case .L: return 100
    case .XL: return 105
    case .XXL: return 110
    }
  }
}

enum KoreanSizePresets {
  static func buildAll(category: GarmentCategory) -> [GarmentSize] {
    KoreanSizeLabel.allCases.map { label in
      let p = preset(category: category, label: label)
      return GarmentSize(
        id: UUID().uuidString,
        label: "\(label.rawValue) \(label.number)",
        chestCm: p.chest,
        shoulderCm: p.shoulder,
        waistCm: p.waist,
        hipCm: p.hip,
        lengthCm: p.length,
        sleeveCm: p.sleeve,
        inseamCm: p.inseam
      )
    }
  }

  private struct P {
    var shoulder: Int?
    var chest: Int?
    var waist: Int?
    var hip: Int?
    var length: Int?
    var sleeve: Int?
    var inseam: Int?
  }

  private static func preset(category: GarmentCategory, label: KoreanSizeLabel) -> P {
    if category == .bottom {
      switch label {
      case .XS: return P(shoulder: nil, chest: nil, waist: 70, hip: 88, length: 96, sleeve: nil, inseam: 72)
      case .S: return P(shoulder: nil, chest: nil, waist: 74, hip: 92, length: 98, sleeve: nil, inseam: 74)
      case .M: return P(shoulder: nil, chest: nil, waist: 78, hip: 96, length: 100, sleeve: nil, inseam: 76)
      case .L: return P(shoulder: nil, chest: nil, waist: 82, hip: 100, length: 102, sleeve: nil, inseam: 78)
      case .XL: return P(shoulder: nil, chest: nil, waist: 86, hip: 104, length: 104, sleeve: nil, inseam: 80)
      case .XXL: return P(shoulder: nil, chest: nil, waist: 90, hip: 108, length: 106, sleeve: nil, inseam: 82)
      }
    }
    if category == .dress {
      switch label {
      case .XS: return P(shoulder: 36, chest: 82, waist: 66, hip: 88, length: 110, sleeve: nil, inseam: nil)
      case .S: return P(shoulder: 37, chest: 86, waist: 70, hip: 92, length: 112, sleeve: nil, inseam: nil)
      case .M: return P(shoulder: 38, chest: 90, waist: 74, hip: 96, length: 114, sleeve: nil, inseam: nil)
      case .L: return P(shoulder: 39, chest: 94, waist: 78, hip: 100, length: 116, sleeve: nil, inseam: nil)
      case .XL: return P(shoulder: 40, chest: 98, waist: 82, hip: 104, length: 118, sleeve: nil, inseam: nil)
      case .XXL: return P(shoulder: 41, chest: 102, waist: 86, hip: 108, length: 120, sleeve: nil, inseam: nil)
      }
    }
    // top / outer
    switch label {
    case .XS: return P(shoulder: 40, chest: 85, waist: 74, hip: nil, length: 64, sleeve: 58, inseam: nil)
    case .S: return P(shoulder: 42, chest: 90, waist: 78, hip: nil, length: 66, sleeve: 59, inseam: nil)
    case .M: return P(shoulder: 44, chest: 95, waist: 82, hip: nil, length: 68, sleeve: 60, inseam: nil)
    case .L: return P(shoulder: 46, chest: 100, waist: 86, hip: nil, length: 70, sleeve: 61, inseam: nil)
    case .XL: return P(shoulder: 48, chest: 105, waist: 90, hip: nil, length: 72, sleeve: 62, inseam: nil)
    case .XXL: return P(shoulder: 50, chest: 110, waist: 94, hip: nil, length: 74, sleeve: 63, inseam: nil)
    }
  }
}
