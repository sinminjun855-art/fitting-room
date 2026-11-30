import Foundation

enum FitCalculator {
  private static let minScale: Float = 0.82
  private static let maxScale: Float = 1.45

  static func lengthWearScale(body: BodyProfile, category: GarmentCategory, size: GarmentSize) -> Float {
    guard let garment = size.lengthCm, let height = body.height.manualCm, height > 0 else { return 1 }
    let bodyCm: Float
    switch category {
    case .bottom:
      bodyCm = Float(body.inseam.confirmedCm ?? Int(Float(height) * 0.45))
    case .dress:
      bodyCm = Float(height) * 0.62
    default:
      bodyCm = Float(height) * 0.28
    }
    guard bodyCm > 1 else { return 1 }
    return min(1.35, max(0.85, Float(garment) / bodyCm))
  }

  /// 화면용. 고른 사이즈와 저장된 신체 cm를 대조한 결론이다.
  static func fitSummary(body: BodyProfile, category: GarmentCategory, size: GarmentSize) -> String {
    let zone = widthZone(fit(body: body, category: category, size: size), category: category)
    let width: String
    switch zone.label {
    case .tight: width = "타이트"
    case .roomy: width = "펑퍼짐"
    case .ok: width = "적당"
    case .short: width = "짧음"
    case .unknown: width = "판정 불가"
    }
    return "\(size.label) · 품 \(width) · 기장 \(lengthSummary(body: body, category: category, size: size))"
  }

  /// iKawn에 보내는 한 문장. cm 목록이 아니라 품·기장 결론만 담는다.
  static func ikawnInstruction(body: BodyProfile, category: GarmentCategory, size: GarmentSize) -> String {
    let result = fit(body: body, category: category, size: size)
    let zone = widthZone(result, category: category)
    let piece: String
    switch category {
    case .bottom: piece = "bottoms"
    case .dress: piece = "dress"
    case .outer: piece = "outer layer"
    case .top: piece = "top"
    }
    let width: String
    switch zone.label {
    case .tight: width = "snug and close to the body"
    case .roomy: width = "loose and roomy on the body"
    case .ok: width = "close to the body, neither tight nor loose"
    case .short, .unknown: width = ""
    }
    let length = lengthEnglish(result, body: body, category: category, size: size)
    let orderStart: String
    switch category {
    case .top, .outer:
      orderStart = "Change only the upper-body garment. Leave the pants, legs, shoes, face, hair, and hands untouched."
    case .bottom:
      orderStart = "Change only the lower-body garment. Leave the shirt, arms, face, hair, and hands untouched."
    case .dress:
      orderStart = "Change only the dress. Leave the face, hair, hands, and shoes untouched."
    }
    var order = orderStart + " Use the garment in the reference image as the \(piece)."
    var changes: [String] = []
    if !width.isEmpty { changes.append("the fit \(width)") }
    if !length.isEmpty { changes.append("the length \(length)") }
    if !changes.isEmpty {
      order += " Make \(changes.joined(separator: " and "))."
    }
    order += " Keep the person the same size and in the same place in the frame. Preserve the face, hair, hands, bare skin, pose, body shape, lighting, and background."
    if order.count > 500 { return String(order.prefix(500)) }
    return order
  }

  static func fit(body: BodyProfile, category: GarmentCategory, size: GarmentSize) -> FitResult {
    let chest = confirmed(body.chest)
    let shoulder = confirmed(body.shoulder)
    let waist = confirmed(body.waist)
    let hip = confirmed(body.hip)
    let arm = confirmed(body.armLength)
    let inseam = confirmed(body.inseam)

    let widthScale: Float
    if category == .bottom {
      widthScale = ratio(size.hipCm, hip.cm) ?? ratio(size.waistCm, waist.cm) ?? 1
    } else {
      widthScale = ratio(size.chestCm, chest.cm) ?? ratio(size.shoulderCm, shoulder.cm) ?? 1
    }

    let waistRatio: Float
    if category == .bottom {
      waistRatio = pinch(waist.cm, hip.cm)
    } else {
      waistRatio = pinch(waist.cm, chest.cm ?? shoulder.cm)
    }

    return FitResult(
      widthScale: widthScale,
      lengthScale: 1,
      waistRatio: waistRatio,
      chest: ease(size.chestCm, chest, tightBelow: 4, roomyAt: 12, lengthZone: false),
      shoulder: ease(size.shoulderCm, shoulder, tightBelow: 4, roomyAt: 12, lengthZone: false),
      waist: ease(size.waistCm, waist, tightBelow: 2, roomyAt: 10, lengthZone: false),
      hip: ease(size.hipCm, hip, tightBelow: 2, roomyAt: 10, lengthZone: false),
      length: ease(size.lengthCm, (cm: nil, estimated: false), tightBelow: 0, roomyAt: 0, lengthZone: true),
      sleeve: ease(size.sleeveCm, arm, tightBelow: 0, roomyAt: 0, lengthZone: true),
      inseam: ease(size.inseamCm, inseam, tightBelow: 0, roomyAt: 0, lengthZone: true)
    )
  }

  private static func widthZone(_ result: FitResult, category: GarmentCategory) -> ZoneFit {
    if category == .bottom {
      return result.hip.label == .unknown ? result.waist : result.hip
    }
    return result.chest.label == .unknown ? result.shoulder : result.chest
  }

  private static func lengthSummary(body: BodyProfile, category: GarmentCategory, size: GarmentSize) -> String {
    let result = fit(body: body, category: category, size: size)
    if category == .bottom, result.inseam.label != .unknown {
      switch result.inseam.label {
      case .short: return "짧음"
      case .roomy: return "김"
      case .ok: return "맞음"
      case .tight, .unknown: break
      }
    }
    guard size.lengthCm != nil else { return "판정 불가" }
    let scale = lengthWearScale(body: body, category: category, size: size)
    if scale > 1.06 { return "김" }
    if scale < 0.94 { return "짧음" }
    return "맞음"
  }

  private static func lengthEnglish(
    _ result: FitResult,
    body: BodyProfile,
    category: GarmentCategory,
    size: GarmentSize
  ) -> String {
    if category == .bottom, result.inseam.label != .unknown {
      switch result.inseam.label {
      case .short: return "shorter than this wearer"
      case .roomy: return "longer than this wearer"
      case .ok: return "matching this wearer's length"
      case .tight, .unknown: break
      }
    }
    guard size.lengthCm != nil else { return "" }
    let scale = lengthWearScale(body: body, category: category, size: size)
    if scale > 1.06 { return "longer than this wearer" }
    if scale < 0.94 { return "shorter than this wearer" }
    return "matching this wearer's length"
  }

  private static func confirmed(_ measure: StoredMeasure) -> (cm: Int?, estimated: Bool) {
    if let manual = measure.manualCm { return (manual, false) }
    if let estimated = measure.estimatedCm { return (estimated, true) }
    return (nil, false)
  }

  private static func ratio(_ garment: Int?, _ body: Int?) -> Float? {
    guard let garment, let body, body > 0 else { return nil }
    let value = Float(garment) / Float(body)
    return min(maxScale, max(minScale, value))
  }

  private static func pinch(_ narrower: Int?, _ wider: Int?) -> Float {
    guard let narrower, let wider, wider > 0 else { return 1 }
    return min(1, max(0.72, Float(narrower) / Float(wider)))
  }

  private static func ease(
    _ garmentCm: Int?,
    _ body: (cm: Int?, estimated: Bool),
    tightBelow: Int,
    roomyAt: Int,
    lengthZone: Bool
  ) -> ZoneFit {
    guard let garmentCm, let bodyCm = body.cm else {
      return ZoneFit(label: .unknown, deltaCm: nil, estimated: false)
    }
    let delta = garmentCm - bodyCm
    let label: FitLabel
    if lengthZone {
      if delta < -2 { label = .short }
      else if delta < 4 { label = .ok }
      else { label = .roomy }
    } else if delta < tightBelow {
      label = .tight
    } else if delta < roomyAt {
      label = .ok
    } else {
      label = .roomy
    }
    return ZoneFit(label: label, deltaCm: delta, estimated: body.estimated)
  }
}
