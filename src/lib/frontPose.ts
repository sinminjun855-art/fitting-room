type PosePoint = {
  x: number
  y: number
  z?: number
  visibility?: number
}

const NOSE = 0
const LEFT_SHOULDER = 11
const RIGHT_SHOULDER = 12
const LEFT_ANKLE = 27
const RIGHT_ANKLE = 28

function hasCoord(point: PosePoint | undefined) {
  return !!point && Number.isFinite(point.x) && Number.isFinite(point.y)
}

/**
 * 입어보기용 정면 판정.
 * 측정 때의 귀·가시성 0.5 조건은 후면 카메라에서 옷을 항상 숨겼다.
 * 어깨가 보이고, 어깨선이 많이 기울지 않았으며, 깊이 차이가 크지 않으면 정면으로 본다.
 */
export function isFrontFacing(landmarks: PosePoint[]): boolean {
  if (landmarks.length < 29) return false
  const left = landmarks[LEFT_SHOULDER]
  const right = landmarks[RIGHT_SHOULDER]
  if (!hasCoord(left) || !hasCoord(right)) return false

  const shoulderAngle = Math.abs(
    Math.atan2(right.y - left.y, right.x - left.x) * (180 / Math.PI),
  )
  const zDiff = Math.abs((left.z ?? 0) - (right.z ?? 0))
  if (shoulderAngle > 28 || zDiff > 0.28) return false

  if (hasCoord(landmarks[LEFT_ANKLE]) && hasCoord(landmarks[RIGHT_ANKLE])) {
    const ankleY = (landmarks[LEFT_ANKLE].y + landmarks[RIGHT_ANKLE].y) / 2
    const topY = hasCoord(landmarks[NOSE]) ? landmarks[NOSE].y : (left.y + right.y) / 2
    if (topY >= ankleY) return false
  }
  return true
}
