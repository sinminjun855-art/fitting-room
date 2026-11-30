import type { GarmentCategory, GarmentSize } from "../../types.ts"

/** 한국 인터내셔널 호수. XS 85 … XXL 110 */
export type KoreanSizeLabel = "XS" | "S" | "M" | "L" | "XL" | "XXL"

export const KOREAN_SIZE_ORDER: KoreanSizeLabel[] = ["XS", "S", "M", "L", "XL", "XXL"]

export const KOREAN_SIZE_NUMBER: Record<KoreanSizeLabel, number> = {
  XS: 85,
  S: 90,
  M: 95,
  L: 100,
  XL: 105,
  XXL: 110,
}

type MeasurePreset = {
  shoulderCm: number | null
  chestCm: number | null
  waistCm: number | null
  hipCm: number | null
  lengthCm: number | null
  sleeveCm: number | null
  inseamCm: number | null
}

/**
 * 대략 기준값(cm). 실측이 아니라 이후 피팅·핏 비교용 시작값이다.
 * 상의/아우터: 호수 ≈ 가슴둘레. 하의: 호수 ≈ 허리 기준에 가깝게 둔다.
 */
const TOP_PRESETS: Record<KoreanSizeLabel, MeasurePreset> = {
  XS: { shoulderCm: 40, chestCm: 85, waistCm: 74, hipCm: null, lengthCm: 64, sleeveCm: 58, inseamCm: null },
  S: { shoulderCm: 42, chestCm: 90, waistCm: 78, hipCm: null, lengthCm: 66, sleeveCm: 59, inseamCm: null },
  M: { shoulderCm: 44, chestCm: 95, waistCm: 82, hipCm: null, lengthCm: 68, sleeveCm: 60, inseamCm: null },
  L: { shoulderCm: 46, chestCm: 100, waistCm: 86, hipCm: null, lengthCm: 70, sleeveCm: 61, inseamCm: null },
  XL: { shoulderCm: 48, chestCm: 105, waistCm: 90, hipCm: null, lengthCm: 72, sleeveCm: 62, inseamCm: null },
  XXL: { shoulderCm: 50, chestCm: 110, waistCm: 94, hipCm: null, lengthCm: 74, sleeveCm: 63, inseamCm: null },
}

const BOTTOM_PRESETS: Record<KoreanSizeLabel, MeasurePreset> = {
  XS: { shoulderCm: null, chestCm: null, waistCm: 70, hipCm: 88, lengthCm: 96, sleeveCm: null, inseamCm: 72 },
  S: { shoulderCm: null, chestCm: null, waistCm: 74, hipCm: 92, lengthCm: 98, sleeveCm: null, inseamCm: 74 },
  M: { shoulderCm: null, chestCm: null, waistCm: 78, hipCm: 96, lengthCm: 100, sleeveCm: null, inseamCm: 76 },
  L: { shoulderCm: null, chestCm: null, waistCm: 82, hipCm: 100, lengthCm: 102, sleeveCm: null, inseamCm: 78 },
  XL: { shoulderCm: null, chestCm: null, waistCm: 86, hipCm: 104, lengthCm: 104, sleeveCm: null, inseamCm: 80 },
  XXL: { shoulderCm: null, chestCm: null, waistCm: 90, hipCm: 108, lengthCm: 106, sleeveCm: null, inseamCm: 82 },
}

const DRESS_PRESETS: Record<KoreanSizeLabel, MeasurePreset> = {
  XS: { shoulderCm: 36, chestCm: 82, waistCm: 66, hipCm: 88, lengthCm: 110, sleeveCm: null, inseamCm: null },
  S: { shoulderCm: 37, chestCm: 86, waistCm: 70, hipCm: 92, lengthCm: 112, sleeveCm: null, inseamCm: null },
  M: { shoulderCm: 38, chestCm: 90, waistCm: 74, hipCm: 96, lengthCm: 114, sleeveCm: null, inseamCm: null },
  L: { shoulderCm: 39, chestCm: 94, waistCm: 78, hipCm: 100, lengthCm: 116, sleeveCm: null, inseamCm: null },
  XL: { shoulderCm: 40, chestCm: 98, waistCm: 82, hipCm: 104, lengthCm: 118, sleeveCm: null, inseamCm: null },
  XXL: { shoulderCm: 41, chestCm: 102, waistCm: 86, hipCm: 108, lengthCm: 120, sleeveCm: null, inseamCm: null },
}

function presetsFor(category: GarmentCategory) {
  if (category === "bottom") return BOTTOM_PRESETS
  if (category === "dress") return DRESS_PRESETS
  return TOP_PRESETS
}

function newId() {
  return crypto.randomUUID()
}

export function normalizeKoreanSizeLabel(raw: string): KoreanSizeLabel | null {
  const text = raw.trim().toUpperCase().replace(/\s+/g, "")
  if (text === "2XL") return "XXL"
  if ((KOREAN_SIZE_ORDER as string[]).includes(text)) return text as KoreanSizeLabel
  const asNumber = Number(text)
  if (!Number.isFinite(asNumber)) return null
  const hit = (Object.entries(KOREAN_SIZE_NUMBER) as Array<[KoreanSizeLabel, number]>).find(
    ([, value]) => value === asNumber,
  )
  return hit?.[0] ?? null
}

export function buildSizesFromKoreanLabels(
  labels: KoreanSizeLabel[],
  category: GarmentCategory,
): GarmentSize[] {
  const unique = KOREAN_SIZE_ORDER.filter((label) => labels.includes(label))
  const table = presetsFor(category)
  return unique.map((label) => {
    const preset = table[label]
    return {
      id: newId(),
      label,
      shoulderCm: preset.shoulderCm,
      chestCm: preset.chestCm,
      waistCm: preset.waistCm,
      hipCm: preset.hipCm,
      lengthCm: preset.lengthCm,
      sleeveCm: preset.sleeveCm,
      inseamCm: preset.inseamCm,
    }
  })
}

export function defaultKoreanSizes(category: GarmentCategory): GarmentSize[] {
  return buildSizesFromKoreanLabels(KOREAN_SIZE_ORDER, category)
}
