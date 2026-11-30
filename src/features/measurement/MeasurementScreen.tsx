import { useEffect, useRef, useState } from "react"
import { estimateLengths, type LengthEstimate } from "../../lib/bodyMeasurement.ts"
import { getBodyProfile, saveBodyProfile } from "../../lib/db.ts"
import {
  detectPoseImage,
  detectPoseVideo,
  openCamera,
  stopCamera,
  type CameraFacing,
} from "../../lib/pose.ts"
import { useAppStore } from "../../store/appStore.ts"
import type { BodyProfile, StoredMeasure } from "../../types.ts"

const JOINTS = [11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28]
const DETECT_INTERVAL_MS = 140
const CAPTURE_WINDOW_MS = 1200
const MIN_CAPTURE_SAMPLES = 3

type CaptureSample = {
  at: number
  estimate: LengthEstimate
}

function medianCm(values: Array<number | null>) {
  const present = values.filter((value): value is number => value !== null).sort((a, b) => a - b)
  if (present.length === 0) return null
  return present[Math.floor(present.length / 2)]
}

function pickConfidence(samples: CaptureSample[]) {
  return samples.some((sample) => sample.estimate.confidence === "high") ? "high" : "medium"
}

function aggregateEstimate(samples: CaptureSample[]) {
  if (samples.length < MIN_CAPTURE_SAMPLES) return null
  return {
    guide: "측정이 완료되었습니다.",
    confidence: pickConfidence(samples),
    shoulderCm: medianCm(samples.map((sample) => sample.estimate.shoulderCm)),
    armLengthCm: medianCm(samples.map((sample) => sample.estimate.armLengthCm)),
    inseamCm: medianCm(samples.map((sample) => sample.estimate.inseamCm)),
    rangeNotes: [],
  } satisfies LengthEstimate
}

function containRect(
  canvasWidth: number,
  canvasHeight: number,
  sourceWidth: number,
  sourceHeight: number,
) {
  const sourceAspect = sourceWidth / sourceHeight
  const canvasAspect = canvasWidth / canvasHeight
  if (sourceAspect > canvasAspect) {
    const drawHeight = canvasHeight
    const drawWidth = drawHeight * sourceAspect
    return { offsetX: (canvasWidth - drawWidth) / 2, offsetY: 0, drawWidth, drawHeight }
  }
  const drawWidth = canvasWidth
  const drawHeight = drawWidth / sourceAspect
  return { offsetX: 0, offsetY: (canvasHeight - drawHeight) / 2, drawWidth, drawHeight }
}

function drawScene(
  canvas: HTMLCanvasElement,
  source: CanvasImageSource,
  sourceWidth: number,
  sourceHeight: number,
  landmarks: { x: number; y: number }[] | null,
  mirrored: boolean,
) {
  const ctx = canvas.getContext("2d")
  if (!ctx || sourceWidth === 0 || sourceHeight === 0) return
  const bounds = canvas.getBoundingClientRect()
  const width = Math.max(1, Math.round(bounds.width))
  const height = Math.max(1, Math.round(bounds.height))
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width
    canvas.height = height
  }
  const { offsetX, offsetY, drawWidth, drawHeight } = containRect(
    canvas.width,
    canvas.height,
    sourceWidth,
    sourceHeight,
  )
  ctx.clearRect(0, 0, canvas.width, canvas.height)
  ctx.save()
  if (mirrored) {
    ctx.translate(offsetX + drawWidth, offsetY)
    ctx.scale(-1, 1)
    ctx.drawImage(source, 0, 0, drawWidth, drawHeight)
  } else {
    ctx.drawImage(source, offsetX, offsetY, drawWidth, drawHeight)
  }
  ctx.restore()
  if (!landmarks) return
  ctx.fillStyle = "#f2c14e"
  for (const index of JOINTS) {
    const point = landmarks[index]
    if (!point) continue
    const x = mirrored ? 1 - point.x : point.x
    ctx.beginPath()
    ctx.arc(offsetX + x * drawWidth, offsetY + point.y * drawHeight, 5, 0, Math.PI * 2)
    ctx.fill()
  }
}

function copySmall(source: CanvasImageSource, sourceWidth: number, sourceHeight: number, target: HTMLCanvasElement) {
  const width = 256
  const height = Math.max(1, Math.round((256 * sourceHeight) / sourceWidth))
  if (target.width !== width || target.height !== height) {
    target.width = width
    target.height = height
  }
  const ctx = target.getContext("2d")
  ctx?.drawImage(source, 0, 0, width, height)
}

async function storeEstimate(stored: BodyProfile, estimate: LengthEstimate) {
  const next = (current: StoredMeasure, estimatedCm: number | null): StoredMeasure =>
    estimatedCm === null ? current : { ...current, estimatedCm, confidence: estimate.confidence }
  const profile: BodyProfile = {
    ...stored,
    shoulder: next(stored.shoulder, estimate.shoulderCm),
    armLength: next(stored.armLength, estimate.armLengthCm),
    inseam: next(stored.inseam, estimate.inseamCm),
    updatedAt: new Date().toISOString(),
  }
  await saveBodyProfile(profile)
  return profile
}

export function MeasurementScreen() {
  const setScreen = useAppStore((state) => state.setScreen)
  const videoRef = useRef<HTMLVideoElement>(null)
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const sampleRef = useRef<HTMLCanvasElement | null>(null)
  const profileRef = useRef<BodyProfile | null>(null)
  const recentRef = useRef<CaptureSample[]>([])
  const photoModeRef = useRef(false)
  const doneRef = useRef(false)
  const facingRef = useRef<CameraFacing>("environment")
  const landmarksRef = useRef<{ x: number; y: number }[] | null>(null)
  const [ready, setReady] = useState(false)
  const [hasHeight, setHasHeight] = useState(false)
  const [guide, setGuide] = useState("키를 확인하는 중입니다.")
  const [cameraError, setCameraError] = useState<string | null>(null)
  const [facing, setFacing] = useState<CameraFacing>("environment")
  const [canCapture, setCanCapture] = useState(false)
  const [done, setDone] = useState(false)
  const [isSaving, setIsSaving] = useState(false)

  async function saveEstimate(estimate: LengthEstimate) {
    const stored = profileRef.current
    if (!stored || doneRef.current) return
    const hasValue =
      estimate.shoulderCm !== null || estimate.armLengthCm !== null || estimate.inseamCm !== null
    if (!hasValue) {
      setGuide("머리부터 발끝까지 화면 안에 서 주세요.")
      return
    }
    doneRef.current = true
    setIsSaving(true)
    try {
      profileRef.current = await storeEstimate(stored, estimate)
      setDone(true)
      setCanCapture(false)
      setGuide("측정이 완료되었습니다.")
    } catch {
      doneRef.current = false
      setGuide("측정을 저장하지 못했습니다. 다시 시도해 주세요.")
    } finally {
      setIsSaving(false)
    }
  }

  useEffect(() => {
    let cancelled = false
    getBodyProfile()
      .then((stored) => {
        if (cancelled) return
        profileRef.current = stored
        setHasHeight(Boolean(stored?.height.manualCm))
        setReady(true)
      })
      .catch(() => {
        if (cancelled) return
        setGuide("저장된 치수를 읽지 못했습니다.")
        setReady(true)
      })
    return () => {
      cancelled = true
    }
  }, [])

  useEffect(() => {
    const video = videoRef.current
    const canvas = canvasRef.current
    if (!ready || !video || !canvas || !hasHeight) return
    if (!sampleRef.current) sampleRef.current = document.createElement("canvas")

    let stopped = false
    let busy = false
    let lastDetect = 0

    const frame = (now: number) => {
      if (stopped) return
      if (!photoModeRef.current && video.readyState >= 2 && video.videoWidth > 0) {
        drawScene(
          canvas,
          video,
          video.videoWidth,
          video.videoHeight,
          landmarksRef.current,
          facingRef.current === "user",
        )
      }
      if (
        !photoModeRef.current &&
        !doneRef.current &&
        !busy &&
        video.readyState >= 2 &&
        video.videoWidth > 0 &&
        now - lastDetect >= DETECT_INTERVAL_MS
      ) {
        busy = true
        lastDetect = now
        const sample = sampleRef.current
        if (sample) {
          copySmall(video, video.videoWidth, video.videoHeight, sample)
          void detectPoseVideo(sample)
            .then((pose) => {
              if (stopped || doneRef.current || photoModeRef.current) return
              landmarksRef.current = pose?.landmarks ?? null
              const heightCm = profileRef.current?.height.manualCm
              const estimate =
                pose && heightCm
                  ? estimateLengths(pose.landmarks, pose.worldLandmarks, heightCm)
                  : null
              const hasValue =
                estimate !== null &&
                (estimate.shoulderCm !== null || estimate.armLengthCm !== null || estimate.inseamCm !== null)
              if (!hasValue || !estimate) {
                recentRef.current = []
                setCanCapture(false)
                setGuide(estimate?.guide ?? "머리부터 발끝까지 화면 안에 서 주세요.")
                return
              }
              recentRef.current = [...recentRef.current, { at: now, estimate }].filter(
                (sample) => now - sample.at <= CAPTURE_WINDOW_MS,
              )
              setCanCapture(recentRef.current.length >= MIN_CAPTURE_SAMPLES)
              setGuide("원하는 순간에 측정 버튼을 눌러 주세요.")
            })
            .catch(() => {
              if (!stopped) setCameraError("포즈 모델을 실행하지 못했습니다.")
            })
            .finally(() => {
              busy = false
            })
        } else {
          busy = false
        }
      }
      if (!stopped) requestAnimationFrame((time) => frame(time))
    }

    openCamera(video, facingRef.current)
      .then(() => {
        if (stopped) return
        recentRef.current = []
        setCanCapture(false)
        setGuide("머리부터 발끝까지 화면 안에 서 주세요.")
        requestAnimationFrame((time) => void frame(time))
      })
      .catch(() => {
        if (stopped) return
        setCameraError("카메라 권한이 없거나 이 주소에서는 카메라를 열 수 없습니다.")
        setGuide("사진으로 같은 측정을 진행할 수 있습니다.")
      })

    return () => {
      stopped = true
      stopCamera(video)
    }
  }, [hasHeight, ready])

  async function switchCamera() {
    const video = videoRef.current
    const canvas = canvasRef.current
    if (!video || done || isSaving) return
    const next: CameraFacing = facingRef.current === "environment" ? "user" : "environment"
    facingRef.current = next
    setFacing(next)
    recentRef.current = []
    setCanCapture(false)
    setGuide(next === "environment" ? "후면 카메라로 전신을 비춰 주세요." : "전면 카메라로 전신을 비춰 주세요.")
    stopCamera(video)
    try {
      await openCamera(video, next)
      setCameraError(null)
      if (canvas && video.videoWidth > 0) {
        drawScene(canvas, video, video.videoWidth, video.videoHeight, null, next === "user")
      }
    } catch {
      setCameraError("이 카메라로 전환하지 못했습니다.")
    }
  }

  async function handlePhoto(file: File) {
    const canvas = canvasRef.current
    const stored = profileRef.current
    if (!canvas || !stored?.height.manualCm || doneRef.current) return
    photoModeRef.current = true
    setCanCapture(false)
    setCameraError(null)
    const image = new Image()
    image.src = URL.createObjectURL(file)
    try {
      await image.decode()
      const pose = await detectPoseImage(image)
      drawScene(canvas, image, image.naturalWidth, image.naturalHeight, pose?.landmarks ?? null, false)
      if (!pose) {
        setGuide("전신이 화면에 들어오게 서 주세요.")
        photoModeRef.current = false
        return
      }
      const estimate = estimateLengths(pose.landmarks, pose.worldLandmarks, stored.height.manualCm)
      if (!estimate.confidence || (estimate.shoulderCm === null && estimate.armLengthCm === null && estimate.inseamCm === null)) {
        setGuide(estimate.guide)
        return
      }
      profileRef.current = await storeEstimate(stored, estimate)
      doneRef.current = true
      setDone(true)
      setGuide("측정이 완료되었습니다.")
    } catch {
      setGuide("사진을 읽지 못했습니다.")
    } finally {
      if (!doneRef.current) photoModeRef.current = false
      URL.revokeObjectURL(image.src)
    }
  }

  async function handleCapture() {
    if (done || isSaving) return
    const estimate = aggregateEstimate(recentRef.current)
    if (!estimate) {
      setGuide("전신이 안정적으로 보일 때 측정 버튼을 눌러 주세요.")
      return
    }
    setGuide("측정 결과를 저장하는 중입니다.")
    await saveEstimate(estimate)
  }

  return (
    <main className="measure">
      <video
        ref={videoRef}
        className="measure-video"
        playsInline
        muted
        autoPlay
      />
      <canvas ref={canvasRef} className="measure-canvas" />
      <div className="measure-ui">
        <div className="measure-actions">
          <button type="button" className="back light" onClick={() => setScreen("home")}>
            홈
          </button>
          {hasHeight && !done ? (
            <button type="button" className="back light" onClick={() => void switchCamera()}>
              {facing === "environment" ? "전면 카메라" : "후면 카메라"}
            </button>
          ) : null}
        </div>
        <p className="measure-guide" role="status">
          {!ready ? guide : hasHeight ? guide : "내 신체 정보에서 키를 저장한 뒤 다시 열어 주세요."}
        </p>
        {hasHeight && !done ? (
          <p className="measure-note">
            {facing === "environment"
              ? "폰을 앞에 두고, 머리부터 발끝까지 들어오면 원하는 순간에 측정하세요."
              : "전신이 다 안 보이면 후면 카메라로 바꾼 뒤 원하는 순간에 측정하세요."}
          </p>
        ) : null}
        {cameraError ? <p className="measure-note">{cameraError}</p> : null}
        {hasHeight && !done ? (
          <button type="button" className="primary" onClick={() => void handleCapture()} disabled={!canCapture || isSaving}>
            {isSaving ? "저장 중..." : "지금 측정"}
          </button>
        ) : null}
        {hasHeight && !done ? (
          <label className="photo-pick">
            사진으로 측정
            <input
              type="file"
              accept="image/*"
              onChange={(event) => {
                const file = event.target.files?.[0]
                if (file) void handlePhoto(file)
              }}
            />
          </label>
        ) : null}
        {!hasHeight && ready ? (
          <button type="button" className="primary" onClick={() => setScreen("body")}>
            내 신체 정보
          </button>
        ) : null}
        {done ? (
          <button type="button" className="primary" onClick={() => setScreen("home")}>
            확인
          </button>
        ) : null}
      </div>
    </main>
  )
}
