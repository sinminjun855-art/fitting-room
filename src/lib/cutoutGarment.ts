export type Rgb = { r: number; g: number; b: number }

/** 가장자리와 이어진 흰 스튜디오 배경만 투명하게 만든다. 옷 색은 남긴다. */
export function knockOutBackdrop(data: Uint8ClampedArray, width: number, height: number, border: Rgb) {
  const seen = new Uint8Array(width * height)
  const stack: number[] = []
  const consider = (x: number, y: number) => {
    if (x < 0 || y < 0 || x >= width || y >= height) return
    const index = y * width + x
    if (seen[index]) return
    seen[index] = 1
    if (!isStudioBackdrop(data, index * 4, border)) return
    stack.push(index)
  }
  for (let x = 0; x < width; x += 1) {
    consider(x, 0)
    consider(x, height - 1)
  }
  for (let y = 0; y < height; y += 1) {
    consider(0, y)
    consider(width - 1, y)
  }
  while (stack.length > 0) {
    const index = stack.pop()
    if (index === undefined) break
    data[index * 4 + 3] = 0
    const x = index % width
    const y = (index - x) / width
    consider(x + 1, y)
    consider(x - 1, y)
    consider(x, y + 1)
    consider(x, y - 1)
  }
  erodeLightHalo(data, width, height, border)
}

export function isStudioBackdrop(data: Uint8ClampedArray, offset: number, border: Rgb) {
  const r = data[offset] ?? 0
  const g = data[offset + 1] ?? 0
  const b = data[offset + 2] ?? 0
  const max = Math.max(r, g, b)
  const min = Math.min(r, g, b)
  if (max - min > 18 || min < 214) return false
  const dr = r - border.r
  const dg = g - border.g
  const db = b - border.b
  return dr * dr + dg * dg + db * db < 32 * 32
}

export function borderColor(data: Uint8ClampedArray, width: number, height: number): Rgb {
  const reds: number[] = []
  const greens: number[] = []
  const blues: number[] = []
  const sample = (x: number, y: number) => {
    const offset = (y * width + x) * 4
    reds.push(data[offset] ?? 0)
    greens.push(data[offset + 1] ?? 0)
    blues.push(data[offset + 2] ?? 0)
  }
  const stepX = Math.max(1, Math.floor(width / 40))
  const stepY = Math.max(1, Math.floor(height / 40))
  for (let x = 0; x < width; x += stepX) {
    sample(x, 0)
    sample(x, height - 1)
  }
  for (let y = 0; y < height; y += stepY) {
    sample(0, y)
    sample(width - 1, y)
  }
  return { r: median(reds), g: median(greens), b: median(blues) }
}

function erodeLightHalo(data: Uint8ClampedArray, width: number, height: number, border: Rgb) {
  for (let pass = 0; pass < 2; pass += 1) {
    const clear: number[] = []
    for (let y = 1; y < height - 1; y += 1) {
      for (let x = 1; x < width - 1; x += 1) {
        const index = y * width + x
        const offset = index * 4
        if ((data[offset + 3] ?? 0) === 0) continue
        const touchesHole =
          (data[offset - 1] ?? 0) === 0 ||
          (data[offset + 7] ?? 0) === 0 ||
          (data[offset - width * 4 + 3] ?? 0) === 0 ||
          (data[offset + width * 4 + 3] ?? 0) === 0
        if (touchesHole && isStudioBackdrop(data, offset, border)) clear.push(index)
      }
    }
    for (const index of clear) data[index * 4 + 3] = 0
  }
}

function median(values: number[]) {
  if (values.length === 0) return 255
  const sorted = [...values].sort((a, b) => a - b)
  return sorted[Math.floor(sorted.length / 2)] ?? 255
}

export type Cutout = {
  source: CanvasImageSource
  width: number
  height: number
}

export async function cutoutGarment(blob: Blob): Promise<Cutout> {
  const image = await loadImage(blob)
  const scale = Math.min(1, 960 / Math.max(image.naturalWidth, image.naturalHeight))
  const width = Math.max(1, Math.round(image.naturalWidth * scale))
  const height = Math.max(1, Math.round(image.naturalHeight * scale))
  const canvas = document.createElement("canvas")
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext("2d", { willReadFrequently: true })
  if (!ctx) return { source: image, width: image.naturalWidth, height: image.naturalHeight }
  ctx.drawImage(image, 0, 0, width, height)
  const imageData = ctx.getImageData(0, 0, width, height)
  const border = borderColor(imageData.data, width, height)
  knockOutBackdrop(imageData.data, width, height, border)
  let opaque = 0
  for (let index = 3; index < imageData.data.length; index += 4) {
    if ((imageData.data[index] ?? 0) > 16) opaque += 1
  }
  if (opaque < width * height * 0.02) {
    return { source: image, width: image.naturalWidth, height: image.naturalHeight }
  }
  ctx.putImageData(imageData, 0, 0)
  return trimOpaque(canvas)
}

async function loadImage(blob: Blob) {
  const image = new Image()
  const url = URL.createObjectURL(blob)
  image.src = url
  try {
    await image.decode()
  } finally {
    URL.revokeObjectURL(url)
  }
  return image
}

function trimOpaque(source: HTMLCanvasElement): Cutout {
  const ctx = source.getContext("2d", { willReadFrequently: true })
  if (!ctx) return { source, width: source.width, height: source.height }
  const { data, width, height } = ctx.getImageData(0, 0, source.width, source.height)
  let minX = width
  let minY = height
  let maxX = -1
  let maxY = -1
  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      if ((data[(y * width + x) * 4 + 3] ?? 0) < 16) continue
      if (x < minX) minX = x
      if (y < minY) minY = y
      if (x > maxX) maxX = x
      if (y > maxY) maxY = y
    }
  }
  if (maxX < minX || maxY < minY) return { source, width, height }
  const trimmedWidth = maxX - minX + 1
  const trimmedHeight = maxY - minY + 1
  const trimmed = document.createElement("canvas")
  trimmed.width = trimmedWidth
  trimmed.height = trimmedHeight
  trimmed.getContext("2d")?.drawImage(source, minX, minY, trimmedWidth, trimmedHeight, 0, 0, trimmedWidth, trimmedHeight)
  return { source: trimmed, width: trimmedWidth, height: trimmedHeight }
}
