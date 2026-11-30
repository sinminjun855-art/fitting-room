import type { GarmentCategory } from "../../types.ts"

export const CATEGORY_OPTIONS: Array<{ value: GarmentCategory; label: string }> = [
  { value: "top", label: "상의" },
  { value: "bottom", label: "하의" },
  { value: "outer", label: "아우터" },
  { value: "dress", label: "원피스" },
]

export function categoryLabel(category: GarmentCategory) {
  return CATEGORY_OPTIONS.find((option) => option.value === category)?.label ?? category
}
