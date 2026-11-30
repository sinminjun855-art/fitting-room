import {
  FilesetResolver,
  PoseLandmarker,
  type NormalizedLandmark,
  type Landmark,
} from "@mediapipe/tasks-vision"

export type PoseFrame = {
  landmarks: NormalizedLandmark[]
  worldLandmarks: Landmark[]
}

let landmarkerPromise: Promise<PoseLandmarker> | null = null
let runningMode: "IMAGE" | "VIDEO" | null = null
let lastTimestamp = 0
let relaxedVideo = false

/** iPhone 16 Pro급에서는 heavy. 실패 시 full → lite 순으로 내린다. */
const MODEL_CANDIDATES = [
  "/models/pose_landmarker_heavy.task",
  "/models/pose_landmarker_full.task",
  "/models/pose_landmarker_lite.task",
]

async function createLandmarker(mode: "IMAGE" | "VIDEO") {
  const vision = await FilesetResolver.forVisionTasks("/mediapipe", false)
  let lastError: unknown = null
  for (const modelAssetPath of MODEL_CANDIDATES) {
    const options = {
      baseOptions: {
        modelAssetPath,
        delegate: "GPU" as const,
      },
      numPoses: 1,
      runningMode: mode,
    }
    try {
      return await PoseLandmarker.createFromOptions(vision, options)
    } catch (error) {
      lastError = error
      try {
        return await PoseLandmarker.createFromOptions(vision, {
          ...options,
          baseOptions: { ...options.baseOptions, delegate: "CPU" },
        })
      } catch (cpuError) {
        lastError = cpuError
      }
    }
  }
  throw lastError instanceof Error ? lastError : new Error("포즈 모델을 불러오지 못했습니다.")
}

export async function getPoseLandmarker(mode: "IMAGE" | "VIDEO") {
  if (!landmarkerPromise) {
    runningMode = mode
    landmarkerPromise = createLandmarker(mode).catch((error: unknown) => {
      landmarkerPromise = null
      runningMode = null
      throw error
    })
  }
  const landmarker = await landmarkerPromise
  if (runningMode !== mode) {
    await landmarker.setOptions({ runningMode: mode })
    runningMode = mode
  }
  return landmarker
}

export function nextVideoTimestamp() {
  const now = Math.round(performance.now())
  const timestamp = now <= lastTimestamp ? lastTimestamp + 1 : now
  lastTimestamp = timestamp
  return timestamp
}

export async function detectPoseVideo(
  source: HTMLVideoElement | HTMLCanvasElement,
): Promise<PoseFrame | null> {
  const landmarker = await getPoseLandmarker("VIDEO")
  if (!relaxedVideo) {
    await landmarker.setOptions({
      runningMode: "VIDEO",
      minPoseDetectionConfidence: 0.25,
      minPosePresenceConfidence: 0.25,
      minTrackingConfidence: 0.25,
    })
    relaxedVideo = true
  }
  const read = () => {
    try {
      return landmarker.detectForVideo(source, nextVideoTimestamp())
    } catch {
      return landmarker.detectForVideo(source, nextVideoTimestamp())
    }
  }
  const result = read()
  const landmarks = result.landmarks[0]
  const worldLandmarks = result.worldLandmarks[0]
  if (!landmarks) return null
  return { landmarks, worldLandmarks: worldLandmarks ?? [] }
}

export async function detectPoseImage(
  image: HTMLImageElement | HTMLCanvasElement,
): Promise<PoseFrame | null> {
  const landmarker = await getPoseLandmarker("IMAGE")
  const result = landmarker.detect(image)
  const landmarks = result.landmarks[0]
  const worldLandmarks = result.worldLandmarks[0]
  if (!landmarks) return null
  return { landmarks, worldLandmarks: worldLandmarks ?? [] }
}

export type CameraFacing = "user" | "environment"

export async function openCamera(video: HTMLVideoElement, facing: CameraFacing) {
  const attempts: MediaTrackConstraints[] = [
    {
      facingMode: { exact: facing },
      width: { ideal: 1280, max: 1920 },
      height: { ideal: 720, max: 1080 },
    },
    {
      facingMode: { ideal: facing },
      width: { ideal: 1280 },
      height: { ideal: 720 },
    },
    {
      facingMode: { ideal: facing },
      width: { ideal: 960 },
      height: { ideal: 720 },
    },
  ]
  let stream: MediaStream | null = null
  let lastError: unknown = null
  for (const videoConstraints of attempts) {
    try {
      stream = await navigator.mediaDevices.getUserMedia({ audio: false, video: videoConstraints })
      break
    } catch (error) {
      lastError = error
    }
  }
  if (!stream) throw lastError
  video.srcObject = stream
  video.playsInline = true
  video.muted = true
  await video.play()
  return stream
}

export function stopCamera(video: HTMLVideoElement) {
  const stream = video.srcObject
  if (stream instanceof MediaStream) {
    for (const track of stream.getTracks()) track.stop()
  }
  video.srcObject = null
}
