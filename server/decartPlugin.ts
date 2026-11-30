import type { IncomingMessage, ServerResponse } from "node:http"
import { createDecartClient, models } from "@decartai/sdk"
import type { Plugin } from "vite"

/** 영구 키는 서버에만 둔다. 폰에는 짧은 client token만 내려보낸다. */
export function decartApi(apiKey: string | undefined): Plugin {
  return {
    name: "fitting-room-decart",
    configureServer(server) {
      server.middlewares.use("/api/decart/status", (_req, res) => {
        const configured = Boolean(apiKey?.trim())
        send(res, 200, {
          configured,
          model: "lucy-vton-latest",
          message: configured
            ? "Decart 키가 서버에 있습니다."
            : "DECART_API_KEY가 없습니다. PC의 .env에 키를 넣고 npm run dev를 다시 시작하세요.",
        })
      })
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
    send(res, 503, {
      error: "DECART_API_KEY가 없습니다. PC의 .env에 키를 넣은 뒤 npm run dev를 다시 시작하세요. 키는 서버에만 둡니다.",
    })
    return
  }
  try {
    const raw = await readBody(req, 12_000_000)
    const payload = JSON.parse(raw) as {
      personVideoBase64?: string
      garmentBase64?: string
      category?: string
      fitNote?: string
    }
    if (!payload.personVideoBase64 || !payload.garmentBase64) {
      send(res, 400, { error: "personVideoBase64와 garmentBase64가 필요합니다." })
      return
    }
    const person = Buffer.from(payload.personVideoBase64, "base64")
    const garment = Buffer.from(payload.garmentBase64, "base64")
    const client = createDecartClient({ apiKey })
    const result = await client.queue.submitAndPoll({
      model: models.video("lucy-vton-latest"),
      prompt: wearPrompt(payload.category ?? "top", payload.fitNote),
      data: new Blob([new Uint8Array(person)], { type: "video/mp4" }),
      reference_image: new Blob([new Uint8Array(garment)], { type: "image/jpeg" }),
      enhance_prompt: false,
    })
    if (result.status !== "completed") {
      send(res, 502, { error: "Decart Lucy VTON이 입은 영상을 만들지 못했습니다." })
      return
    }
    const bytes = Buffer.from(await result.data.arrayBuffer())
    res.statusCode = 200
    res.setHeader("Content-Type", result.data.type || "video/mp4")
    res.end(bytes)
  } catch (error) {
    const message = error instanceof Error ? error.message : "Decart 착용 영상을 만들지 못했습니다."
    send(res, 502, { error: message })
  }
}

function wearPrompt(category: string, fitNote?: string) {
  const region = category === "bottom"
    ? "Substitute only the current bottoms with this garment from the reference image."
    : category === "dress"
      ? "Substitute only the current outfit with this dress from the reference image."
      : category === "outer"
        ? "Substitute only the current outer layer with this garment from the reference image."
        : "Substitute only the current top with this garment from the reference image."
  const base = `${region} Change only that clothing region. Keep the face, hair, hands, bare skin, pose, and body shape unchanged.`
  const note = (fitNote ?? "").replace(/[^A-Za-z0-9.,\s-]/g, " ").replace(/\s+/g, " ").trim().slice(0, 600)
  return note ? `${base} ${note}` : base
}

function readBody(req: IncomingMessage, maxChars: number) {
  return new Promise<string>((resolve, reject) => {
    const chunks: Buffer[] = []
    let size = 0
    req.on("data", (chunk) => {
      const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk)
      size += buffer.length
      if (size > maxChars) {
        reject(new Error("요청이 너무 큽니다."))
        req.destroy()
        return
      }
      chunks.push(buffer)
    })
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")))
    req.on("error", reject)
  })
}
