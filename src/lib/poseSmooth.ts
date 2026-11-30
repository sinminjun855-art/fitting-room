export type TrackPoint = {
  x: number
  y: number
  z?: number
  visibility?: number
}

export type PoseSample = {
  landmarks: TrackPoint[]
  world: TrackPoint[]
}

type Sample = {
  at: number
  points: TrackPoint[]
  world: TrackPoint[]
}

const HOLD_MS = 450
const DELAY_MS = 140
/** 작을수록 더 부드럽게 따라가 블록처럼 덜 뛴다. */
const FOLLOW = 0.32

/** 감지 간격 사이를 보간하고, 화면·세계 좌표가 떨리지 않게 조금씩 따라가게 한다. */
export function createPoseTrack() {
  let previous: Sample | null = null
  let latest: Sample | null = null
  let shown: TrackPoint[] | null = null
  let shownWorld: TrackPoint[] | null = null

  function reset() {
    previous = null
    latest = null
    shown = null
    shownWorld = null
  }

  function push(now: number, landmarks: TrackPoint[] | null, world?: TrackPoint[] | null) {
    if (!landmarks || landmarks.length < 29) {
      if (!latest || now - latest.at > HOLD_MS) reset()
      return
    }
    previous = latest
    latest = {
      at: now,
      points: landmarks.map(copyPoint),
      world: (world && world.length >= 29 ? world : landmarks).map(copyPoint),
    }
  }

  function sample(now: number): PoseSample | null {
    if (!latest || now - latest.at > HOLD_MS) {
      reset()
      return null
    }
    const target = targetAt(now - DELAY_MS)
    if (!shown || shown.length !== target.points.length) {
      shown = target.points.map(copyPoint)
      shownWorld = target.world.map(copyPoint)
      return { landmarks: shown, world: shownWorld }
    }
    shown = shown.map((point, index) => mixPoint(point, target.points[index] ?? point))
    shownWorld = (shownWorld ?? target.world).map((point, index) =>
      mixPoint(point, target.world[index] ?? point),
    )
    return { landmarks: shown, world: shownWorld }
  }

  function targetAt(playTime: number) {
    if (!latest) return { points: [] as TrackPoint[], world: [] as TrackPoint[] }
    if (!previous || latest.at <= previous.at) return { points: latest.points, world: latest.world }
    if (playTime <= previous.at) return { points: previous.points, world: previous.world }
    if (playTime >= latest.at) return { points: latest.points, world: latest.world }
    const amount = (playTime - previous.at) / (latest.at - previous.at)
    return {
      points: latest.points.map((point, index) => lerpPoint(previous?.points[index] ?? point, point, amount)),
      world: latest.world.map((point, index) => lerpPoint(previous?.world[index] ?? point, point, amount)),
    }
  }

  return { push, sample, reset }
}

function copyPoint(point: TrackPoint): TrackPoint {
  return { x: point.x, y: point.y, z: point.z, visibility: point.visibility }
}

function mixPoint(current: TrackPoint, next: TrackPoint): TrackPoint {
  return {
    x: follow(current.x, next.x),
    y: follow(current.y, next.y),
    z:
      Number.isFinite(current.z) && Number.isFinite(next.z)
        ? follow(current.z as number, next.z as number)
        : next.z,
    visibility: next.visibility,
  }
}

function follow(current: number, next: number) {
  if (!Number.isFinite(next)) return current
  if (!Number.isFinite(current)) return next
  return current + (next - current) * FOLLOW
}

function lerpPoint(from: TrackPoint, to: TrackPoint, amount: number): TrackPoint {
  return {
    x: from.x + (to.x - from.x) * amount,
    y: from.y + (to.y - from.y) * amount,
    z:
      Number.isFinite(from.z) && Number.isFinite(to.z)
        ? (from.z as number) + ((to.z as number) - (from.z as number)) * amount
        : to.z,
    visibility: to.visibility,
  }
}
