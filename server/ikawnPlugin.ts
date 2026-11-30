import { randomUUID } from "node:crypto"
import type { IncomingMessage, ServerResponse } from "node:http"
import type { Plugin } from "vite"

const TRYON_URL = "https://platform.ikawn.com/v1/images/try-on"
const MAX_IMAGE_BYTES = 1_400_000

type Job = {
  id?: string
  status?: string
  error?: string | { message?: string; code?: string }
}

export function ikawnApi(apiKey: string | undefined): Plugin {
  return {
    name: "fitting-room-ikawn",
    configureServer(server) {
      server.middlewares.use("/api/ikawn/status", (_req, res) => {
        const configured = Boolean(apiKey?.trim())
        sendJson(res, 200, {
          configured,
          message: configured
            ? "iKawn 키가 서버에 있습니다. 사이즈 판정 후 사진 한 장을 받을 수 있습니다."
            : "IKAWN_API_KEY가 없습니다. platform.ikawn.com에서 키를 만들어 PC의 .env에 넣고 npm run dev를 다시 시작하세요.",
        })
      })
      server.middlewares.use("/api/ikawn/wear", (req, res) => {
        void wear(req, res, apiKey?.trim() ?? "")
      })
    },
  }
}

async function wear(req: IncomingMessage, res: ServerResponse, apiKey: string) {
  if (req.method !== "POST") {
    sendJson(res, 405, { error: "POST만 받을 수 있습니다." })
    return
  }
  if (!apiKey) {
    sendJson(res, 503, {
      error: "IKAWN_API_KEY가 없습니다. PC의 .env에 키를 넣은 뒤 npm run dev를 다시 시작하세요. 키는 서버에만 둡니다.",
    })
    return
  }
  try {
    const raw = await readBody(req, 8_000_000)
    const payload = JSON.parse(raw) as {
      personJpegBase64?: string
      garmentJpegBase64?: string
      prompt?: string
    }
    const person = rawBase64(payload.personJpegBase64)
    const garment = rawBase64(payload.garmentJpegBase64)
    if (!person || !garment) {
      sendJson(res, 400, { error: "서 있는 사진과 옷 사진이 필요합니다." })
      return
    }
    if (decodedSize(person) > MAX_IMAGE_BYTES || decodedSize(garment) > MAX_IMAGE_BYTES) {
      sendJson(res, 413, { error: "사진이 너무 큽니다. 1.4MB 이하로 줄여 다시 보내 주세요." })
      return
    }
    const prompt = (payload.prompt ?? "")
      .replace(/[^\x20-\x7E]/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 500)
    const image = await runPhotoTryOn(apiKey, person, garment, prompt)
    res.statusCode = 200
    res.setHeader("Content-Type", "image/jpeg")
    res.end(image)
  } catch (error) {
    const message = error instanceof Error ? error.message : "iKawn 착용 사진을 만들지 못했습니다."
    sendJson(res, 502, { error: message })
  }
}

async function runPhotoTryOn(apiKey: string, person: string, garment: string, prompt: string) {
  const headers = { Authorization: `Bearer ${apiKey}` }
  const created = await fetch(TRYON_URL, {
    method: "POST",
    headers: {
      ...headers,
      "Content-Type": "application/json",
      "Idempotency-Key": randomUUID(),
    },
    body: JSON.stringify({
      person_image: person,
      product_image: garment,
      category: "clothing",
      prompt,
      resolution: "720p",
    }),
  })
  if (!created.ok) throw new Error(await errorText(created))
  let job = (await created.json()) as Job
  const deadline = Date.now() + 130_000
  while (job.status !== "succeeded" && job.status !== "completed" && job.status !== "failed") {
    if (!job.id) throw new Error("iKawn 작업 번호가 없습니다.")
    if (Date.now() > deadline) throw new Error("iKawn 응답이 너무 오래 걸렸습니다. 다시 시도해 주세요.")
    await delay(1500)
    const status = await fetch(`${TRYON_URL}/${job.id}`, { headers })
    if (!status.ok) throw new Error(await errorText(status))
    job = (await status.json()) as Job
  }
  if ((job.status !== "succeeded" && job.status !== "completed") || !job.id) {
    throw new Error(jobMessage(job.error) || "iKawn이 입은 사진을 만들지 못했습니다.")
  }
  const image = await fetch(`${TRYON_URL}/${job.id}/image`, { headers })
  if (!image.ok) throw new Error(await errorText(image))
  return Buffer.from(await image.arrayBuffer())
}

function rawBase64(value: string | undefined) {
  if (!value) return ""
  const trimmed = value.trim()
  const comma = trimmed.indexOf(",")
  const body = trimmed.startsWith("data:") && comma >= 0 ? trimmed.slice(comma + 1) : trimmed
  return body.replace(/\s/g, "")
}

function decodedSize(base64: string) {
  return Math.floor((base64.length * 3) / 4)
}

async function errorText(response: Response) {
  const text = await response.text()
  try {
    const body = JSON.parse(text) as { error?: Job["error"] | string; message?: string }
    return jobMessage(body.error) || body.message || koreanStatus(response.status)
  } catch {
    return text.slice(0, 240) || koreanStatus(response.status)
  }
}

function jobMessage(error: Job["error"] | string | undefined) {
  if (!error) return ""
  if (typeof error === "string") return error
  return error.message ?? error.code ?? ""
}

function koreanStatus(status: number) {
  if (status === 401) return "iKawn API 키가 올바르지 않습니다."
  if (status === 402) return "iKawn 크레딧이 없습니다. 대시보드에서 초를 충전해 주세요."
  if (status === 429) return "iKawn이 바쁩니다. 잠시 뒤 다시 눌러 주세요."
  return "iKawn 착용 사진을 만들지 못했습니다."
}

function sendJson(res: ServerResponse, status: number, body: Record<string, unknown>) {
  res.statusCode = status
  res.setHeader("Content-Type", "application/json; charset=utf-8")
  res.end(JSON.stringify(body))
}

function readBody(req: IncomingMessage, maxChars: number) {
  return new Promise<string>((resolve, reject) => {
    const chunks: Buffer[] = []
    let size = 0
    req.on("data", (chunk: Buffer) => {
      size += chunk.length
      if (size > maxChars) {
        reject(new Error("사진이 너무 큽니다."))
        req.destroy()
        return
      }
      chunks.push(chunk)
    })
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")))
    req.on("error", reject)
  })
}

function delay(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms))
}
