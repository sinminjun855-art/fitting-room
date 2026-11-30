export type Confidence = "high" | "medium"

export type StoredMeasure = {
  manualCm: number | null
  estimatedCm: number | null
  confidence: Confidence | null
}

export type BodyProfile = {
  height: StoredMeasure
  shoulder: StoredMeasure
  chest: StoredMeasure
  waist: StoredMeasure
  hip: StoredMeasure
  armLength: StoredMeasure
  inseam: StoredMeasure
  updatedAt: string
}

export type GarmentCategory = "top" | "bottom" | "outer" | "dress"
export type GarmentView = "front" | "side" | "back"

export type GarmentSize = {
  id: string
  label: string
  chestCm: number | null
  shoulderCm: number | null
  waistCm: number | null
  hipCm: number | null
  lengthCm: number | null
  sleeveCm: number | null
  inseamCm: number | null
}

export type Garment = {
  id: string
  name: string
  category: GarmentCategory
  frontImage: Blob
  sideImage: Blob | null
  backImage: Blob | null
  sizeChartImage: Blob | null
  sizes: GarmentSize[]
  createdAt: string
  updatedAt: string
}
