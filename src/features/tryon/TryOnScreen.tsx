import { useEffect, useRef, useState } from "react"
import { cutoutGarment } from "../../lib/cutoutGarment.ts"
import { BOOTSTRAP_HOLD_MS, runDecartBootstrap } from "../../lib/decartBootstrap.ts"
import { drawGarment } from "../../lib/drawGarment.ts"
import { getBodyProfile, listGarments } from "../../lib/db.ts"
import { fitGarment, type FitResult, type ZoneFit } from "../../lib/fit.ts"
import { buildGarmentTemplate, type GarmentTemplate } from "../../lib/garmentTemplate.ts"
import { copyLandmarks, poseDrift, POSE_DRIFT_THRESHOLD, type DriftPoint } from "../../lib/poseDrift.ts"
import { createPoseTrack } from "../../lib/poseSmooth.ts"
import { detectPoseImage, detectPoseVideo, openCamera, stopCamera, type CameraFacing } from "../../lib/pose.ts"
import { drawSessionWarp, type FitSession } from "../../lib/poseWarp.ts"
import { useAppStore } from "../../store/appStore.ts"
import type { BodyProfile, Garment, GarmentCategory } from "../../types.ts"
import { placeBodySurface, replaceWithClay } from "./bodySurface.ts"
import { BOTTOM_WIDTH_SCALE, placeGarment, TOP_WIDTH_SCALE } from "./placement.ts"

/** heavy 모델 + iPhone 16 Pro: 더 자주 읽어 손·팔 추적 지연을 줄인다. */
const DETECT_INTERVAL_MS = 90

type PosePoint = {
  x: number
  y: number
  z?: number
  visibility?: number
}

function containRect(canvasWidth: number, canvasHeight: number, sourceWidth: number, sourceHeight: number) {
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

type FitStatus = "no-pose" | "no-image" | "no-slot" | "placed"

const GUIDE: Record<FitStatus, string> = {
  "no-pose": "사람이 안 보입니다. 조금 떨어져 머리부터 발끝까지 나오게 서 주세요.",
  "no-image": "옷 사진을 불러오는 중입니다.",
  "no-slot": "어깨가 화면 안에 보이게 서 주세요.",
  placed: "착용 샷 픽셀이 움직임을 따라갑니다.",
}

function copySmall(source: CanvasImageSource, sourceWidth: number, sourceHeight: number, target: HTMLCanvasElement) {
  const width = 256
  const height = Math.max(1, Math.round((256 * sourceHeight) / sourceWidth))
  if (target.width !== width || target.height !== height) {
    target.width = width
    target.height = height
  }
  const ctx = target.getContext("2d", { willReadFrequently: true })
  if (!ctx) return
  ctx.drawImage(source, 0, 0, width, height)
  ctx.getImageData(0, 0, 1, 1)
}

type CameraView = {
  ctx: CanvasRenderingContext2D
  width: number
  height: number
  offsetX: number
  offsetY: number
  drawWidth: number
  drawHeight: number
  mirrored: boolean
}

function drawVideo(
  canvas: HTMLCanvasElement,
  source: CanvasImageSource,
  sourceWidth: number,
  sourceHeight: number,
  mirrored: boolean,
): CameraView | null {
  const ctx = canvas.getContext("2d")
  if (!ctx || sourceWidth === 0 || sourceHeight === 0) return null
  const bounds = canvas.getBoundingClientRect()
  const width = Math.max(1, Math.round(bounds.width))
  const height = Math.max(1, Math.round(bounds.height))
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width
    canvas.height = height
  }
  const { offsetX, offsetY, drawWidth, drawHeight } = containRect(width, height, sourceWidth, sourceHeight)
  ctx.clearRect(0, 0, width, height)
  ctx.save()
  if (mirrored) {
    ctx.translate(offsetX + drawWidth, offsetY)
    ctx.scale(-1, 1)
    ctx.drawImage(source, 0, 0, drawWidth, drawHeight)
  } else {
    ctx.drawImage(source, offsetX, offsetY, drawWidth, drawHeight)
  }
  ctx.restore()
  return { ctx, width, height, offsetX, offsetY, drawWidth, drawHeight, mirrored }
}

function drawFit(
  view: CameraView,
  landmarks: PosePoint[] | null,
  world: PosePoint[] | null,
  garment: Garment | null,
  template: GarmentTemplate | null,
  session: FitSession | null,
  scale: {
    widthScale: number
    lengthScale: number
    waistRatio: number
    lengthCm: number | null
    shoulderCm: number | null
  },
): FitStatus {
  if (!landmarks) return "no-pose"
  const { ctx, width, height, offsetX, offsetY, drawWidth, drawHeight, mirrored } = view
  const toScreen = (point: PosePoint) => ({
    x: offsetX + (mirrored ? 1 - point.x : point.x) * drawWidth,
    y: offsetY + point.y * drawHeight,
  })
  if (!garment) return "no-image"
  const baseScale = garment.category === "bottom" ? BOTTOM_WIDTH_SCALE : TOP_WIDTH_SCALE
  // 세션이 있으면 카메라로 움직임만 읽고, Decart 착용 샷 픽셀을 워프한다(3D world 복원 포함).
  if (session) {
    const ok = drawSessionWarp(
      ctx,
      session,
      landmarks,
      world ?? landmarks,
      toScreen,
      scale.widthScale * baseScale,
    )
    return ok ? "placed" : "no-slot"
  }
  if (!template || template.front.width === 0) return "no-image"
  const surface = placeBodySurface(landmarks, garment.category, toScreen, width, height)
  if (!surface) return "no-slot"
  const slot = placeGarment(landmarks, garment.category, toScreen, width, height)
  if (!slot) return "no-slot"
  replaceWithClay(ctx, surface)
  const front = template.front
  drawGarment(ctx, {
    image: front.source,
    imageWidth: front.width,
    imageHeight: front.height,
    category: garment.category,
    topLeft: surface.topLeft,
    topRight: surface.topRight,
    bottomLeft: surface.bottomLeft,
    bottomRight: surface.bottomRight,
    widthScale: scale.widthScale * baseScale,
    lengthScale: scale.lengthScale,
    waistRatio: garment.category === "bottom" ? 1 : scale.waistRatio,
    lengthCm: scale.lengthCm,
    shoulderCm: scale.shoulderCm,
    shoulderSpan: surface.shoulderSpan,
    leftSleeve: slot.leftSleeve,
    rightSleeve: slot.rightSleeve,
    leftLeg: slot.leftLeg,
    rightLeg: slot.rightLeg,
    plainCss: template.plainCss,
    depthRatio: template.depthRatio,
    yaw: surface.yaw,
  })
  return "placed"
}

const ZONE_NAMES: Record<keyof Omit<FitResult, "widthScale" | "lengthScale" | "waistRatio">, string> = {
  chest: "가슴",
  shoulder: "어깨",
  waist: "허리",
  hip: "엉덩이",
  length: "총기장",
  sleeve: "소매",
  inseam: "다리 안쪽",
}

function zonesFor(category: GarmentCategory, fit: FitResult): Array<[string, ZoneFit]> {
  const keys: Array<keyof typeof ZONE_NAMES> =
    category === "bottom"
      ? ["waist", "hip", "length", "inseam"]
      : category === "dress"
        ? ["chest", "shoulder", "waist", "hip", "length"]
        : ["chest", "shoulder", "waist", "length", "sleeve"]
  return keys.map((key) => [ZONE_NAMES[key], fit[key]])
}

function badgeText(name: string, zone: ZoneFit) {
  if (zone.label === "판정 불가" || zone.deltaCm === null) return `${name} 판정 불가`
  const rounded = Math.round(zone.deltaCm)
  const sign = rounded > 0 ? "+" : ""
  const prefix = zone.estimated ? "추정 " : ""
  return `${prefix}${name} ${zone.label} (${sign}${rounded}cm)`
}

export function TryOnScreen() {
  const setScreen = useAppStore((state) => state.setScreen)
  const videoRef = useRef<HTMLVideoElement>(null)
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const sampleRef = useRef<HTMLCanvasElement | null>(null)
  const poseTrackRef = useRef(createPoseTrack())
  const garmentRef = useRef<Garment | null>(null)
  const templateRef = useRef<GarmentTemplate | null>(null)
  const scaleRef = useRef({ widthScale: 1, lengthScale: 1, waistRatio: 1, lengthCm: null as number | null, shoulderCm: null as number | null })
  const facingRef = useRef<CameraFacing>("environment")
  const photoModeRef = useRef(false)
  const guideStatusRef = useRef<FitStatus | null>(null)
  const [photoMode, setPhotoMode] = useState(false)
  const [garments, setGarments] = useState<Garment[]>([])
  const [garmentId, setGarmentId] = useState<string | null>(null)
  const [sizeId, setSizeId] = useState<string | null>(null)
  const [facing, setFacing] = useState<CameraFacing>("environment")
  const [profile, setProfile] = useState<BodyProfile | null>(null)
  const [guide, setGuide] = useState("옷을 불러오는 중입니다.")
  const [cameraError, setCameraError] = useState<string | null>(null)
  const [ready, setReady] = useState(false)
  const [aiBusy, setAiBusy] = useState(false)
  const [aiNote, setAiNote] = useState<string | null>(null)
  const [holdSeconds, setHoldSeconds] = useState<number | null>(null)
  const fitSessionRef = useRef<FitSession | null>(null)
  const basePoseRef = useRef<DriftPoint[] | null>(null)
  const bootstrapBusyRef = useRef(false)
  const bootstrapAbortRef = useRef<AbortController | null>(null)
  const autoBootstrappedRef = useRef(false)
  const lastDriftCallRef = useRef(0)
  const runBootstrapRef = useRef<(reason: "start" | "drift") => Promise<void>>(async () => undefined)

  const selected = garments.find((item) => item.id === garmentId) ?? null

  useEffect(() => {
    garmentRef.current = selected
  }, [selected])

  useEffect(() => {
    let cancelled = false
    let url: string | null = null
    if (!selected) {
      templateRef.current = null
      fitSessionRef.current = null
      basePoseRef.current = null
      autoBootstrappedRef.current = false
      setAiNote(null)
      return
    }
    fitSessionRef.current = null
    basePoseRef.current = null
    autoBootstrappedRef.current = false
    setAiNote(null)
    url = URL.createObjectURL(selected.frontImage)
    void cutoutGarment(selected.frontImage)
      .then((cutout) => {
        if (!cancelled) templateRef.current = buildGarmentTemplate(cutout)
      })
      .catch(() => {
        if (cancelled) return
        const image = new Image()
        image.onload = () => {
          if (!cancelled) {
            templateRef.current = buildGarmentTemplate({
              source: image,
              width: image.naturalWidth,
              height: image.naturalHeight,
            })
          }
        }
        if (url) image.src = url
      })
    setSizeId(selected.sizes[0]?.id ?? null)
    return () => {
      cancelled = true
      templateRef.current = null
      if (url) URL.revokeObjectURL(url)
    }
  }, [selected])

  useEffect(() => {
    let cancelled = false
    Promise.all([getBodyProfile(), listGarments()])
      .then(([profile, stored]) => {
        if (cancelled) return
        if (!profile?.height.manualCm) {
          setGuide("내 신체 정보에서 키를 저장해 주세요.")
          setReady(true)
          return
        }
        if (stored.length === 0) {
          setGuide("옷을 한 벌 등록해 주세요.")
          setReady(true)
          return
        }
        setProfile(profile)
        setGarments(stored)
        setGarmentId(stored[0]?.id ?? null)
        setGuide("카메라 준비 중입니다.")
        setReady(true)
      })
      .catch(() => {
        if (!cancelled) {
          setGuide("옷 또는 신체 정보를 읽지 못했습니다.")
          setReady(true)
        }
      })
    return () => {
      cancelled = true
    }
  }, [])

  useEffect(() => {
    const video = videoRef.current
    const canvas = canvasRef.current
    if (!ready || !video || !canvas || garments.length === 0) return
    if (!sampleRef.current) sampleRef.current = document.createElement("canvas")

    const track = poseTrackRef.current
    track.reset()
    let stopped = false
    let busy = false
    let lastDetect = 0

    const frame = (now: number) => {
      if (stopped) return
      if (!photoModeRef.current && video.readyState >= 2 && video.videoWidth > 0) {
        const mirrored = facingRef.current === "user"
        const view = drawVideo(canvas, video, video.videoWidth, video.videoHeight, mirrored)
        if (
          view &&
          !busy &&
          now - lastDetect >= DETECT_INTERVAL_MS
        ) {
          busy = true
          lastDetect = now
          const sample = sampleRef.current
          if (sample) {
            if (mirrored) copySmall(video, video.videoWidth, video.videoHeight, sample)
            else copySmall(canvas, canvas.width, canvas.height, sample)
            void detectPoseVideo(sample)
              .then(async (pose) => {
                if (pose || stopped || photoModeRef.current) return pose
                try {
                  return await detectPoseVideo(video)
                } catch {
                  return null
                }
              })
              .then((pose) => {
                if (stopped || photoModeRef.current) return
                track.push(
                  performance.now(),
                  pose?.landmarks ?? null,
                  pose?.worldLandmarks ?? null,
                )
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
        if (view) {
          const sampled = track.sample(now)
          const landmarks = sampled?.landmarks ?? null
          const world = sampled?.world ?? null
          const session = fitSessionRef.current
          const sessionActive = Boolean(session && basePoseRef.current)
          const status = drawFit(
            view,
            landmarks,
            world,
            garmentRef.current,
            templateRef.current,
            session,
            scaleRef.current,
          )
          if (!bootstrapBusyRef.current && !photoModeRef.current) {
            if (!autoBootstrappedRef.current && landmarks && garmentRef.current && templateRef.current) {
              autoBootstrappedRef.current = true
              void runBootstrapRef.current("start")
            } else if (
              sessionActive &&
              landmarks &&
              poseDrift(basePoseRef.current, landmarks) > POSE_DRIFT_THRESHOLD &&
              now - lastDriftCallRef.current > 8000
            ) {
              lastDriftCallRef.current = now
              setAiNote("움직임이 커서 착용을 다시 맞춥니다. 약 5초 동안 가만히 서 주세요.")
              setGuide("움직임이 큽니다. 다시 맞추는 동안 가만히 서 주세요.")
              void runBootstrapRef.current("drift")
            }
          }
          if (!bootstrapBusyRef.current && status !== guideStatusRef.current) {
            guideStatusRef.current = status
            setGuide(GUIDE[status])
          }
        }
      }
      if (!stopped) requestAnimationFrame((time) => frame(time))
    }

    openCamera(video, facingRef.current)
      .then(() => {
        if (stopped) return
        requestAnimationFrame((time) => frame(time))
      })
      .catch(() => {
        if (stopped) return
        setCameraError("카메라 권한이 없거나 이 주소에서는 카메라를 열 수 없습니다.")
        setGuide("사진으로 보기를 사용할 수 있습니다.")
      })

    return () => {
      stopped = true
      track.reset()
      bootstrapAbortRef.current?.abort()
      stopCamera(video)
    }
  }, [ready, garments.length])

  async function switchCamera() {
    const video = videoRef.current
    if (!video) return
    const next: CameraFacing = facingRef.current === "environment" ? "user" : "environment"
    facingRef.current = next
    setFacing(next)
    poseTrackRef.current.reset()
    fitSessionRef.current = null
    basePoseRef.current = null
    autoBootstrappedRef.current = false
    stopCamera(video)
    try {
      await openCamera(video, next)
      setCameraError(null)
      photoModeRef.current = false
      setPhotoMode(false)
    } catch {
      setCameraError("이 카메라로 전환하지 못했습니다.")
    }
  }

  async function handlePhoto(file: File) {
    const canvas = canvasRef.current
    const garment = garmentRef.current
    const template = templateRef.current
    if (!canvas || !garment || !template) return
    photoModeRef.current = true
    setPhotoMode(true)
    poseTrackRef.current.reset()
    const image = new Image()
    image.src = URL.createObjectURL(file)
    try {
      await image.decode()
      const pose = await detectPoseImage(image)
      const landmarks = pose?.landmarks ?? null
      const world = pose?.worldLandmarks ?? null
      const view = drawVideo(canvas, image, image.naturalWidth, image.naturalHeight, false)
      const status = view
        ? drawFit(view, landmarks, world, garment, template, null, scaleRef.current)
        : "no-pose"
      guideStatusRef.current = status
      setGuide(status === "placed" ? "사진에서도 같은 기준점으로 옷을 붙였습니다." : GUIDE[status])
    } catch {
      setGuide("사진을 읽지 못했습니다.")
    } finally {
      URL.revokeObjectURL(image.src)
    }
  }

  const sizes = selected?.sizes ?? []
  const selectedSize = sizes.find((size) => size.id === sizeId) ?? null
  const fit = profile && selected && selectedSize ? fitGarment(profile, selected.category, selectedSize) : null
  scaleRef.current = {
    widthScale: fit?.widthScale ?? 1,
    lengthScale: fit?.lengthScale ?? 1,
    waistRatio: fit?.waistRatio ?? 1,
    lengthCm: selectedSize?.lengthCm ?? null,
    shoulderCm: selectedSize?.shoulderCm ?? null,
  }
  const badges = fit && selected ? zonesFor(selected.category, fit) : []

  async function bootstrapSession(reason: "start" | "drift") {
    const video = videoRef.current
    const garment = garmentRef.current
    if (bootstrapBusyRef.current || photoModeRef.current) return
    if (!video || video.readyState < 2 || !garment) {
      setAiNote("카메라가 준비된 뒤 다시 눌러 주세요.")
      return
    }
    const captureVideo = video as HTMLVideoElement & {
      captureStream?: () => MediaStream
      mozCaptureStream?: () => MediaStream
    }
    const rawStream =
      typeof captureVideo.captureStream === "function"
        ? captureVideo.captureStream()
        : typeof captureVideo.mozCaptureStream === "function"
          ? captureVideo.mozCaptureStream()
          : null
    // 원본 카메라 트랙을 끄지 않도록 복제본만 Decart로 보낸다.
    const stream = rawStream
      ? new MediaStream(rawStream.getVideoTracks().map((track: MediaStreamTrack) => track.clone()))
      : null
    if (!stream || stream.getVideoTracks().length === 0) {
      setAiNote("이 브라우저에서는 카메라 스트림을 Decart로 보내지 못합니다.")
      return
    }
    const requestedId = garment.id
    bootstrapBusyRef.current = true
    setAiBusy(true)
    const holdMessage =
      reason === "drift"
        ? "움직임이 커서 다시 맞춥니다. 약 5초 동안 가만히 서 주세요."
        : "착용 샷을 만드는 중입니다. 약 5초 동안 가만히 서 주세요."
    setAiNote(holdMessage)
    setGuide(holdMessage)
    const startedAt = performance.now()
    setHoldSeconds(Math.ceil(BOOTSTRAP_HOLD_MS / 1000))
    const tick = window.setInterval(() => {
      const left = Math.max(0, Math.ceil((BOOTSTRAP_HOLD_MS - (performance.now() - startedAt)) / 1000))
      setHoldSeconds(left)
    }, 250)
    bootstrapAbortRef.current?.abort()
    const abort = new AbortController()
    bootstrapAbortRef.current = abort
    try {
      const result = await runDecartBootstrap({
        cameraStream: stream,
        garmentBlob: garment.frontImage,
        category: garment.category,
        signal: abort.signal,
      })
      if (garmentRef.current?.id !== requestedId) return
      const pose = await detectPoseImage(await loadImage(result.imageDataUrl)).catch(() => null)
      const live = poseTrackRef.current.sample(performance.now())
      const base = pose?.landmarks ?? live?.landmarks
      const baseWorld = pose?.worldLandmarks ?? live?.world ?? base
      if (!base || base.length < 29) {
        setAiNote("착용 샷에서 자세를 읽지 못했습니다. 가만히 선 채로 다시 맞춰 주세요.")
        return
      }
      const image = await loadImage(result.imageDataUrl)
      basePoseRef.current = copyLandmarks(base)
      fitSessionRef.current = {
        image,
        width: image.naturalWidth || result.width,
        height: image.naturalHeight || result.height,
        base: copyLandmarks(base),
        baseWorld: copyLandmarks(baseWorld ?? base),
        category: garment.category,
      }
      setAiNote("3D 포즈로 착용 샷 픽셀이 따라갑니다. 크게 움직이면 다시 맞춥니다.")
      setGuide(GUIDE.placed)
      guideStatusRef.current = "placed"
    } catch (error) {
      const message = error instanceof Error ? error.message : "착용 샷을 만들지 못했습니다."
      if (message !== "cancelled") setAiNote(message)
    } finally {
      window.clearInterval(tick)
      setHoldSeconds(null)
      bootstrapBusyRef.current = false
      setAiBusy(false)
      for (const track of stream.getTracks()) track.stop()
    }
  }
  runBootstrapRef.current = bootstrapSession

  /** Decart 없이 워프만 검증: 현재 카메라 프레임을 입은 데이터처럼 고정한 뒤 움직임만 반영한다. */
  async function bootstrapMotionTest() {
    const video = videoRef.current
    const garment = garmentRef.current
    if (!video || video.readyState < 2 || !garment || bootstrapBusyRef.current) return
    bootstrapBusyRef.current = true
    setAiBusy(true)
    setAiNote("움직임 테스트용으로 현재 화면을 고정합니다. 잠시 가만히 서 주세요.")
    try {
      const canvas = document.createElement("canvas")
      canvas.width = video.videoWidth
      canvas.height = video.videoHeight
      const ctx = canvas.getContext("2d")
      if (!ctx) throw new Error("canvas")
      ctx.drawImage(video, 0, 0)
      const dataUrl = canvas.toDataURL("image/jpeg", 0.92)
      const image = await loadImage(dataUrl)
      const pose = await detectPoseImage(image).catch(() => null)
      const live = poseTrackRef.current.sample(performance.now())
      const base = pose?.landmarks ?? live?.landmarks
      const baseWorld = pose?.worldLandmarks ?? live?.world ?? base
      if (!base || base.length < 29) {
        setAiNote("자세를 읽지 못했습니다. 전신이 나오게 선 뒤 다시 눌러 주세요.")
        return
      }
      basePoseRef.current = copyLandmarks(base)
      fitSessionRef.current = {
        image,
        width: image.naturalWidth || canvas.width,
        height: image.naturalHeight || canvas.height,
        base: copyLandmarks(base),
        baseWorld: copyLandmarks(baseWorld ?? base),
        category: garment.category,
      }
      autoBootstrappedRef.current = true
      setAiNote("움직임 테스트(3D heavy): 카메라 포즈만으로 고정 화면 픽셀이 움직입니다. Decart는 쓰지 않았습니다.")
      setGuide(GUIDE.placed)
      guideStatusRef.current = "placed"
    } catch {
      setAiNote("움직임 테스트를 시작하지 못했습니다.")
    } finally {
      bootstrapBusyRef.current = false
      setAiBusy(false)
    }
  }

  function loadImage(src: string) {
    const image = new Image()
    if (src.startsWith("http")) image.crossOrigin = "anonymous"
    image.src = src
    return image.decode().then(() => image)
  }

  return (
    <main className="measure">
      <video ref={videoRef} className="measure-video" playsInline muted autoPlay />
      <canvas ref={canvasRef} className="measure-canvas" />
      <div className="measure-ui">
        <p className="measure-note" role="note">
          이 웹 입어보기는 레거시입니다. 모션·착용 본체는 ios/FittingRoom(ARKit)이며 Mac+Xcode로 iPhone에 설치해야 합니다.
        </p>
        <div className="measure-actions">
          <button type="button" className="back light" onClick={() => setScreen("home")}>
            홈
          </button>
          {garments.length > 0 ? (
            <button type="button" className="back light" onClick={() => void switchCamera()}>
              {facing === "environment" ? "전면 카메라" : "후면 카메라"}
            </button>
          ) : null}
        </div>
        <p className="measure-guide" role="status">
          {guide}
        </p>
        {aiBusy ? (
          <p className="measure-hold" role="alert">
            {holdSeconds !== null ? `가만히 서 주세요 · ${holdSeconds}초` : "가만히 서 주세요"}
          </p>
        ) : null}
        {aiNote ? <p className="measure-note">{aiNote}</p> : null}
        {cameraError ? <p className="measure-note">{cameraError}</p> : null}
        {garments.length > 0 ? (
          <label className="field tryon-field">
            <span>옷</span>
            <select
              value={garmentId ?? ""}
              onChange={(event) => {
                photoModeRef.current = false
                setPhotoMode(false)
                setGarmentId(event.target.value)
              }}
            >
              {garments.map((item) => (
                <option key={item.id} value={item.id}>
                  {item.name}
                </option>
              ))}
            </select>
          </label>
        ) : null}
        {sizes.length > 0 ? (
          <div className="size-chips" role="listbox" aria-label="사이즈">
            {sizes.map((size) => (
              <button
                key={size.id}
                type="button"
                className={size.id === sizeId ? "size-chip selected" : "size-chip"}
                onClick={() => setSizeId(size.id)}
              >
                {size.label}
              </button>
            ))}
          </div>
        ) : null}
        {badges.length > 0 ? (
          <ul className="fit-badges">
            {badges.map(([name, zone]) => (
              <li key={name}>{badgeText(name, zone)}</li>
            ))}
          </ul>
        ) : null}
        {garments.length > 0 && !photoMode ? (
          <>
            <button type="button" className="primary" disabled={aiBusy} onClick={() => void bootstrapSession("start")}>
              {aiBusy ? "가만히 서 주세요" : "Decart 착용 샷 맞추기"}
            </button>
            <button type="button" className="back light" disabled={aiBusy} onClick={() => void bootstrapMotionTest()}>
              움직임만 테스트 (Decart 없이)
            </button>
          </>
        ) : null}
        {photoMode ? (
          <button
            type="button"
            className="primary"
            onClick={() => {
              photoModeRef.current = false
              setPhotoMode(false)
              guideStatusRef.current = null
              setGuide("카메라 준비 중입니다.")
            }}
          >
            카메라로 보기
          </button>
        ) : null}
        {garments.length > 0 ? (
          <label className="photo-pick">
            사진으로 보기
            <input
              type="file"
              accept="image/*"
              onChange={(event) => {
                const file = event.target.files?.[0]
                event.target.value = ""
                if (file) void handlePhoto(file)
              }}
            />
          </label>
        ) : null}
      </div>
    </main>
  )
}
