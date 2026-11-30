import type { GarmentCategory } from "../../types.ts"
import type { LimbChain, ScreenPoint } from "../../lib/drawGarment.ts"

type PosePoint = {
  x: number
  y: number
  z?: number
  visibility?: number
}

const NOSE = 0
const LEFT_SHOULDER = 11
const RIGHT_SHOULDER = 12
const LEFT_ELBOW = 13
const RIGHT_ELBOW = 14
const LEFT_WRIST = 15
const RIGHT_WRIST = 16
const LEFT_HIP = 23
const RIGHT_HIP = 24
const LEFT_KNEE = 25
const RIGHT_KNEE = 26
const LEFT_ANKLE = 27
const RIGHT_ANKLE = 28

/** 마네킹 점토색. 카메라 옷 색을 샘플하지 않는다. */
const CLAY = { light: "#d7b48c", mid: "#c19a6b", dark: "#9a7349", edge: "#7a5a38" }

const TORSO_ROWS = 8
const TORSO_COLS = 5
const LIMB_ROWS = 6

export type BodySurface = {
  /** 입을 부위를 통째로 지울 때 쓰는 외곽. */
  erase: ScreenPoint[]
  /** 점토 몸통 격자. */
  torso: { dest: ScreenPoint[][]; rows: number; cols: number } | null
  /** 점토 팔·다리. */
  limbs: Array<{ dest: ScreenPoint[][]; rows: number; cols: number }>
  yaw: number
  topLeft: ScreenPoint
  topRight: ScreenPoint
  bottomLeft: ScreenPoint
  bottomRight: ScreenPoint
  shoulderSpan: number
}

/**
 * 상의면 상체, 하의면 하체를 관절 사이 영역으로 잡는다.
 * 그 안의 카메라 픽셀은 버리고, 점토 몸통으로 대체한 뒤 옷을 입힌다.
 */
export function placeBodySurface(
  landmarks: PosePoint[],
  category: GarmentCategory,
  toScreen: (point: PosePoint) => ScreenPoint,
  canvasWidth: number,
  canvasHeight: number,
): BodySurface | null {
  if (landmarks.length < 29) return null
  const leftShoulder = landmarks[LEFT_SHOULDER]
  const rightShoulder = landmarks[RIGHT_SHOULDER]
  const leftHip = landmarks[LEFT_HIP]
  const rightHip = landmarks[RIGHT_HIP]
  if (!seen(leftShoulder) || !seen(rightShoulder) || !leftShoulder || !rightShoulder) return null

  const shoulderL = toScreen(leftShoulder)
  const shoulderR = toScreen(rightShoulder)
  const [topLeft0, topRight0] = screenLeftRight(shoulderL, shoulderR)
  const shoulderMid = mid(topLeft0, topRight0)
  const shoulderSpan = Math.max(dist(topLeft0, topRight0), 24)
  const nose = landmarks[NOSE]
  const toward = seen(nose) && nose ? toScreen(nose) : { x: shoulderMid.x, y: shoulderMid.y - shoulderSpan * 0.4 }
  const topPair = liftPair(topLeft0, topRight0, toward, shoulderSpan * 0.18)

  let hipL: ScreenPoint
  let hipR: ScreenPoint
  if (seen(leftHip) && seen(rightHip) && leftHip && rightHip) {
    ;[hipL, hipR] = screenLeftRight(toScreen(leftHip), toScreen(rightHip))
  } else if (category === "bottom") {
    return null
  } else {
    const hipSpan = shoulderSpan * 0.95
    hipL = { x: shoulderMid.x - hipSpan / 2, y: shoulderMid.y + shoulderSpan * 1.7 }
    hipR = { x: shoulderMid.x + hipSpan / 2, y: shoulderMid.y + shoulderSpan * 1.7 }
  }

  const zLeft = leftShoulder.z
  const zRight = rightShoulder.z
  const yaw =
    typeof zLeft === "number" && typeof zRight === "number"
      ? clamp((zLeft - zRight) * (toScreen(leftShoulder).x > toScreen(rightShoulder).x ? -1 : 1) * 2.4, -0.55, 0.55)
      : 0

  if (category === "bottom") {
    const leftLeg = legChain(landmarks, toScreen, LEFT_HIP, LEFT_KNEE, LEFT_ANKLE)
    const rightLeg = legChain(landmarks, toScreen, RIGHT_HIP, RIGHT_KNEE, RIGHT_ANKLE)
    if (!leftLeg || !rightLeg) return null
    const ordered = leftLeg.upper.x <= rightLeg.upper.x ? [leftLeg, rightLeg] : [rightLeg, leftLeg]
    const hipSpan = Math.max(dist(hipL, hipR), 24)
    const bottomLeft = ordered[0].lower
    const bottomRight = ordered[1].lower
    const center = mid(mid(hipL, hipR), mid(bottomLeft, bottomRight))
    if (!inside(center, canvasWidth, canvasHeight)) return null
    const limbs = ordered.map((leg) => clayLimbGrid(leg, hipSpan * 0.5, hipSpan * 0.22))
    const erase = widenOutline(
      [
        inflate(hipL, mid(hipL, hipR), hipSpan * 0.28),
        inflate(hipR, mid(hipL, hipR), hipSpan * 0.28),
        inflate(ordered[1].middle, mid(hipL, hipR), hipSpan * 0.2),
        inflate(ordered[1].lower, mid(hipL, hipR), hipSpan * 0.14),
        inflate(ordered[0].lower, mid(hipL, hipR), hipSpan * 0.14),
        inflate(ordered[0].middle, mid(hipL, hipR), hipSpan * 0.2),
      ],
      1.12,
    )
    return {
      erase,
      torso: clayTorsoGrid(hipL, hipR, {
        x: mid(hipL, hipR).x - hipSpan * 0.15,
        y: mid(hipL, hipR).y + hipSpan * 0.22,
      }, {
        x: mid(hipL, hipR).x + hipSpan * 0.15,
        y: mid(hipL, hipR).y + hipSpan * 0.22,
      }, 1, 1),
      limbs,
      yaw,
      topLeft: hipL,
      topRight: hipR,
      bottomLeft,
      bottomRight,
      shoulderSpan: hipSpan,
    }
  }

  let bottomLeft = hipL
  let bottomRight = hipR
  if (category === "dress") {
    const leftAnkle = landmarks[LEFT_ANKLE]
    const rightAnkle = landmarks[RIGHT_ANKLE]
    const hipMid = mid(hipL, hipR)
    const hemSpan = Math.max(dist(hipL, hipR), shoulderSpan)
    const ankleMid =
      seen(leftAnkle) && seen(rightAnkle) && leftAnkle && rightAnkle
        ? mid(toScreen(leftAnkle), toScreen(rightAnkle))
        : { x: hipMid.x, y: hipMid.y + shoulderSpan * 1.7 }
    bottomLeft = { x: ankleMid.x - hemSpan / 2, y: ankleMid.y }
    bottomRight = { x: ankleMid.x + hemSpan / 2, y: ankleMid.y }
  }

  const center = mid(mid(topPair[0], topPair[1]), mid(bottomLeft, bottomRight))
  if (!inside(center, canvasWidth, canvasHeight)) return null

  const torso = clayTorsoGrid(topPair[0], topPair[1], bottomLeft, bottomRight, 1.05, 0.88)
  const arms = [
    limbChain(landmarks, toScreen, LEFT_SHOULDER, LEFT_ELBOW, LEFT_WRIST),
    limbChain(landmarks, toScreen, RIGHT_SHOULDER, RIGHT_ELBOW, RIGHT_WRIST),
  ].filter((arm): arm is LimbChain => !!arm)
  const limbs = arms.map((arm) => clayLimbGrid(arm, shoulderSpan * 0.28, shoulderSpan * 0.14))

  const erasePoints = [topPair[0], topPair[1], bottomRight, bottomLeft]
  for (const arm of arms) {
    erasePoints.push(arm.upper, arm.middle, arm.lower)
  }
  const erase = hull(erasePoints, shoulderSpan * 0.22)

  return {
    erase,
    torso,
    limbs,
    yaw,
    topLeft: topPair[0],
    topRight: topPair[1],
    bottomLeft,
    bottomRight,
    shoulderSpan,
  }
}

/**
 * 입을 부위의 카메라 픽셀(기존 옷·피부)을 점토로 완전히 덮어 없앤다.
 * 먼저 외곽을 불투명 점토로 메운 뒤, 격자 점토 몸통·팔다리를 조각한다.
 * 옷은 이 다음에 그린다.
 */
export function replaceWithClay(ctx: CanvasRenderingContext2D, surface: BodySurface) {
  ctx.save()
  if (surface.erase.length >= 3) {
    ctx.beginPath()
    surface.erase.forEach((point, index) => {
      if (index === 0) ctx.moveTo(point.x, point.y)
      else ctx.lineTo(point.x, point.y)
    })
    ctx.closePath()
    ctx.fillStyle = CLAY.mid
    ctx.fill()
  }
  if (surface.torso) paintClayGrid(ctx, surface.torso.dest, surface.torso.rows, surface.torso.cols)
  for (const limb of surface.limbs) paintClayGrid(ctx, limb.dest, limb.rows, limb.cols)
  ctx.restore()
}

function clayTorsoGrid(
  topLeft: ScreenPoint,
  topRight: ScreenPoint,
  bottomLeft: ScreenPoint,
  bottomRight: ScreenPoint,
  topBulge: number,
  waistPinch: number,
) {
  const dest: ScreenPoint[][] = []
  for (let row = 0; row <= TORSO_ROWS; row += 1) {
    const along = row / TORSO_ROWS
    const left = lerp(topLeft, bottomLeft, along)
    const right = lerp(topRight, bottomRight, along)
    const center = mid(left, right)
    const bulge = topBulge - (topBulge - waistPinch) * Math.sin(Math.PI * along) * 0.85 - (1 - topBulge) * along * 0.2
    const scale = Math.max(0.72, bulge)
    const edgeLeft = fromCenter(center, left, scale)
    const edgeRight = fromCenter(center, right, scale)
    const rowPoints: ScreenPoint[] = []
    for (let col = 0; col <= TORSO_COLS; col += 1) {
      const across = col / TORSO_COLS
      // 중앙이 앞으로 나온 점토 실루엣
      const crown = 1 - Math.abs(across - 0.5) * 0.18
      const point = lerp(edgeLeft, edgeRight, across)
      rowPoints.push({
        x: center.x + (point.x - center.x) * crown,
        y: point.y - Math.sin(across * Math.PI) * dist(edgeLeft, edgeRight) * 0.015,
      })
    }
    dest.push(rowPoints)
  }
  return { dest, rows: TORSO_ROWS, cols: TORSO_COLS }
}

function clayLimbGrid(chain: LimbChain, halfStart: number, halfEnd: number) {
  const joints = [chain.upper, chain.middle, chain.lower]
  const lengths = [dist(joints[0], joints[1]), dist(joints[1], joints[2])]
  const total = lengths[0] + lengths[1]
  const dest: ScreenPoint[][] = []
  const cols = 3
  for (let row = 0; row <= LIMB_ROWS; row += 1) {
    const along = row / LIMB_ROWS
    const at = pointAlong(joints, lengths, along * Math.max(total, 1))
    const half = halfStart + (halfEnd - halfStart) * along
    dest.push([
      { x: at.point.x - at.normal.x * half, y: at.point.y - at.normal.y * half },
      { x: at.point.x - at.normal.x * half * 0.2, y: at.point.y - at.normal.y * half * 0.2 },
      { x: at.point.x + at.normal.x * half * 0.2, y: at.point.y + at.normal.y * half * 0.2 },
      { x: at.point.x + at.normal.x * half, y: at.point.y + at.normal.y * half },
    ])
  }
  return { dest, rows: LIMB_ROWS, cols }
}

function paintClayGrid(ctx: CanvasRenderingContext2D, dest: ScreenPoint[][], rows: number, cols: number) {
  for (let row = 0; row < rows; row += 1) {
    for (let col = 0; col < cols; col += 1) {
      const a = dest[row]?.[col]
      const b = dest[row]?.[col + 1]
      const c = dest[row + 1]?.[col + 1]
      const d = dest[row + 1]?.[col]
      if (!a || !b || !c || !d) continue
      const across = (col + 0.5) / cols
      const shade = across < 0.22 || across > 0.78 ? CLAY.dark : across > 0.38 && across < 0.62 ? CLAY.light : CLAY.mid
      ctx.beginPath()
      ctx.moveTo(a.x, a.y)
      ctx.lineTo(b.x, b.y)
      ctx.lineTo(c.x, c.y)
      ctx.lineTo(d.x, d.y)
      ctx.closePath()
      ctx.fillStyle = shade
      ctx.fill()
    }
  }
  // 가장자리 점토 윤곽
  const outline: ScreenPoint[] = []
  const top = dest[0]
  const bottom = dest[rows]
  if (!top || !bottom) return
  for (let col = 0; col <= cols; col += 1) {
    const point = top[col]
    if (point) outline.push(point)
  }
  for (let row = 1; row <= rows; row += 1) {
    const point = dest[row]?.[cols]
    if (point) outline.push(point)
  }
  for (let col = cols - 1; col >= 0; col -= 1) {
    const point = bottom[col]
    if (point) outline.push(point)
  }
  for (let row = rows - 1; row >= 1; row -= 1) {
    const point = dest[row]?.[0]
    if (point) outline.push(point)
  }
  if (outline.length < 3) return
  ctx.beginPath()
  outline.forEach((point, index) => {
    if (index === 0) ctx.moveTo(point.x, point.y)
    else ctx.lineTo(point.x, point.y)
  })
  ctx.closePath()
  ctx.strokeStyle = CLAY.edge
  ctx.lineWidth = 1.2
  ctx.stroke()
}

function limbChain(
  landmarks: PosePoint[],
  toScreen: (point: PosePoint) => ScreenPoint,
  upper: number,
  middle: number,
  lower: number,
): LimbChain | null {
  const a = landmarks[upper]
  const b = landmarks[middle]
  const c = landmarks[lower]
  if (!seen(a) || !seen(b) || !seen(c) || !a || !b || !c) return null
  return { upper: toScreen(a), middle: toScreen(b), lower: toScreen(c) }
}

function legChain(
  landmarks: PosePoint[],
  toScreen: (point: PosePoint) => ScreenPoint,
  hip: number,
  knee: number,
  ankle: number,
): LimbChain | null {
  const hipPoint = landmarks[hip]
  const anklePoint = landmarks[ankle]
  if (!seen(hipPoint) || !seen(anklePoint) || !hipPoint || !anklePoint) return null
  const hipScreen = toScreen(hipPoint)
  const ankleScreen = toScreen(anklePoint)
  const kneePoint = landmarks[knee]
  const kneeScreen = seen(kneePoint) && kneePoint ? toScreen(kneePoint) : mid(hipScreen, ankleScreen)
  return { upper: hipScreen, middle: kneeScreen, lower: ankleScreen }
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

function hull(points: ScreenPoint[], pad: number): ScreenPoint[] {
  if (points.length === 0) return []
  let minX = points[0].x
  let maxX = points[0].x
  let minY = points[0].y
  let maxY = points[0].y
  for (const point of points) {
    minX = Math.min(minX, point.x)
    maxX = Math.max(maxX, point.x)
    minY = Math.min(minY, point.y)
    maxY = Math.max(maxY, point.y)
  }
  // 관절 점들의 볼록 껍질에 가깝게, 패딩을 준 다각형
  const center = { x: (minX + maxX) / 2, y: (minY + maxY) / 2 }
  const unique = points.filter((point, index, list) => list.findIndex((other) => dist(other, point) < 2) === index)
  const ordered = unique
    .map((point) => ({ point, angle: Math.atan2(point.y - center.y, point.x - center.x) }))
    .sort((a, b) => a.angle - b.angle)
    .map((item) => inflate(item.point, center, pad))
  return ordered.length >= 3 ? ordered : widenOutline(points, 1.2)
}

function seen(point: PosePoint | undefined) {
  return !!point && Number.isFinite(point.x) && Number.isFinite(point.y)
}

function mid(a: ScreenPoint, b: ScreenPoint): ScreenPoint {
  return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }
}

function dist(a: ScreenPoint, b: ScreenPoint) {
  return Math.hypot(a.x - b.x, a.y - b.y)
}

function inside(point: ScreenPoint, width: number, height: number) {
  return point.x >= 0 && point.y >= 0 && point.x <= width && point.y <= height
}

function screenLeftRight(a: ScreenPoint, b: ScreenPoint): [ScreenPoint, ScreenPoint] {
  return a.x <= b.x ? [a, b] : [b, a]
}

function liftPair(left: ScreenPoint, right: ScreenPoint, toward: ScreenPoint, amount: number): [ScreenPoint, ScreenPoint] {
  const origin = mid(left, right)
  const dx = origin.x - toward.x
  const dy = origin.y - toward.y
  const length = Math.hypot(dx, dy) || 1
  const ox = (dx / length) * amount
  const oy = (dy / length) * amount
  return screenLeftRight({ x: left.x + ox, y: left.y + oy }, { x: right.x + ox, y: right.y + oy })
}

function inflate(point: ScreenPoint, center: ScreenPoint, amount: number): ScreenPoint {
  const dx = point.x - center.x
  const dy = point.y - center.y
  const length = Math.hypot(dx, dy) || 1
  return { x: point.x + (dx / length) * amount, y: point.y + (dy / length) * amount }
}

function widenOutline(points: ScreenPoint[], scale: number): ScreenPoint[] {
  const center = points.reduce((acc, point) => ({ x: acc.x + point.x / points.length, y: acc.y + point.y / points.length }), {
    x: 0,
    y: 0,
  })
  return points.map((point) => ({
    x: center.x + (point.x - center.x) * scale,
    y: center.y + (point.y - center.y) * scale,
  }))
}

function lerp(a: ScreenPoint, b: ScreenPoint, t: number): ScreenPoint {
  return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }
}

function fromCenter(center: ScreenPoint, point: ScreenPoint, scale: number): ScreenPoint {
  return {
    x: center.x + (point.x - center.x) * scale,
    y: center.y + (point.y - center.y) * scale,
  }
}

function clamp(value: number, min: number, max: number) {
  return Math.min(max, Math.max(min, value))
}
