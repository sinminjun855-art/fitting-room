import type { IncomingMessage, ServerResponse } from "node:http"
import { createDecartClient, models } from "@decartai/sdk"
import type { Plugin } from "vite"

/** 영구 키는 서버에만 둔다. 폰에는 짧은 client token만 내려보낸다. */
export function decartApi(apiKey: string | undefined): Plugin {
  return {
    name: "fitting-room-decart",
    configureServer(server) {
      server.middlewares.use("/api/decart/token", (req, res) => {
        void handleToken(req, res, apiKey?.trim() ?? "")
      })
      server.middlewares.use("/api/decart/wear", (req, res) => {
        void handleWear(req, res, apiKey?.trim() ?? "")
      })
    },
  }
}

async function handleToken(req: IncomingMessage, res: ServerResponse, apiKey: string) {
  if (req.method !== "POST") {
    send(res, 405, { error: "POST만 받을 수 있습니다." })
    return
  }
  if (!apiKey) {
    send(res, 503, {
      error: "Decart API 키가 없습니다. 개발 PC의 .env에 DECART_API_KEY를 넣고 서버를 다시 시작해 주세요.",
    })
    return
  }
  try {
    const client = createDecartClient({ apiKey })
    const token = await client.tokens.create({
      expiresIn: 120,
      allowedModels: ["lucy-vton-latest", "lucy-vton-3.6"],
      constraints: { realtime: { maxSessionDuration: 12 } },
    })
    send(res, 200, { apiKey: token.apiKey, expiresAt: token.expiresAt })
  } catch (error) {
    const message = error instanceof Error ? error.message : "Decart 토큰을 만들지 못했습니다."
    send(res, 502, { error: message })
  }
}

function send(res: ServerResponse, status: number, body: Record<string, unknown>) {
  res.statusCode = status
  res.setHeader("Content-Type", "application/json; charset=utf-8")
  res.end(JSON.stringify(body))
}

async function handleWear(req: IncomingMessage, res: ServerResponse, apiKey: string) {
  if (req.method !== "POST") {
    send(res, 405, { error: "POST만 받을 수 있습니다." })
    return
  }
  if (!apiKey) {
    send(res, 503, { error: "DECART_API_KEY가 없습니다." })
    return
  }
  try {
    const raw = await readBody(req)
    const payload = JSON.parse(raw) as { personBase64?: string; garmentBase64?: string; category?: string }
    if (!payload.personBase64 || !payload.garmentBase64) {
      send(res, 400, { error: "personBase64와 garmentBase64가 필요합니다." })
      return
    }
    const person = Buffer.from(payload.personBase64, "base64")
    const garment = Buffer.from(payload.garmentBase64, "base64")
    const client = createDecartClient({ apiKey })
    const blob = await client.process({
      model: models.image("lucy-image-2"),
      prompt: wearPrompt(payload.category ?? "top"),
      data: new Blob([person], { type: "image/jpeg" }),
      reference_image: new Blob([garment], { type: "image/jpeg" }),
    })
    const bytes = Buffer.from(await blob.arrayBuffer())
    res.statusCode = 200
    res.setHeader("Content-Type", "image/jpeg")
    res.end(bytes)
  } catch (error) {
    const message = error instanceof Error ? error.message : "Decart 착용 이미지를 만들지 못했습니다."
    send(res, 502, { error: message })
  }
}

function wearPrompt(category: string) {
  if (category === "bottom") {
    return "Dress the person in the reference bottoms. Keep their face, body, pose, and background. Photoreal worn clothing, not a flat overlay."
  }
  if (category === "dress") {
    return "Dress the person in the reference dress. Keep their face, body, pose, and background. Photoreal worn clothing, not a flat overlay."
  }
  if (category === "outer") {
    return "Dress the person in the reference outerwear. Keep their face, body, pose, and background. Photoreal worn clothing, not a flat overlay."
  }
  return "Dress the person in the reference top. Keep their face, body, pose, and background. Photoreal worn clothing, not a flat overlay."
}

function readBody(req: IncomingMessage) {
  return new Promise<string>((resolve, reject) => {
    const chunks: Buffer[] = []
    req.on("data", (chunk) => chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk)))
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")))
    req.on("error", reject)
  })
}
