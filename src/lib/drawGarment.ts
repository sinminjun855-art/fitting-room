import type { GarmentCategory } from "../types.ts"

export type ScreenPoint = {
  x: number
  y: number
}

export type LimbChain = {
  upper: ScreenPoint
  middle: ScreenPoint
  lower: ScreenPoint
}

export type GarmentDrawInput = {
  image: CanvasImageSource
  imageWidth: number
  imageHeight: number
  category: GarmentCategory
  topLeft: ScreenPoint
  topRight: ScreenPoint
  bottomLeft: ScreenPoint
  bottomRight: ScreenPoint
  widthScale: number
  lengthScale: number
  waistRatio: number
  shoulderSpan: number
  lengthCm: number | null
  shoulderCm: number | null
  leftSleeve: LimbChain | null
  rightSleeve: LimbChain | null
  leftLeg: LimbChain | null
  rightLeg: LimbChain | null
  /** 옆·뒤 무지 색. */
  plainCss: string
  /** 몸통 두께 / 어깨너비. */
  depthRatio: number
  /** 어깨 z로 구한 얕은 좌우 회전. */
  yaw: number
}

const TORSO_COLS = 6
const TORSO_ROWS = 6
const LIMB_ROWS = 5

/**
 * 몸 표면 위에 사이즈 맞는 입체 옷을 그린다.
 * 앞면은 정면 텍스처, 옆·얕은 뒤는 무지. 소매·다리는 관절을 따른다.
 */
export function drawGarment(ctx: CanvasRenderingContext2D, input: GarmentDrawInput) {
  const { image, imageWidth, imageHeight } = input
  if (imageWidth <= 0 || imageHeight <= 0) return
  const bodySpan = Math.max(distance(mid(input.topLeft, input.topRight), mid(input.bottomLeft, input.bottomRight)), 1)
  const lengthPx = garmentLengthPx(input.category, bodySpan, input.shoulderSpan, input.lengthCm, input.shoulderCm) * input.lengthScale
  const depth = Math.max(6, input.shoulderSpan * input.depthRatio)
  const shift = depth * input.yaw
  ctx.save()
  ctx.imageSmoothingEnabled = true
  const legs = input.leftLeg && input.rightLeg ? { left: input.leftLeg, right: input.rightLeg } : null
  if (input.category === "bottom" && legs) {
    const hipSpan = Math.max(input.shoulderSpan, 24)
    const halfStart = hipSpan * Math.max(0.58, 0.52 * input.widthScale)
    const halfEnd = hipSpan * 0.2 * input.widthScale
    const overlap = imageWidth * 0.58
    drawPlainLimbShell(ctx, input.plainCss, legs.left, halfStart * 1.08, halfEnd * 1.08, depth * 0.45)
    drawPlainLimbShell(ctx, input.plainCss, legs.right, halfStart * 1.08, halfEnd * 1.08, depth * 0.45)
    drawLimb(ctx, image, 0, overlap, imageHeight * 0.16, imageHeight * 0.84, legs.left, halfStart, halfEnd, 0.08)
    drawLimb(ctx, image, imageWidth - overlap, overlap, imageHeight * 0.16, imageHeight * 0.84, legs.right, halfStart, halfEnd, 0.08)
    drawWaistband(ctx, input, Math.min(chainLength(legs.left), chainLength(legs.right)) * 0.2)
  } else {
    const shoulder = ribbonSides(
      input.topLeft,
      input.topRight,
      input.bottomLeft,
      input.bottomRight,
      0,
      bodySpan,
      input.widthScale,
      input.waistRatio,
    )
    const hem = ribbonSides(
      input.topLeft,
      input.topRight,
      input.bottomLeft,
      input.bottomRight,
      lengthPx,
      bodySpan,
      input.widthScale,
      input.waistRatio,
    )
    drawVolumeShell(ctx, input.plainCss, shoulder.left, shoulder.right, hem.left, hem.right, depth, shift)
    const neck = mid(shoulder.left, shoulder.right)
    if (input.leftSleeve) {
      const sleeve = { ...input.leftSleeve, upper: tuck(shoulder.left, neck, input.shoulderSpan * 0.05) }
      drawPlainLimbShell(ctx, input.plainCss, sleeve, input.shoulderSpan * 0.46 * input.widthScale, input.shoulderSpan * 0.18 * input.widthScale, depth * 0.35)
      drawLimb(
        ctx,
        image,
        0,
        imageWidth * 0.16,
        0,
        imageHeight,
        sleeve,
        input.shoulderSpan * 0.42 * input.widthScale,
        input.shoulderSpan * 0.15 * input.widthScale,
        0,
      )
    }
    if (input.rightSleeve) {
      const sleeve = { ...input.rightSleeve, upper: tuck(shoulder.right, neck, input.shoulderSpan * 0.05) }
      drawPlainLimbShell(ctx, input.plainCss, sleeve, input.shoulderSpan * 0.46 * input.widthScale, input.shoulderSpan * 0.18 * input.widthScale, depth * 0.35)
      drawLimb(
        ctx,
        image,
        imageWidth * 0.84,
        imageWidth * 0.16,
        0,
        imageHeight,
        sleeve,
        input.shoulderSpan * 0.42 * input.widthScale,
        input.shoulderSpan * 0.15 * input.widthScale,
        0,
      )
    }
    drawTorso(ctx, input, 0, 0, imageWidth, imageHeight, lengthPx, bodySpan)
  }
  ctx.restore()
}

/** 앞면 뒤에 무지 옆면·뒷면을 그려 얕은 입체로 보이게 한다. */
function drawVolumeShell(
  ctx: CanvasRenderingContext2D,
  plainCss: string,
  topLeft: ScreenPoint,
  topRight: ScreenPoint,
  bottomLeft: ScreenPoint,
  bottomRight: ScreenPoint,
  depth: number,
  shift: number,
) {
  const backTopLeft = { x: topLeft.x - depth * 0.35 + shift, y: topLeft.y - depth * 0.12 }
  const backTopRight = { x: topRight.x + depth * 0.35 + shift, y: topRight.y - depth * 0.12 }
  const backBottomLeft = { x: bottomLeft.x - depth * 0.28 + shift, y: bottomLeft.y - depth * 0.08 }
  const backBottomRight = { x: bottomRight.x + depth * 0.28 + shift, y: bottomRight.y - depth * 0.08 }
  ctx.save()
  ctx.fillStyle = shade(plainCss, -28)
  fillQuad(ctx, backTopLeft, backTopRight, backBottomRight, backBottomLeft)
  ctx.fillStyle = shade(plainCss, -12)
  if (shift >= 0) {
    fillQuad(ctx, topRight, backTopRight, backBottomRight, bottomRight)
  } else {
    fillQuad(ctx, backTopLeft, topLeft, bottomLeft, backBottomLeft)
  }
  ctx.fillStyle = shade(plainCss, -6)
  if (shift >= 0) {
    fillQuad(ctx, backTopLeft, topLeft, bottomLeft, backBottomLeft)
  } else {
    fillQuad(ctx, topRight, backTopRight, backBottomRight, bottomRight)
  }
  ctx.restore()
}

function drawPlainLimbShell(
  ctx: CanvasRenderingContext2D,
  plainCss: string,
  chain: LimbChain,
  halfStart: number,
  halfEnd: number,
  depth: number,
) {
  const joints = [chain.upper, chain.middle, chain.lower]
  const lengths = [distance(joints[0], joints[1]), distance(joints[1], joints[2])]
  const total = lengths[0] + lengths[1]
  if (total < 8) return
  const top = pointAlong(joints, lengths, 0)
  const bottom = pointAlong(joints, lengths, total)
  const halfTop = halfStart
  const halfBottom = halfEnd
  const leftTop = { x: top.point.x - top.normal.x * halfTop - top.normal.y * depth * 0.15, y: top.point.y - top.normal.y * halfTop + top.normal.x * depth * 0.15 }
  const rightTop = { x: top.point.x + top.normal.x * halfTop - top.normal.y * depth * 0.15, y: top.point.y + top.normal.y * halfTop + top.normal.x * depth * 0.15 }
  const leftBottom = {
    x: bottom.point.x - bottom.normal.x * halfBottom - bottom.normal.y * depth * 0.1,
    y: bottom.point.y - bottom.normal.y * halfBottom + bottom.normal.x * depth * 0.1,
  }
  const rightBottom = {
    x: bottom.point.x + bottom.normal.x * halfBottom - bottom.normal.y * depth * 0.1,
    y: bottom.point.y + bottom.normal.y * halfBottom + bottom.normal.x * depth * 0.1,
  }
  ctx.save()
  ctx.fillStyle = shade(plainCss, -18)
  fillQuad(ctx, leftTop, rightTop, rightBottom, leftBottom)
  ctx.restore()
}

function fillQuad(ctx: CanvasRenderingContext2D, a: ScreenPoint, b: ScreenPoint, c: ScreenPoint, d: ScreenPoint) {
  ctx.beginPath()
  ctx.moveTo(a.x, a.y)
  ctx.lineTo(b.x, b.y)
  ctx.lineTo(c.x, c.y)
  ctx.lineTo(d.x, d.y)
  ctx.closePath()
  ctx.fill()
}

function shade(css: string, delta: number) {
  const match = /rgb\((\d+),\s*(\d+),\s*(\d+)\)/.exec(css)
  if (!match) return css
  const channel = (value: string) => Math.min(255, Math.max(0, Number(value) + delta))
  return `rgb(${channel(match[1] ?? "0")},${channel(match[2] ?? "0")},${channel(match[3] ?? "0")})`
}

/** 상의는 어깨–엉덩이를 넘기지 않는다. 사진이 세로로 길어도 발목까지 늘리지 않는다. */
export function garmentLengthPx(
  category: GarmentCategory,
  bodySpan: number,
  shoulderSpan: number,
  lengthCm: number | null,
  shoulderCm: number | null,
) {
  if (category === "bottom" || category === "dress") return bodySpan
  const cap = bodySpan * (category === "outer" ? 1.35 : 1.12)
  const floor = bodySpan * 0.78
  if (lengthCm && shoulderCm && shoulderCm > 0 && shoulderSpan > 0) {
    return Math.min(cap, Math.max(floor, shoulderSpan * (lengthCm / shoulderCm)))
  }
  return Math.min(cap, bodySpan * (category === "outer" ? 1.08 : 1))
}

function drawTorso(
  ctx: CanvasRenderingContext2D,
  input: GarmentDrawInput,
  sourceX: number,
  sourceY: number,
  sourceWidth: number,
  sourceHeight: number,
  slotHeight: number,
  torsoLength: number,
) {
  const { image, topLeft, topRight, bottomLeft, bottomRight } = input
  if (distance(topLeft, topRight) < 8 || sourceWidth < 2 || slotHeight < 8) return
  const dest: ScreenPoint[][] = []
  const src: ScreenPoint[][] = []
  for (let row = 0; row <= TORSO_ROWS; row += 1) {
    const along = row / TORSO_ROWS
    const edge = ribbonSides(
      topLeft,
      topRight,
      bottomLeft,
      bottomRight,
      slotHeight * along,
      torsoLength,
      input.widthScale,
      input.waistRatio,
    )
    const destRow: ScreenPoint[] = []
    const srcRow: ScreenPoint[] = []
    for (let col = 0; col <= TORSO_COLS; col += 1) {
      const across = col / TORSO_COLS
      destRow.push(lerp(edge.left, edge.right, across))
      srcRow.push({ x: sourceX + sourceWidth * across, y: sourceY + sourceHeight * along })
    }
    dest.push(destRow)
    src.push(srcRow)
  }
  paintGrid(ctx, image, src, dest, TORSO_ROWS, TORSO_COLS)
}

function drawWaistband(ctx: CanvasRenderingContext2D, input: GarmentDrawInput, drop: number) {
  const { imageWidth, imageHeight, topLeft, topRight, bottomLeft, bottomRight } = input
  if (drop < 8) return
  const from = mid(topLeft, topRight)
  const to = mid(bottomLeft, bottomRight)
  const span = distance(from, to) || 1
  const ox = ((to.x - from.x) / span) * drop
  const oy = ((to.y - from.y) / span) * drop
  drawTorso(
    ctx,
    {
      ...input,
      topLeft,
      topRight,
      bottomLeft: { x: topLeft.x + ox, y: topLeft.y + oy },
      bottomRight: { x: topRight.x + ox, y: topRight.y + oy },
    },
    0,
    0,
    imageWidth,
    imageHeight * 0.28,
    drop,
    drop,
  )
}

function drawLimb(
  ctx: CanvasRenderingContext2D,
  image: CanvasImageSource,
  sourceX: number,
  sourceWidth: number,
  sourceY: number,
  sourceHeight: number,
  chain: LimbChain,
  halfStart: number,
  halfEnd: number,
  alongStart: number,
) {
  if (sourceWidth < 2 || sourceHeight < 2 || halfStart < 2) return
  const rows = LIMB_ROWS
  const cols = 2
  const joints = [chain.upper, chain.middle, chain.lower]
  const lengths = [distance(joints[0], joints[1]), distance(joints[1], joints[2])]
  const total = lengths[0] + lengths[1]
  if (total < 8) return
  const dest: ScreenPoint[][] = []
  const src: ScreenPoint[][] = []
  for (let row = 0; row <= rows; row += 1) {
    const along = alongStart + (1 - alongStart) * (row / rows)
    const at = pointAlong(joints, lengths, along * total)
    const half = halfStart + (halfEnd - halfStart) * along
    dest.push([
      { x: at.point.x - at.normal.x * half, y: at.point.y - at.normal.y * half },
      { x: at.point.x, y: at.point.y },
      { x: at.point.x + at.normal.x * half, y: at.point.y + at.normal.y * half },
    ])
    src.push(
      [0, 1, 2].map((col) => ({
        x: sourceX + sourceWidth * (col / cols),
        y: sourceY + sourceHeight * along,
      })),
    )
  }
  paintGrid(ctx, image, src, dest, rows, cols)
}

function paintGrid(
  ctx: CanvasRenderingContext2D,
  image: CanvasImageSource,
  src: ScreenPoint[][],
  dest: ScreenPoint[][],
  rows: number,
  cols: number,
) {
  for (let row = 0; row < rows; row += 1) {
    for (let col = 0; col < cols; col += 1) {
      const srcRow = src[row]
      const srcNext = src[row + 1]
      const destRow = dest[row]
      const destNext = dest[row + 1]
      if (!srcRow || !srcNext || !destRow || !destNext) continue
      const s00 = srcRow[col]
      const s10 = srcRow[col + 1]
      const s01 = srcNext[col]
      const s11 = srcNext[col + 1]
      const d00 = destRow[col]
      const d10 = destRow[col + 1]
      const d01 = destNext[col]
      const d11 = destNext[col + 1]
      if (!s00 || !s10 || !s01 || !s11 || !d00 || !d10 || !d01 || !d11) continue
      drawTriangle(ctx, image, s00, s10, s01, d00, d10, d01)
      drawTriangle(ctx, image, s10, s11, s01, d10, d11, d01)
    }
  }
}

function drawTriangle(
  ctx: CanvasRenderingContext2D,
  image: CanvasImageSource,
  s0: ScreenPoint,
  s1: ScreenPoint,
  s2: ScreenPoint,
  d0: ScreenPoint,
  d1: ScreenPoint,
  d2: ScreenPoint,
) {
  const grown = growTriangle(d0, d1, d2)
  const transform = triangleTransform(s0, s1, s2, grown[0], grown[1], grown[2])
  if (!transform) return
  ctx.save()
  ctx.beginPath()
  ctx.moveTo(grown[0].x, grown[0].y)
  ctx.lineTo(grown[1].x, grown[1].y)
  ctx.lineTo(grown[2].x, grown[2].y)
  ctx.closePath()
  ctx.clip()
  ctx.setTransform(transform.a, transform.b, transform.c, transform.d, transform.e, transform.f)
  ctx.drawImage(image, 0, 0)
  ctx.restore()
}

function growTriangle(d0: ScreenPoint, d1: ScreenPoint, d2: ScreenPoint): [ScreenPoint, ScreenPoint, ScreenPoint] {
  const center = { x: (d0.x + d1.x + d2.x) / 3, y: (d0.y + d1.y + d2.y) / 3 }
  const edge = Math.min(distance(d0, d1), distance(d1, d2), distance(d2, d0))
  const amount = Math.min(2.6, Math.max(1.2, edge * 0.12))
  const push = (point: ScreenPoint): ScreenPoint => {
    const dx = point.x - center.x
    const dy = point.y - center.y
    const length = Math.hypot(dx, dy) || 1
    return { x: point.x + (dx / length) * amount, y: point.y + (dy / length) * amount }
  }
  return [push(d0), push(d1), push(d2)]
}

export function triangleTransform(
  s0: ScreenPoint,
  s1: ScreenPoint,
  s2: ScreenPoint,
  d0: ScreenPoint,
  d1: ScreenPoint,
  d2: ScreenPoint,
) {
  const denom = s0.x * (s1.y - s2.y) + s1.x * (s2.y - s0.y) + s2.x * (s0.y - s1.y)
  if (Math.abs(denom) < 1e-4) return null
  const a = (d0.x * (s1.y - s2.y) + d1.x * (s2.y - s0.y) + d2.x * (s0.y - s1.y)) / denom
  const c = (d0.x * (s2.x - s1.x) + d1.x * (s0.x - s2.x) + d2.x * (s1.x - s0.x)) / denom
  const e = d0.x - a * s0.x - c * s0.y
  const b = (d0.y * (s1.y - s2.y) + d1.y * (s2.y - s0.y) + d2.y * (s0.y - s1.y)) / denom
  const d = (d0.y * (s2.x - s1.x) + d1.y * (s0.x - s2.x) + d2.y * (s1.x - s0.x)) / denom
  const f = d0.y - b * s0.x - d * s0.y
  if (![a, b, c, d, e, f].every(Number.isFinite)) return null
  return { a, b, c, d, e, f }
}

function ribbonSides(
  topLeft: ScreenPoint,
  topRight: ScreenPoint,
  bottomLeft: ScreenPoint,
  bottomRight: ScreenPoint,
  distanceDown: number,
  torsoLength: number,
  widthScale: number,
  waistRatio: number,
) {
  const along = distanceDown / torsoLength
  let left: ScreenPoint
  let right: ScreenPoint
  if (along <= 1) {
    left = lerp(topLeft, bottomLeft, along)
    right = lerp(topRight, bottomRight, along)
  } else {
    const extra = distanceDown - torsoLength
    const from = mid(topLeft, topRight)
    const to = mid(bottomLeft, bottomRight)
    const length = distance(from, to) || 1
    const ox = ((to.x - from.x) / length) * extra
    const oy = ((to.y - from.y) / length) * extra
    left = { x: bottomLeft.x + ox, y: bottomLeft.y + oy }
    right = { x: bottomRight.x + ox, y: bottomRight.y + oy }
  }
  const center = mid(left, right)
  const dip = Math.sin(Math.PI * Math.min(1, Math.max(0, along)))
  const pinch = 1 - (1 - waistRatio) * dip * 0.85
  const scale = widthScale * pinch
  return {
    left: fromCenter(center, left, scale),
    right: fromCenter(center, right, scale),
  }
}

function pointAlong(joints: ScreenPoint[], lengths: number[], distanceAlong: number) {
  const first = lengths[0] ?? 0
  const from = distanceAlong <= first ? joints[0] : joints[1]
  const to = distanceAlong <= first ? joints[1] : joints[2]
  const span = distanceAlong <= first ? first : (lengths[1] ?? 0)
  const amount = span > 0 ? (distanceAlong <= first ? distanceAlong / span : (distanceAlong - first) / span) : 0
  const point = lerp(from ?? joints[0] ?? { x: 0, y: 0 }, to ?? from ?? { x: 0, y: 0 }, Math.min(1, Math.max(0, amount)))
  const dx = (to?.x ?? point.x) - (from?.x ?? point.x)
  const dy = (to?.y ?? point.y) - (from?.y ?? point.y)
  const length = Math.hypot(dx, dy) || 1
  return { point, normal: { x: -dy / length, y: dx / length } }
}

function tuck(point: ScreenPoint, toward: ScreenPoint, amount: number): ScreenPoint {
  const dx = toward.x - point.x
  const dy = toward.y - point.y
  const length = Math.hypot(dx, dy) || 1
  return { x: point.x + (dx / length) * amount, y: point.y + (dy / length) * amount }
}

function chainLength(chain: LimbChain) {
  return distance(chain.upper, chain.middle) + distance(chain.middle, chain.lower)
}

function lerp(a: ScreenPoint, b: ScreenPoint, t: number): ScreenPoint {
  return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }
}

function mid(a: ScreenPoint, b: ScreenPoint): ScreenPoint {
  return lerp(a, b, 0.5)
}

function distance(a: ScreenPoint, b: ScreenPoint) {
  return Math.hypot(a.x - b.x, a.y - b.y)
}

function fromCenter(center: ScreenPoint, point: ScreenPoint, scale: number): ScreenPoint {
  return {
    x: center.x + (point.x - center.x) * scale,
    y: center.y + (point.y - center.y) * scale,
  }
}
