export type DriftPoint = {
  x: number
  y: number
  z?: number
  visibility?: number
}

/** 어깨·엉덩이·손목. 이 점들이 기준 포즈에서 너무 멀어지면 Decart를 다시 부른다. */
const KEY_JOINTS = [11, 12, 15, 16, 23, 24]

/** 정규화 좌표 평균 이동. 이 값을 넘으면 경고 + 재부트스트랩. */
export const POSE_DRIFT_THRESHOLD = 0.085

export function poseDrift(base: DriftPoint[] | null, current: DriftPoint[] | null) {
  if (!base || !current || base.length < 29 || current.length < 29) return 0
  let total = 0
  let count = 0
  for (const index of KEY_JOINTS) {
    const from = base[index]
    const to = current[index]
    if (!from || !to || !Number.isFinite(from.x) || !Number.isFinite(to.x)) continue
    total += Math.hypot(to.x - from.x, to.y - from.y)
    count += 1
  }
  return count === 0 ? 0 : total / count
}

export function copyLandmarks(points: DriftPoint[]) {
  return points.map((point) => ({
    x: point.x,
    y: point.y,
    z: point.z,
    visibility: point.visibility,
  }))
}
