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

  /// Lucy VTON 프롬프트에 붙일 치수. 생성 영상이 이 사이즈로 입혀지게 한다.
  static func decartFitNote(body: BodyProfile, category: GarmentCategory, size: GarmentSize) -> String {
    var parts: [String] = ["Size label \(size.label)."]
    func add(_ name: String, _ value: Int?) {
      if let value { parts.append("\(name) \(value) cm.") }
    }
    add("Garment chest", size.chestCm)
    add("Garment shoulder", size.shoulderCm)
    add("Garment waist", size.waistCm)
    add("Garment hip", size.hipCm)
    add("Garment length", size.lengthCm)
    add("Garment sleeve", size.sleeveCm)
    add("Garment inseam", size.inseamCm)
    add("Wearer height", body.height.confirmedCm)
    add("Wearer chest", body.chest.confirmedCm)
    add("Wearer shoulder", body.shoulder.confirmedCm)
    add("Wearer waist", body.waist.confirmedCm)
    add("Wearer hip", body.hip.confirmedCm)
    let width = fit(body: body, category: category, size: size).widthScale
    let length = lengthWearScale(body: body, category: category, size: size)
    let widthWords: String
    if width > 1.06 {
      widthWords = "looser than the body"
    } else if width < 0.94 {
      widthWords = "snug on the body"
    } else {
      widthWords = "close to the body width"
    }
    let lengthWords: String
    if length > 1.06 {
      lengthWords = "longer than this wearer's usual length"
    } else if length < 0.94 {
      lengthWords = "shorter than this wearer's usual length"
    } else {
      lengthWords = "matching this wearer's length"
    }
    let region = category == .bottom ? "from the waist to the ankles" : (category == .dress ? "from the shoulders to below the knees" : "from the base of the neck to the hips")
    parts.append("Fit the garment \(widthWords) and \(lengthWords).")
    parts.append("Place it \(region). Do not cover the face, hair, or neck skin.")
    return parts.joined(separator: " ")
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
