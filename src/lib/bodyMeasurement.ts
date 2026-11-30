import type { Landmark, NormalizedLandmark } from "@mediapipe/tasks-vision"
import type { Confidence } from "../types.ts"

export const EAR_HEIGHT_SCALE = 1.17
export const NOSE_HEIGHT_SCALE = 1.11
/** 엉덩이~발목은 다리 안쪽보다 길다. 키의 2%를 빼 가랑이~발목 길이에 가깝게 둔다. */
export const INSEAM_HEIGHT_OFFSET = 0.02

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
const LEFT_ANKLE = 27
const RIGHT_ANKLE = 28

export type LengthEstimate = {
  guide: string
  confidence: Confidence | null
  shoulderCm: number | null
  armLengthCm: number | null
  inseamCm: number | null
  rangeNotes: string[]
}

type Point = {
  x: number
  y: number
  z: number
  visibility?: number
}

const EMPTY: LengthEstimate = {
  guide: "전신이 화면에 들어오게 서 주세요.",
  confidence: null,
  shoulderCm: null,
  armLengthCm: null,
  inseamCm: null,
  rangeNotes: [],
}

function seen(point: Point | undefined, minimum: number) {
  if (!point || !Number.isFinite(point.x) || !Number.isFinite(point.y)) return false
  if (typeof point.visibility !== "number") return true
  return point.visibility >= minimum
}

function hasPoint(point: Point | undefined) {
  return seen(point, 0)
}

function distance(a: Point, b: Point) {
  return Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z)
}

function midpoint(a: Point, b: Point): Point {
  return {
    x: (a.x + b.x) / 2,
    y: (a.y + b.y) / 2,
    z: (a.z + b.z) / 2,
    visibility: Math.min(a.visibility ?? 0, b.visibility ?? 0),
  }
}

function toCm(meters: number, modelHeightMeters: number, heightCm: number) {
  return (meters / modelHeightMeters) * heightCm
}

function inRange(value: number, min: number, max: number) {
  return value >= min && value <= max
}

function fitCm(value: number, min: number, max: number) {
  if (!Number.isFinite(value)) return null
  const clamped = !inRange(value, min, max)
  const cm = Math.round(Math.min(max, Math.max(min, value)))
  return { cm, clamped }
}

function flatDistance(a: Point, b: Point) {
  return Math.hypot(a.x - b.x, a.y - b.y)
}

export function estimateLengths(
  landmarks: NormalizedLandmark[],
  worldLandmarks: Landmark[],
  heightCm: number,
): LengthEstimate {
  if (landmarks.length < 29) return EMPTY

  const image = landmarks as Point[]
  const world = worldLandmarks as Point[]
  const shoulders = hasPoint(image[LEFT_SHOULDER]) && hasPoint(image[RIGHT_SHOULDER])
  const leftLeg = hasPoint(image[LEFT_HIP]) && hasPoint(image[LEFT_ANKLE])
  const rightLeg = hasPoint(image[RIGHT_HIP]) && hasPoint(image[RIGHT_ANKLE])
  if (!shoulders && !leftLeg && !rightLeg) {
    return { ...EMPTY, guide: "머리부터 발끝까지 화면 안에 서 주세요." }
  }

  const earsVisible = hasPoint(image[LEFT_EAR]) && hasPoint(image[RIGHT_EAR])
  const ankleImage =
    leftLeg && rightLeg
      ? midpoint(image[LEFT_ANKLE], image[RIGHT_ANKLE])
      : leftLeg
        ? image[LEFT_ANKLE]
        : rightLeg
          ? image[RIGHT_ANKLE]
          : null
  const topImage = earsVisible
    ? midpoint(image[LEFT_EAR], image[RIGHT_EAR])
    : hasPoint(image[NOSE])
      ? image[NOSE]
      : null
  const upright = !(topImage && ankleImage && topImage.y >= ankleImage.y)
  const topForScale = upright ? topImage : null
  const ankleForScale = upright ? ankleImage : null

  const bodySpan = topForScale && ankleForScale ? ankleForScale.y - topForScale.y : 0
  const shoulderAngle = shoulders
    ? Math.abs(
        Math.atan2(
          image[RIGHT_SHOULDER].y - image[LEFT_SHOULDER].y,
          image[RIGHT_SHOULDER].x - image[LEFT_SHOULDER].x,
        ) *
          (180 / Math.PI),
      )
    : 90
  const zDiff = shoulders ? Math.abs(image[LEFT_SHOULDER].z - image[RIGHT_SHOULDER].z) : 1
  const frontal =
    earsVisible &&
    shoulders &&
    leftLeg &&
    rightLeg &&
    shoulderAngle <= 12 &&
    zDiff <= 0.12 &&
    bodySpan >= 0.35 &&
    bodySpan <= 0.95

  const worldReady = world.length >= 29
  let modelHeight: number | null = null
  if (worldReady && earsVisible && (leftLeg || rightLeg)) {
    const earMid = midpoint(world[LEFT_EAR], world[RIGHT_EAR])
    const ankleWorld = leftLeg && rightLeg
      ? midpoint(world[LEFT_ANKLE], world[RIGHT_ANKLE])
      : leftLeg
        ? world[LEFT_ANKLE]
        : world[RIGHT_ANKLE]
    modelHeight = distance(earMid, ankleWorld) * EAR_HEIGHT_SCALE
  } else if (worldReady && hasPoint(image[NOSE]) && (leftLeg || rightLeg)) {
    const ankleWorld = leftLeg && rightLeg
      ? midpoint(world[LEFT_ANKLE], world[RIGHT_ANKLE])
      : leftLeg
        ? world[LEFT_ANKLE]
        : world[RIGHT_ANKLE]
    modelHeight = distance(world[NOSE], ankleWorld) * NOSE_HEIGHT_SCALE
  }
  const useWorld = modelHeight !== null && modelHeight >= 0.4 && modelHeight <= 3.5
  const imageHeight = topForScale && ankleForScale
    ? flatDistance(topForScale, ankleForScale) * (earsVisible ? EAR_HEIGHT_SCALE : NOSE_HEIGHT_SCALE)
    : null
  if (!useWorld && (imageHeight === null || imageHeight < 0.05)) {
    return { ...EMPTY, guide: "머리부터 발끝까지 화면 안에 서 주세요." }
  }

  const unit = (metersOrNorm: number) =>
    useWorld && modelHeight !== null
      ? toCm(metersOrNorm, modelHeight, heightCm)
      : toCm(metersOrNorm, imageHeight ?? 1, heightCm)
  const span = (a: number, b: number) =>
    useWorld ? distance(world[a], world[b]) : flatDistance(image[a], image[b])

  const notes: string[] = []
  let clamped = false
  let shoulder: number | null = null
  if (shoulders) {
    const fitted = fitCm(unit(span(LEFT_SHOULDER, RIGHT_SHOULDER)), 30, 60)
    if (fitted) {
      shoulder = fitted.cm
      clamped = clamped || fitted.clamped
      if (fitted.clamped) notes.push("어깨너비는 저장 범위에 맞춰 두었습니다.")
    }
  }

  const armSpan = (shoulderIndex: number, elbow: number, wrist: number) => {
    if (!hasPoint(image[elbow]) || !hasPoint(image[wrist]) || !hasPoint(image[shoulderIndex])) return null
    return span(shoulderIndex, elbow) + span(elbow, wrist)
  }
  const leftArm = armSpan(LEFT_SHOULDER, LEFT_ELBOW, LEFT_WRIST)
  const rightArm = armSpan(RIGHT_SHOULDER, RIGHT_ELBOW, RIGHT_WRIST)
  const armUnits =
    leftArm !== null && rightArm !== null ? (leftArm + rightArm) / 2 : (leftArm ?? rightArm)
  let armLength: number | null = null
  if (armUnits !== null) {
    const fitted = fitCm(unit(armUnits), 40, 90)
    if (fitted) {
      armLength = fitted.cm
      clamped = clamped || fitted.clamped
      if (fitted.clamped) notes.push("팔 길이는 저장 범위에 맞춰 두었습니다.")
    }
  }

  const legUnits = [
    leftLeg ? span(LEFT_HIP, LEFT_ANKLE) : null,
    rightLeg ? span(RIGHT_HIP, RIGHT_ANKLE) : null,
  ].filter((value): value is number => value !== null)
  let inseam: number | null = null
  if (legUnits.length > 0) {
    const average = legUnits.reduce((sum, value) => sum + value, 0) / legUnits.length
    const fitted = fitCm(unit(average) - heightCm * INSEAM_HEIGHT_OFFSET, 50, 100)
    if (fitted) {
      inseam = fitted.cm
      clamped = clamped || fitted.clamped
      if (fitted.clamped) notes.push("다리 안쪽 길이는 저장 범위에 맞춰 두었습니다.")
    }
  }

  if (shoulder === null && armLength === null && inseam === null) {
    return { ...EMPTY, guide: "머리부터 발끝까지 화면 안에 서 주세요." }
  }

  const confidence: Confidence = frontal && useWorld && !clamped ? "high" : "medium"
  return {
    guide: "측정이 완료되었습니다.",
    confidence,
    shoulderCm: shoulder,
    armLengthCm: armLength,
    inseamCm: inseam,
    rangeNotes: notes,
  }
}
