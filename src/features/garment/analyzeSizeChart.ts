import { createWorker } from "tesseract.js"
import type { GarmentCategory, GarmentSize } from "../../types.ts"
import {
  buildSizesFromKoreanLabels,
  defaultKoreanSizes,
  KOREAN_SIZE_NUMBER,
  KOREAN_SIZE_ORDER,
  normalizeKoreanSizeLabel,
  type KoreanSizeLabel,
} from "./koreanSizePresets.ts"

export type SizeChartSource = "preset"

export type SizeChartAnalysis = {
  sizes: GarmentSize[]
  labels: KoreanSizeLabel[]
  source: SizeChartSource
  rawText: string
  guide: string
}

const LABEL_PATTERN = /\b(XXS|XS|S|M|L|XL|XXL|XXXL|2XL|3XL)\b/gi
const NUMBER_PATTERN = /\b(85|90|95|100|105|110)\b/g

function detectKoreanLabels(text: string): KoreanSizeLabel[] {
  const found = new Set<KoreanSizeLabel>()

  for (const match of text.matchAll(LABEL_PATTERN)) {
    const label = normalizeKoreanSizeLabel(match[1] ?? "")
    if (label) found.add(label)
  }

  for (const match of text.matchAll(NUMBER_PATTERN)) {
    const label = normalizeKoreanSizeLabel(match[1] ?? "")
    if (label) found.add(label)
  }

  for (const label of KOREAN_SIZE_ORDER) {
    const number = KOREAN_SIZE_NUMBER[label]
    const paired = new RegExp(`${label}\\s*[/:]?\\s*${number}`, "i")
    if (paired.test(text)) found.add(label)
  }

  return KOREAN_SIZE_ORDER.filter((label) => found.has(label))
}

function guideFor(labels: KoreanSizeLabel[], category: GarmentCategory, fromChart: boolean) {
  const list = labels.join(", ")
  const kind =
    category === "bottom" ? "하의" : category === "dress" ? "원피스" : category === "outer" ? "아우터" : "상의"
  if (fromChart) {
    return `기준 호수 ${list}를 찾았습니다. 쇼핑몰 공통 기준표로 ${kind} 치수를 통일해 채웠습니다. 브랜드 세부 치수는 쓰지 않습니다.`
  }
  return `표에서 호수를 읽지 못해 XS–XXL 전체를 ${kind} 기준표 치수로 채웠습니다. 없는 행은 지워 주세요.`
}

/**
 * 사이즈표는 브랜드 세부 cm가 아니라 한국 인터내셔널 기준 호수만 쓴다.
 * OCR은 XS~XXL / 85~110 라벨만 찾고, 값은 koreanSizePresets로 채운다.
 */
export async function analyzeSizeChart(
  image: Blob,
  category: GarmentCategory,
): Promise<SizeChartAnalysis> {
  const worker = await createWorker("eng")
  try {
    const result = await worker.recognize(image)
    const rawText = result.data.text ?? ""
    const labels = detectKoreanLabels(rawText)
    if (labels.length > 0) {
      return {
        labels,
        sizes: buildSizesFromKoreanLabels(labels, category),
        source: "preset",
        rawText,
        guide: guideFor(labels, category, true),
      }
    }
    return {
      labels: [...KOREAN_SIZE_ORDER],
      sizes: defaultKoreanSizes(category),
      source: "preset",
      rawText,
      guide: guideFor(KOREAN_SIZE_ORDER, category, false),
    }
  } finally {
    await worker.terminate()
  }
}

export function refillSizesForCategory(
  labels: KoreanSizeLabel[],
  category: GarmentCategory,
): GarmentSize[] {
  const use = labels.length > 0 ? labels : KOREAN_SIZE_ORDER
  return buildSizesFromKoreanLabels(use, category)
}
