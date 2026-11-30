export type CropRect = {
  x: number
  y: number
  width: number
  height: number
}

export const MIN_CROP_SIZE = 80

export function loadImageFromBlob(blob: Blob): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const image = new Image()
    const url = URL.createObjectURL(blob)
    image.onload = () => {
      URL.revokeObjectURL(url)
      resolve(image)
    }
    image.onerror = () => {
      URL.revokeObjectURL(url)
      reject(new Error("이미지를 읽지 못했습니다."))
    }
    image.src = url
  })
}

export function defaultCropRect(imageWidth: number, imageHeight: number): CropRect {
  const insetX = Math.max(0, Math.round(imageWidth * 0.05))
  const insetY = Math.max(0, Math.round(imageHeight * 0.05))
  const width = Math.max(MIN_CROP_SIZE, imageWidth - insetX * 2)
  const height = Math.max(MIN_CROP_SIZE, imageHeight - insetY * 2)
  return {
    x: Math.min(insetX, Math.max(0, imageWidth - width)),
    y: Math.min(insetY, Math.max(0, imageHeight - height)),
    width: Math.min(width, imageWidth),
    height: Math.min(height, imageHeight),
  }
}

export function clampCropRect(rect: CropRect, imageWidth: number, imageHeight: number): CropRect {
  const width = Math.min(imageWidth, Math.max(MIN_CROP_SIZE, Math.round(rect.width)))
  const height = Math.min(imageHeight, Math.max(MIN_CROP_SIZE, Math.round(rect.height)))
  const x = Math.min(Math.max(0, Math.round(rect.x)), Math.max(0, imageWidth - width))
  const y = Math.min(Math.max(0, Math.round(rect.y)), Math.max(0, imageHeight - height))
  return { x, y, width, height }
}

export async function cropImage(
  image: HTMLImageElement,
  rect: CropRect,
  type = "image/jpeg",
  quality = 0.92,
): Promise<Blob> {
  const crop = clampCropRect(rect, image.naturalWidth, image.naturalHeight)
  if (crop.width < MIN_CROP_SIZE || crop.height < MIN_CROP_SIZE) {
    throw new Error("자른 영역은 가로·세로 각각 80픽셀 이상이어야 합니다.")
  }
  const canvas = document.createElement("canvas")
  canvas.width = crop.width
  canvas.height = crop.height
  const ctx = canvas.getContext("2d")
  if (!ctx) throw new Error("이미지를 자를 수 없습니다.")
  ctx.drawImage(
    image,
    crop.x,
    crop.y,
    crop.width,
    crop.height,
    0,
    0,
    crop.width,
    crop.height,
  )
  return await new Promise<Blob>((resolve, reject) => {
    canvas.toBlob(
      (blob) => {
        if (blob) resolve(blob)
        else reject(new Error("자른 이미지를 만들지 못했습니다."))
      },
      type,
      quality,
    )
  })
}
