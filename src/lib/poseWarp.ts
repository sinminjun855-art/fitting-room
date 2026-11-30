import type { GarmentCategory } from "../types.ts"
import { triangleTransform, type ScreenPoint } from "./drawGarment.ts"

export type PoseLandmark = {
  x: number
  y: number
  z?: number
  visibility?: number
}

/** Decart(또는 테스트)로 만든 입은 프레임 + 그 순간의 포즈(2D·3D). */
export type FitSession = {
  image: CanvasImageSource
  width: number
  height: number
  base: PoseLandmark[]
  baseWorld: PoseLandmark[]
  category: GarmentCategory
}

const NOSE = 0
const LEFT_EAR = 7
const RIGHT_EAR = 8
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
const LEFT_HEEL = 29
const RIGHT_HEEL = 30
const LEFT_FOOT = 31
const RIGHT_FOOT = 32

/** 화면 좌표가 신뢰할 만한 가시성. 이하면 world로 복원한다. */
const VIS_OK = 0.45

/**
 * 머리·어깨선·몸통만. 팔은 여기에 넣지 않는다.
 * (예전에는 몸통 큰 격자 + 팔 격자가 같은 샷을 두 번 그려 이중이 됐다.)
 */
const HEAD_TORSO_FACES: Array<[number, number, number]> = [
  [LEFT_EAR, NOSE, RIGHT_EAR],
  [LEFT_EAR, LEFT_SHOULDER, NOSE],
  [NOSE, RIGHT_SHOULDER, RIGHT_EAR],
  [LEFT_SHOULDER, NOSE, RIGHT_SHOULDER],
  [LEFT_SHOULDER, RIGHT_SHOULDER, RIGHT_HIP],
  [LEFT_SHOULDER, RIGHT_HIP, LEFT_HIP],
]

const SUBDIVISIONS = 2
const LIMB_ROWS = 8
const LIMB_COLS = 3

type WorldMap = {
  origin: ScreenPoint
  /** 미터 → 화면 픽셀 */
  scale: number
}

/**
 * 카메라로는 현재 포즈만 읽고, 착용 샷 픽셀을 워프한다.
 * 2D 가시성이 낮은 관절은 worldLandmarks로 복원해 팔이 몸통에 붙는 현상을 줄인다.
 */
export function drawSessionWarp(
  ctx: CanvasRenderingContext2D,
  session: FitSession,
  current: PoseLandmark[],
  currentWorld: PoseLandmark[],
  toScreen: (point: PoseLandmark) => ScreenPoint,
  widthScale: number,
) {
  if (session.base.length < 29 || current.length < 29) return false
  const toImage = (point: PoseLandmark): ScreenPoint => ({
    x: point.x * session.width,
    y: point.y * session.height,
  })
  const baseWorld = session.baseWorld.length >= 29 ? session.baseWorld : session.base
  const liveWorld = currentWorld.length >= 29 ? currentWorld : current
  const srcMap = buildWorldMap(session.base, baseWorld, toImage)
  const destMap = buildWorldMap(current, liveWorld, toScreen)

  ctx.save()
  ctx.imageSmoothingEnabled = true
  let drawn = false

  if (session.category === "bottom") {
    drawn =
      drawLimbBand(
        ctx,
        session,
        current,
        liveWorld,
        baseWorld,
        toImage,
        toScreen,
        srcMap,
        destMap,
        widthScale,
        LEFT_HIP,
        LEFT_KNEE,
        LEFT_ANKLE,
        LEFT_FOOT,
        0.48,
        0.2,
      ) || drawn
    drawn =
      drawLimbBand(
        ctx,
        session,
        current,
        liveWorld,
        baseWorld,
        toImage,
        toScreen,
        srcMap,
        destMap,
        widthScale,
        RIGHT_HIP,
        RIGHT_KNEE,
        RIGHT_ANKLE,
        RIGHT_FOOT,
        0.48,
        0.2,
      ) || drawn
  } else {
    drawn = drawHeadTorso(ctx, session, current, liveWorld, toImage, toScreen, destMap, widthScale) || drawn
    drawn =
      drawLimbBand(
        ctx,
        session,
        current,
        liveWorld,
        baseWorld,
        toImage,
        toScreen,
        srcMap,
        destMap,
        widthScale,
        LEFT_SHOULDER,
        LEFT_ELBOW,
        LEFT_WRIST,
        null,
        0.22,
        0.1,
      ) || drawn
    drawn =
      drawLimbBand(
        ctx,
        session,
        current,
        liveWorld,
        baseWorld,
        toImage,
        toScreen,
        srcMap,
        destMap,
        widthScale,
        RIGHT_SHOULDER,
        RIGHT_ELBOW,
        RIGHT_WRIST,
        null,
        0.22,
        0.1,
      ) || drawn
    if (session.category === "dress") {
      drawn =
        drawLimbBand(
          ctx,
          session,
          current,
          liveWorld,
          baseWorld,
          toImage,
          toScreen,
          srcMap,
          destMap,
          widthScale,
          LEFT_HIP,
          LEFT_KNEE,
          LEFT_ANKLE,
          LEFT_FOOT,
          0.42,
          0.18,
        ) || drawn
      drawn =
        drawLimbBand(
          ctx,
          session,
          current,
          liveWorld,
          baseWorld,
          toImage,
          toScreen,
          srcMap,
          destMap,
          widthScale,
          RIGHT_HIP,
          RIGHT_KNEE,
          RIGHT_ANKLE,
          RIGHT_FOOT,
          0.42,
          0.18,
        ) || drawn
    }
  }

  ctx.restore()
  return drawn
}

export function meshFaceStats(category: GarmentCategory) {
  const torsoFaces = category === "bottom" ? 0 : HEAD_TORSO_FACES.length
  const limbs = category === "bottom" ? 2 : category === "dress" ? 4 : 2
  const leafTorso = torsoFaces * 4 ** SUBDIVISIONS
  const leafLimbs = limbs * LIMB_ROWS * LIMB_COLS * 2
  return { torsoFaces, limbs, leafTorso, leafLimbs, subdivisions: SUBDIVISIONS }
}

export function sampleShoulderWarp(
  base: PoseLandmark[],
  current: PoseLandmark[],
  imageWidth: number,
  imageHeight: number,
  toScreen: (point: PoseLandmark) => ScreenPoint,
  widthScale = 1,
) {
  const toImage = (point: PoseLandmark): ScreenPoint => ({
    x: point.x * imageWidth,
    y: point.y * imageHeight,
  })
  const src = projectCore(base, base, toImage, null, 1)
  const dest = projectCore(current, current, toScreen, null, widthScale)
  return {
    srcLeft: src?.[LEFT_SHOULDER] ?? null,
    srcRight: src?.[RIGHT_SHOULDER] ?? null,
    destLeft: dest?.[LEFT_SHOULDER] ?? null,
    destRight: dest?.[RIGHT_SHOULDER] ?? null,
  }
}

function drawHeadTorso(
  ctx: CanvasRenderingContext2D,
  session: FitSession,
  current: PoseLandmark[],
  currentWorld: PoseLandmark[],
  toImage: (point: PoseLandmark) => ScreenPoint,
  toScreen: (point: PoseLandmark) => ScreenPoint,
  destMap: WorldMap | null,
  widthScale: number,
) {
  const src = projectCore(session.base, session.baseWorld, toImage, null, 1)
  const dest = projectCore(current, currentWorld, toScreen, destMap, widthScale)
  if (!src || !dest) return false
  let drawn = false
  for (const face of HEAD_TORSO_FACES) {
    const s0 = src[face[0]]
    const s1 = src[face[1]]
    const s2 = src[face[2]]
    const d0 = dest[face[0]]
    const d1 = dest[face[1]]
    const d2 = dest[face[2]]
    if (!s0 || !s1 || !s2 || !d0 || !d1 || !d2) continue
    drawn = paintSubdivided(ctx, session.image, s0, s1, s2, d0, d1, d2, SUBDIVISIONS) || drawn
  }
  return drawn
}

/**
 * 팔·다리 띠. 몸통 중심에서 바깥쪽으로만 두께를 줘서
 * 몸통 메시와 같은 픽셀을 다시 덮지 않게 한다.
 * 손목·발목이 가려지면 world 3D로 관절을 복원한다.
 */
function drawLimbBand(
  ctx: CanvasRenderingContext2D,
  session: FitSession,
  current: PoseLandmark[],
  currentWorld: PoseLandmark[],
  baseWorld: PoseLandmark[],
  toImage: (point: PoseLandmark) => ScreenPoint,
  toScreen: (point: PoseLandmark) => ScreenPoint,
  srcMap: WorldMap | null,
  destMap: WorldMap | null,
  widthScale: number,
  upper: number,
  middle: number,
  lower: number,
  tip: number | null,
  halfStartRatio: number,
  halfEndRatio: number,
) {
  const srcChain = limbChain(session.base, baseWorld, toImage, srcMap, upper, middle, lower, tip)
  const destChain = limbChain(current, currentWorld, toScreen, destMap, upper, middle, lower, tip)
  if (!srcChain || !destChain) return false

  // 3D 뼈 길이로 화면 띠 길이가 너무 짧아지지 않게 보정한다.
  const worldLen = worldChainLength(currentWorld, upper, middle, lower, tip)
  const screenLen = chainLength(destChain)
  const lengthBoost =
    destMap && worldLen > 0.02 && screenLen > 1
      ? Math.min(1.55, Math.max(1, (worldLen * destMap.scale) / screenLen))
      : 1
  const stretchedDest = lengthBoost > 1.05 ? stretchChainFromRoot(destChain, lengthBoost) : destChain

  const torsoOut = outwardNormal(stretchedDest, current, currentWorld, toScreen, destMap)
  const span = Math.max(chainLength(stretchedDest), 24)
  const depthThin = foreshortenFactor(currentWorld, upper, lower)
  const src = limbGrid(srcChain, span * halfStartRatio, span * halfEndRatio, torsoOut)
  const dest = limbGrid(
    stretchedDest,
    span * halfStartRatio * widthScale * depthThin,
    span * halfEndRatio * widthScale * depthThin,
    torsoOut,
  )
  paintGrid(ctx, session.image, src, dest, LIMB_ROWS, LIMB_COLS)
  return true
}

function projectCore(
  landmarks: PoseLandmark[],
  world: PoseLandmark[],
  map: (point: PoseLandmark) => ScreenPoint,
  worldMap: WorldMap | null,
  widthScale: number,
) {
  const points: Array<ScreenPoint | null> = Array.from({ length: 33 }, () => null)
  for (const index of [NOSE, LEFT_EAR, RIGHT_EAR, LEFT_SHOULDER, RIGHT_SHOULDER, LEFT_HIP, RIGHT_HIP]) {
    points[index] = resolveJoint(index, landmarks, world, map, worldMap)
  }
  if (!points[LEFT_SHOULDER] || !points[RIGHT_SHOULDER]) return null
  fillHead(points, landmarks, world, map, worldMap)
  if (!points[LEFT_HIP] || !points[RIGHT_HIP]) {
    const span = distance(points[LEFT_SHOULDER], points[RIGHT_SHOULDER])
    const midShoulder = mid(points[LEFT_SHOULDER], points[RIGHT_SHOULDER])
    points[LEFT_HIP] = { x: midShoulder.x - span * 0.42, y: midShoulder.y + span * 1.55 }
    points[RIGHT_HIP] = { x: midShoulder.x + span * 0.42, y: midShoulder.y + span * 1.55 }
  }
  if (widthScale !== 1) {
    const center = mid(mid(points[LEFT_SHOULDER]!, points[RIGHT_SHOULDER]!), mid(points[LEFT_HIP]!, points[RIGHT_HIP]!))
    for (const index of [LEFT_SHOULDER, RIGHT_SHOULDER, LEFT_HIP, RIGHT_HIP, LEFT_EAR, RIGHT_EAR, NOSE]) {
      const point = points[index]
      if (point) points[index] = fromCenter(center, point, widthScale)
    }
  }
  return points
}

function fillHead(
  points: Array<ScreenPoint | null>,
  landmarks: PoseLandmark[],
  world: PoseLandmark[],
  map: (point: PoseLandmark) => ScreenPoint,
  worldMap: WorldMap | null,
) {
  const leftShoulder = points[LEFT_SHOULDER]!
  const rightShoulder = points[RIGHT_SHOULDER]!
  const shoulderMid = mid(leftShoulder, rightShoulder)
  const span = distance(leftShoulder, rightShoulder)
  if (!points[NOSE]) {
    points[NOSE] =
      resolveJoint(NOSE, landmarks, world, map, worldMap) ??
      { x: shoulderMid.x, y: shoulderMid.y - span * 0.58 }
  }
  if (!points[LEFT_EAR]) {
    points[LEFT_EAR] =
      resolveJoint(LEFT_EAR, landmarks, world, map, worldMap) ??
      { x: Math.min(leftShoulder.x, points[NOSE]!.x) - span * 0.06, y: points[NOSE]!.y + span * 0.04 }
  }
  if (!points[RIGHT_EAR]) {
    points[RIGHT_EAR] =
      resolveJoint(RIGHT_EAR, landmarks, world, map, worldMap) ??
      { x: Math.max(rightShoulder.x, points[NOSE]!.x) + span * 0.06, y: points[NOSE]!.y + span * 0.04 }
  }
}

function limbChain(
  landmarks: PoseLandmark[],
  world: PoseLandmark[],
  map: (point: PoseLandmark) => ScreenPoint,
  worldMap: WorldMap | null,
  upper: number,
  middle: number,
  lower: number,
  tip: number | null,
) {
  const upperPt = resolveJoint(upper, landmarks, world, map, worldMap)
  const lowerPt = resolveJoint(lower, landmarks, world, map, worldMap)
  if (!upperPt || !lowerPt) return null
  const middlePt = resolveJoint(middle, landmarks, world, map, worldMap) ?? mid(upperPt, lowerPt)
  const points = [upperPt, middlePt, lowerPt]
  if (tip !== null) {
    const tipPt =
      resolveJoint(tip, landmarks, world, map, worldMap) ??
      resolveJoint(tip === LEFT_FOOT ? LEFT_HEEL : RIGHT_HEEL, landmarks, world, map, worldMap)
    points.push(tipPt ?? { x: lowerPt.x, y: lowerPt.y + 10 })
  }
  return points
}

/** 가시성이 충분하면 2D, 아니면 world→화면 투영. */
function resolveJoint(
  index: number,
  landmarks: PoseLandmark[],
  world: PoseLandmark[],
  map: (point: PoseLandmark) => ScreenPoint,
  worldMap: WorldMap | null,
): ScreenPoint | null {
  const lm = landmarks[index]
  const vis = lm?.visibility
  if (seen(lm) && lm && (vis === undefined || vis >= VIS_OK)) return map(lm)
  if (worldMap && world[index] && Number.isFinite(world[index]!.x)) {
    return projectWorld(world[index]!, worldMap)
  }
  if (seen(lm) && lm) return map(lm)
  return null
}

function buildWorldMap(
  image: PoseLandmark[],
  world: PoseLandmark[],
  map: (point: PoseLandmark) => ScreenPoint,
): WorldMap | null {
  const leftI = image[LEFT_SHOULDER]
  const rightI = image[RIGHT_SHOULDER]
  const leftW = world[LEFT_SHOULDER]
  const rightW = world[RIGHT_SHOULDER]
  const hipLI = image[LEFT_HIP]
  const hipRI = image[RIGHT_HIP]
  if (!seen(leftI) || !seen(rightI) || !leftW || !rightW || !leftI || !rightI) return null
  const leftS = map(leftI)
  const rightS = map(rightI)
  const screenSpan = distance(leftS, rightS)
  const worldSpan = Math.hypot(leftW.x - rightW.x, leftW.y - rightW.y, (leftW.z ?? 0) - (rightW.z ?? 0))
  if (screenSpan < 4 || worldSpan < 0.02) return null
  const origin =
    seen(hipLI) && seen(hipRI) && hipLI && hipRI
      ? mid(map(hipLI), map(hipRI))
      : mid(leftS, rightS)
  return { origin, scale: screenSpan / worldSpan }
}

function projectWorld(point: PoseLandmark, worldMap: WorldMap): ScreenPoint {
  // MediaPipe world: 엉덩이 중심, +y 위. 화면은 +y 아래.
  return {
    x: worldMap.origin.x + point.x * worldMap.scale,
    y: worldMap.origin.y - point.y * worldMap.scale,
  }
}

function worldChainLength(
  world: PoseLandmark[],
  upper: number,
  middle: number,
  lower: number,
  tip: number | null,
) {
  const indices = [upper, middle, lower]
  if (tip !== null) indices.push(tip)
  let total = 0
  for (let i = 0; i < indices.length - 1; i += 1) {
    const a = world[indices[i]!]
    const b = world[indices[i + 1]!]
    if (!a || !b) continue
    total += Math.hypot(a.x - b.x, a.y - b.y, (a.z ?? 0) - (b.z ?? 0))
  }
  return total
}

/** 팔이 카메라 축으로 들어갈수록 띠를 얇게(원근). */
function foreshortenFactor(world: PoseLandmark[], upper: number, lower: number) {
  const a = world[upper]
  const b = world[lower]
  if (!a || !b) return 1
  const dx = b.x - a.x
  const dy = b.y - a.y
  const dz = (b.z ?? 0) - (a.z ?? 0)
  const len = Math.hypot(dx, dy, dz) || 1
  const lateral = Math.hypot(dx, dy) / len
  return 0.55 + 0.45 * Math.min(1, Math.max(0.2, lateral))
}

function stretchChainFromRoot(chain: ScreenPoint[], boost: number): ScreenPoint[] {
  const root = chain[0]
  if (!root) return chain
  return chain.map((point, index) => {
    if (index === 0) return point
    return {
      x: root.x + (point.x - root.x) * boost,
      y: root.y + (point.y - root.y) * boost,
    }
  })
}

function outwardNormal(
  chain: ScreenPoint[],
  current: PoseLandmark[],
  world: PoseLandmark[],
  toScreen: (point: PoseLandmark) => ScreenPoint,
  worldMap: WorldMap | null,
): ScreenPoint {
  const first = chain[0]
  const second = chain[1] ?? chain[0]
  if (!first || !second) return { x: 1, y: 0 }
  const dx = second.x - first.x
  const dy = second.y - first.y
  const length = Math.hypot(dx, dy) || 1
  let nx = -dy / length
  let ny = dx / length
  const bodyLeft = resolveJoint(LEFT_HIP, current, world, toScreen, worldMap)
  const bodyRight = resolveJoint(RIGHT_HIP, current, world, toScreen, worldMap)
  if (bodyLeft && bodyRight) {
    const body = mid(bodyLeft, bodyRight)
    const away = { x: first.x - body.x, y: first.y - body.y }
    if (away.x * nx + away.y * ny < 0) {
      nx = -nx
      ny = -ny
    }
  }
  return { x: nx, y: ny }
}

function limbGrid(joints: ScreenPoint[], halfStart: number, halfEnd: number, outward: ScreenPoint) {
  const lengths: number[] = []
  for (let i = 0; i < joints.length - 1; i += 1) {
    lengths.push(distance(joints[i]!, joints[i + 1]!))
  }
  const total = Math.max(lengths.reduce((sum, value) => sum + value, 0), 1)
  const dest: ScreenPoint[][] = []
  for (let row = 0; row <= LIMB_ROWS; row += 1) {
    const along = row / LIMB_ROWS
    const at = pointAlong(joints, lengths, along * total)
    const half = halfStart + (halfEnd - halfStart) * along
    const inner = half * 0.35
    const outer = half
    const rowPoints: ScreenPoint[] = []
    for (let col = 0; col <= LIMB_COLS; col += 1) {
      const t = col / LIMB_COLS
      rowPoints.push({
        x: at.point.x + outward.x * (-inner + (outer + inner) * t),
        y: at.point.y + outward.y * (-inner + (outer + inner) * t),
      })
    }
    dest.push(rowPoints)
  }
  return dest
}

function chainLength(joints: ScreenPoint[]) {
  let total = 0
  for (let i = 0; i < joints.length - 1; i += 1) total += distance(joints[i]!, joints[i + 1]!)
  return total
}

function pointAlong(joints: ScreenPoint[], lengths: number[], distanceAlong: number) {
  let traveled = 0
  for (let i = 0; i < lengths.length; i += 1) {
    const span = lengths[i] ?? 0
    const from = joints[i]!
    const to = joints[i + 1]!
    if (traveled + span >= distanceAlong || i === lengths.length - 1) {
      const amount = span > 0 ? Math.min(1, Math.max(0, (distanceAlong - traveled) / span)) : 0
      const point = lerp(from, to, amount)
      const dx = to.x - from.x
      const dy = to.y - from.y
      const length = Math.hypot(dx, dy) || 1
      return { point, normal: { x: -dy / length, y: dx / length } }
    }
    traveled += span
  }
  const last = joints[joints.length - 1]!
  return { point: last, normal: { x: 1, y: 0 } }
}

function paintSubdivided(
  ctx: CanvasRenderingContext2D,
  image: CanvasImageSource,
  s0: ScreenPoint,
  s1: ScreenPoint,
  s2: ScreenPoint,
  d0: ScreenPoint,
  d1: ScreenPoint,
  d2: ScreenPoint,
  depth: number,
): boolean {
  if (depth <= 0) {
    drawTriangle(ctx, image, s0, s1, s2, d0, d1, d2)
    return true
  }
  const sm01 = mid(s0, s1)
  const sm12 = mid(s1, s2)
  const sm20 = mid(s2, s0)
  const dm01 = mid(d0, d1)
  const dm12 = mid(d1, d2)
  const dm20 = mid(d2, d0)
  paintSubdivided(ctx, image, s0, sm01, sm20, d0, dm01, dm20, depth - 1)
  paintSubdivided(ctx, image, sm01, s1, sm12, dm01, d1, dm12, depth - 1)
  paintSubdivided(ctx, image, sm20, sm12, s2, dm20, dm12, d2, depth - 1)
  paintSubdivided(ctx, image, sm01, sm12, sm20, dm01, dm12, dm20, depth - 1)
  return true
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
      const s00 = src[row]?.[col]
      const s10 = src[row]?.[col + 1]
      const s01 = src[row + 1]?.[col]
      const s11 = src[row + 1]?.[col + 1]
      const d00 = dest[row]?.[col]
      const d10 = dest[row]?.[col + 1]
      const d01 = dest[row + 1]?.[col]
      const d11 = dest[row + 1]?.[col + 1]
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
  const grown = growTriangle(d0, d1, d2, 0.55)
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

function growTriangle(
  d0: ScreenPoint,
  d1: ScreenPoint,
  d2: ScreenPoint,
  amount: number,
): [ScreenPoint, ScreenPoint, ScreenPoint] {
  const center = { x: (d0.x + d1.x + d2.x) / 3, y: (d0.y + d1.y + d2.y) / 3 }
  const push = (point: ScreenPoint): ScreenPoint => {
    const dx = point.x - center.x
    const dy = point.y - center.y
    const length = Math.hypot(dx, dy) || 1
    return { x: point.x + (dx / length) * amount, y: point.y + (dy / length) * amount }
  }
  return [push(d0), push(d1), push(d2)]
}

function seen(point: PoseLandmark | undefined) {
  return !!point && Number.isFinite(point.x) && Number.isFinite(point.y)
}

function mid(a: ScreenPoint, b: ScreenPoint): ScreenPoint {
  return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }
}

function lerp(a: ScreenPoint, b: ScreenPoint, t: number): ScreenPoint {
  return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }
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
