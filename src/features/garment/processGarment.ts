import type { GarmentCategory, GarmentSize } from "../../types.ts"
import {
  analyzeSizeChart,
  type SizeChartAnalysis,
  type SizeChartSource,
} from "./analyzeSizeChart.ts"
import { cropImage, type CropRect } from "./cropImage.ts"
import type { KoreanSizeLabel } from "./koreanSizePresets.ts"

export type ProcessedGarmentAssets = {
  frontImage: Blob
  sizeChartImage: Blob
  sizes: GarmentSize[]
  labels: KoreanSizeLabel[]
  source: SizeChartSource
  guide: string
  rawText: string
}

/** 옷 사진을 자르고, 사이즈표의 한국 호수를 읽어 카테고리별 대략 치수를 채운다. */
export async function processGarmentAssets(input: {
  garmentImage: HTMLImageElement
  crop: CropRect
  sizeChartBlob: Blob
  category: GarmentCategory
}): Promise<ProcessedGarmentAssets> {
  const frontImage = await cropImage(input.garmentImage, input.crop)
  const chart: SizeChartAnalysis = await analyzeSizeChart(input.sizeChartBlob, input.category)
  return {
    frontImage,
    sizeChartImage: input.sizeChartBlob,
    sizes: chart.sizes,
    labels: chart.labels,
    source: chart.source,
    guide: chart.guide,
    rawText: chart.rawText,
  }
}

export async function prepareFrontFromCrop(
  garmentImage: HTMLImageElement,
  crop: CropRect,
): Promise<Blob> {
  return cropImage(garmentImage, crop)
}

export async function prepareSizeChart(
  sizeChartBlob: Blob,
  category: GarmentCategory,
): Promise<SizeChartAnalysis> {
  return analyzeSizeChart(sizeChartBlob, category)
}
