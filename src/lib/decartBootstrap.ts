import { createDecartClient, models } from "@decartai/sdk"
import type { GarmentCategory } from "../types.ts"

export const BOOTSTRAP_HOLD_MS = 4800

export type BootstrapResult = {
  imageDataUrl: string
  width: number
  height: number
}

/**
 * Decart Lucy VTON을 약 4–5초만 붙인 뒤 입은 프레임 한 장을 캡처하고 끊는다.
 * 호출하는 동안 사용자는 가만히 있어야 한다.
 */
export async function runDecartBootstrap(options: {
  cameraStream: MediaStream
  garmentBlob: Blob
  category: GarmentCategory
  signal?: AbortSignal
}): Promise<BootstrapResult> {
  const client = createDecartClient({
    apiKeyProvider: async () => {
      const response = await fetch("/api/decart/token", { method: "POST" })
      const payload = (await response.json()) as { apiKey?: string; error?: string }
      if (!response.ok || !payload.apiKey) {
        throw new Error(payload.error ?? "Decart 토큰을 받지 못했습니다.")
      }
      return payload.apiKey
    },
  })

  let remoteStream: MediaStream | null = null
  const remoteVideo = document.createElement("video")
  remoteVideo.playsInline = true
  remoteVideo.muted = true
  remoteVideo.autoplay = true

  const realtime = await client.realtime.connect(options.cameraStream, {
    model: models.realtime("lucy-vton-latest"),
    mirror: false,
    initialState: {
      prompt: { text: promptFor(options.category), enhance: false },
      image: options.garmentBlob,
    },
    onRemoteStream: (stream) => {
      remoteStream = stream
      remoteVideo.srcObject = stream
      void remoteVideo.play().catch(() => undefined)
    },
  })

  try {
    if (options.signal?.aborted) throw new Error("cancelled")
    await realtime.set({
      prompt: promptFor(options.category),
      image: options.garmentBlob,
      enhance: false,
    })
    await wait(BOOTSTRAP_HOLD_MS, options.signal)
    if (!remoteStream || remoteVideo.readyState < 2) {
      await wait(800, options.signal)
    }
    if (remoteVideo.videoWidth < 2 || remoteVideo.videoHeight < 2) {
      throw new Error("Decart 영상을 받지 못했습니다. 가만히 선 채로 다시 시도해 주세요.")
    }
    const canvas = document.createElement("canvas")
    canvas.width = remoteVideo.videoWidth
    canvas.height = remoteVideo.videoHeight
    const ctx = canvas.getContext("2d")
    if (!ctx) throw new Error("canvas")
    ctx.drawImage(remoteVideo, 0, 0)
    return {
      imageDataUrl: canvas.toDataURL("image/jpeg", 0.9),
      width: canvas.width,
      height: canvas.height,
    }
  } finally {
    try {
      realtime.disconnect()
    } catch {
      // ignore
    }
    remoteVideo.srcObject = null
  }
}

function promptFor(category: GarmentCategory) {
  if (category === "bottom") {
    return "Substitute the current bottoms with this garment from the reference image. Keep the person's pose, body shape, and face unchanged."
  }
  if (category === "dress") {
    return "Substitute the current outfit with this dress from the reference image. Keep the person's pose, body shape, and face unchanged."
  }
  if (category === "outer") {
    return "Substitute the current top with this outerwear from the reference image. Keep the person's pose, body shape, and face unchanged."
  }
  return "Substitute the current top with this garment from the reference image. Keep the person's pose, body shape, and face unchanged."
}

function wait(ms: number, signal?: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    if (signal?.aborted) {
      reject(new Error("cancelled"))
      return
    }
    const timer = window.setTimeout(() => {
      signal?.removeEventListener("abort", onAbort)
      resolve()
    }, ms)
    const onAbort = () => {
      window.clearTimeout(timer)
      reject(new Error("cancelled"))
    }
    signal?.addEventListener("abort", onAbort, { once: true })
  })
}
