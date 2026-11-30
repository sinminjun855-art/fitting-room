import type { Cutout, Rgb } from "./cutoutGarment.ts"

export type GarmentTemplate = {
  front: Cutout
  /** 옆·뒤에 쓰는 대표색(무지). */
  plain: Rgb
  plainCss: string
  /** 몸통 두께 / 어깨너비. 정면만 있어도 얕은 입체로 보이게 한다. */
  depthRatio: number
}

/** 정면 컷아웃에서 불투명 픽셀 평균색을 뽑아 옆·뒤 무지로 쓴다. */
export function buildGarmentTemplate(front: Cutout): GarmentTemplate {
  const plain = averageOpaque(front.source, front.width, front.height) ?? { r: 72, g: 72, b: 72 }
  return {
    front,
    plain,
    plainCss: `rgb(${plain.r},${plain.g},${plain.b})`,
    depthRatio: 0.22,
  }
}

function averageOpaque(source: CanvasImageSource, width: number, height: number): Rgb | null {
  const canvas = document.createElement("canvas")
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext("2d", { willReadFrequently: true })
  if (!ctx) return null
  ctx.drawImage(source, 0, 0)
  const data = ctx.getImageData(0, 0, width, height).data
  let r = 0
  let g = 0
  let b = 0
  let count = 0
  for (let i = 0; i < data.length; i += 4) {
    const a = data[i + 3] ?? 0
    if (a < 40) continue
    r += data[i] ?? 0
    g += data[i + 1] ?? 0
    b += data[i + 2] ?? 0
    count += 1
  }
  if (count < 8) return null
  return {
    r: Math.round(r / count),
    g: Math.round(g / count),
    b: Math.round(b / count),
  }
}
