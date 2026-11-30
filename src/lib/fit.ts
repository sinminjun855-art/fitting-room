import type { BodyProfile, GarmentCategory, GarmentSize, StoredMeasure } from "../types.ts"

export type FitLabel = "타이트" | "적당" | "여유" | "짧음" | "판정 불가"

export type ZoneFit = {
  label: FitLabel
  deltaCm: number | null
  estimated: boolean
}

export type FitResult = {
  widthScale: number
  lengthScale: number
  /** 허리 ÷ 가슴(하의는 허리 ÷ 엉덩이). 없으면 1이라 몸통 중간을 더 좁히지 않는다. */
  waistRatio: number
  chest: ZoneFit
  shoulder: ZoneFit
  waist: ZoneFit
  hip: ZoneFit
  length: ZoneFit
  sleeve: ZoneFit
  inseam: ZoneFit
}

const MIN_SCALE = 0.82
const MAX_SCALE = 1.45

function confirmed(measure: StoredMeasure) {
  if (typeof measure.manualCm === "number") return { cm: measure.manualCm, estimated: false }
  if (typeof measure.estimatedCm === "number") return { cm: measure.estimatedCm, estimated: true }
  return { cm: null, estimated: false }
}

function ease(
  garmentCm: number | null,
  body: { cm: number | null; estimated: boolean },
  tightBelow: number,
  roomyAt: number,
  lengthZone: boolean,
): ZoneFit {
  if (garmentCm === null || body.cm === null) return { label: "판정 불가", deltaCm: null, estimated: false }
  const deltaCm = garmentCm - body.cm
  let label: FitLabel
  if (lengthZone) {
    if (deltaCm < -2) label = "짧음"
    else if (deltaCm < 4) label = "적당"
    else label = "여유"
  } else if (deltaCm < tightBelow) {
    label = "타이트"
  } else if (deltaCm < roomyAt) {
    label = "적당"
  } else {
    label = "여유"
  }
  return { label, deltaCm, estimated: body.estimated }
}

function pinch(narrower: number | null, wider: number | null) {
  if (narrower === null || wider === null || wider <= 0) return 1
  return Math.min(1, Math.max(0.72, narrower / wider))
}

function ratio(garmentCm: number | null, bodyCm: number | null) {
  if (garmentCm === null || bodyCm === null || bodyCm <= 0) return null
  return Math.min(MAX_SCALE, Math.max(MIN_SCALE, garmentCm / bodyCm))
}

/** 너비는 옷 치수 / 신체 치수. 기장 배율은 신체 기장 항목이 없어 1이다. */
export function fitGarment(body: BodyProfile, category: GarmentCategory, size: GarmentSize): FitResult {
  const chest = confirmed(body.chest)
  const shoulder = confirmed(body.shoulder)
  const waist = confirmed(body.waist)
  const hip = confirmed(body.hip)
  const arm = confirmed(body.armLength)
  const inseam = confirmed(body.inseam)
  const widthScale =
    category === "bottom"
      ? (ratio(size.hipCm, hip.cm) ?? ratio(size.waistCm, waist.cm) ?? 1)
      : (ratio(size.chestCm, chest.cm) ?? ratio(size.shoulderCm, shoulder.cm) ?? 1)
  const waistRatio =
    category === "bottom"
      ? pinch(waist.cm, hip.cm)
      : pinch(waist.cm, chest.cm ?? shoulder.cm)
  return {
    widthScale,
    lengthScale: 1,
    waistRatio,
    chest: ease(size.chestCm, chest, 4, 12, false),
    shoulder: ease(size.shoulderCm, shoulder, 4, 12, false),
    waist: ease(size.waistCm, waist, 2, 10, false),
    hip: ease(size.hipCm, hip, 2, 10, false),
    length: ease(size.lengthCm, { cm: null, estimated: false }, 0, 0, true),
    sleeve: ease(size.sleeveCm, arm, 0, 0, true),
    inseam: ease(size.inseamCm, inseam, 0, 0, true),
  }
}
