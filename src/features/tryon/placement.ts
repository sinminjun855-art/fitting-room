import type { GarmentCategory } from "../../types.ts"
import type { LimbChain, ScreenPoint } from "../../lib/drawGarment.ts"

type PosePoint = {
  x: number
  y: number
  visibility?: number
}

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

export const TOP_WIDTH_SCALE = 1.05
export const BOTTOM_WIDTH_SCALE = 1.4

export type GarmentSlot = {
  topLeft: ScreenPoint
  topRight: ScreenPoint
  bottomLeft: ScreenPoint
  bottomRight: ScreenPoint
  shoulderSpan: number
  leftSleeve: LimbChain | null
  rightSleeve: LimbChain | null
  leftLeg: LimbChain | null
  rightLeg: LimbChain | null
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

export function placeGarment(
  landmarks: PosePoint[],
  category: GarmentCategory,
  toScreen: (point: PosePoint) => ScreenPoint,
  canvasWidth: number,
  canvasHeight: number,
): GarmentSlot | null {
  if (landmarks.length < 29) return null
  const leftShoulder = landmarks[LEFT_SHOULDER]
  const rightShoulder = landmarks[RIGHT_SHOULDER]
  const leftHip = landmarks[LEFT_HIP]
  const rightHip = landmarks[RIGHT_HIP]
  const leftAnkle = landmarks[LEFT_ANKLE]
  const rightAnkle = landmarks[RIGHT_ANKLE]

  if (!seen(leftShoulder) || !seen(rightShoulder) || !leftShoulder || !rightShoulder) return null
  if (category === "bottom" && (!seen(leftHip) || !seen(rightHip) || !leftHip || !rightHip)) return null

  const shoulderLeft = toScreen(leftShoulder)
  const shoulderRight = toScreen(rightShoulder)
  const shoulderMid = mid(shoulderLeft, shoulderRight)
  const shoulderSpan = Math.max(dist(shoulderLeft, shoulderRight), 24)
  let hipMid =
    seen(leftHip) && seen(rightHip) && leftHip && rightHip
      ? mid(toScreen(leftHip), toScreen(rightHip))
      : null
  let ankleMid =
    seen(leftAnkle) && seen(rightAnkle) && leftAnkle && rightAnkle
      ? mid(toScreen(leftAnkle), toScreen(rightAnkle))
      : null
  if (!hipMid && category !== "bottom") {
    hipMid = { x: shoulderMid.x, y: shoulderMid.y + shoulderSpan * 1.7 }
  }
  const hipLeft = seen(leftHip) && seen(rightHip) && leftHip && rightHip ? toScreen(leftHip) : null
  const hipRight = hipLeft && rightHip ? toScreen(rightHip) : null

  let topPair: [ScreenPoint, ScreenPoint]
  let bottomPair: [ScreenPoint, ScreenPoint]
  if (category === "bottom") {
    if (!hipLeft || !hipRight || !hipMid) return null
    const hipSpan = Math.max(dist(hipLeft, hipRight), 24)
    if (!ankleMid) ankleMid = { x: hipMid.x, y: hipMid.y + hipSpan * 2.2 }
    const ankleHalf = hipSpan * 0.42
    const ankleLeft = seen(leftAnkle) && leftAnkle ? toScreen(leftAnkle) : { x: ankleMid.x - ankleHalf, y: ankleMid.y }
    const ankleRight = seen(rightAnkle) && rightAnkle ? toScreen(rightAnkle) : { x: ankleMid.x + ankleHalf, y: ankleMid.y }
    topPair = screenLeftRight(hipLeft, hipRight)
    bottomPair = screenLeftRight(ankleLeft, ankleRight)
  } else if (!hipMid || !hipLeft || !hipRight) {
    if (!hipMid) return null
    const hipSpan = shoulderSpan * 0.9
    topPair = liftPair(shoulderLeft, shoulderRight, hipMid, shoulderSpan * 0.14)
    bottomPair = screenLeftRight(
      { x: hipMid.x - hipSpan / 2, y: hipMid.y },
      { x: hipMid.x + hipSpan / 2, y: hipMid.y },
    )
  } else if (category === "dress") {
    if (!ankleMid) ankleMid = { x: hipMid.x, y: hipMid.y + shoulderSpan * 1.6 }
    const hemSpan = Math.max(dist(hipLeft, hipRight), shoulderSpan)
    topPair = liftPair(shoulderLeft, shoulderRight, hipMid, shoulderSpan * 0.14)
    bottomPair = screenLeftRight(
      { x: ankleMid.x - hemSpan / 2, y: ankleMid.y },
      { x: ankleMid.x + hemSpan / 2, y: ankleMid.y },
    )
  } else {
    topPair = liftPair(shoulderLeft, shoulderRight, hipMid, shoulderSpan * 0.14)
    bottomPair = screenLeftRight(hipLeft, hipRight)
  }

  const center = mid(mid(topPair[0], topPair[1]), mid(bottomPair[0], bottomPair[1]))
  if (!inside(center, canvasWidth, canvasHeight)) return null
  const arms = category === "bottom" ? { left: null, right: null } : screenOrder(
    limbChain(landmarks, toScreen, LEFT_SHOULDER, LEFT_ELBOW, LEFT_WRIST),
    limbChain(landmarks, toScreen, RIGHT_SHOULDER, RIGHT_ELBOW, RIGHT_WRIST),
  )
  const legs = category === "bottom" ? screenOrder(
    legChain(landmarks, toScreen, LEFT_HIP, LEFT_KNEE, LEFT_ANKLE),
    legChain(landmarks, toScreen, RIGHT_HIP, RIGHT_KNEE, RIGHT_ANKLE),
  ) : { left: null, right: null }
  return {
    topLeft: topPair[0],
    topRight: topPair[1],
    bottomLeft: bottomPair[0],
    bottomRight: bottomPair[1],
    shoulderSpan: category === "bottom" ? Math.max(dist(topPair[0], topPair[1]), 24) : shoulderSpan,
    leftSleeve: arms.left,
    rightSleeve: arms.right,
    leftLeg: legs.left,
    rightLeg: legs.right,
  }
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

function screenOrder(first: LimbChain | null, second: LimbChain | null) {
  if (!first || !second) return { left: null, right: null }
  return first.upper.x <= second.upper.x ? { left: first, right: second } : { left: second, right: first }
}
