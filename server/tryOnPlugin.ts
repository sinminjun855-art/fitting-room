import type { IncomingMessage, ServerResponse } from "node:http"
import type { Plugin } from "vite"
import { fashnCategory, runFashnTryOn } from "./fashnTryOn.ts"

const BODY_LIMIT = 12_000_000

export function tryOnApi(apiKey: string | undefined): Plugin {
  return {
    name: "fitting-room-tryon",
    configureServer(server) {
      server.middlewares.use("/api/tryon", (req, res) => {
        void handle(req, res, apiKey?.trim() ?? "")
      })
    },
  }
}

async function handle(req: IncomingMessage, res: ServerResponse, apiKey: string) {
  if (req.method !== "POST") {
    send(res, 405, { error: "POST만 받을 수 있습니다." })
    return
  }
  if (!apiKey) {
    send(res, 503, {
      error: "FASHN API 키가 없습니다. 개발 PC의 .env에 FASHN_API_KEY를 넣고 서버를 다시 시작해 주세요.",
    })
    return
  }
  try {
    const body = (await readJson(req)) as {
      personImage?: unknown
      garmentImage?: unknown
      category?: unknown
    }
    if (!isDataImage(body.personImage) || !isDataImage(body.garmentImage)) {
      send(res, 400, { error: "사람 사진과 옷 사진이 필요합니다." })
      return
    }
    const image = await runFashnTryOn({
      apiKey,
      personImage: body.personImage,
      garmentImage: body.garmentImage,
      category: fashnCategory(typeof body.category === "string" ? body.category : "top"),
    })
    send(res, 200, { image })
  } catch (error) {
    const message = error instanceof Error ? error.message : "옷을 입히지 못했습니다."
    send(res, message === "too-large" ? 413 : 502, {
      error: message === "too-large" ? "사진이 너무 큽니다." : message,
    })
  }
}

function isDataImage(value: unknown): value is string {
  return typeof value === "string" && value.startsWith("data:image/")
}

function send(res: ServerResponse, status: number, body: { image?: string; error?: string }) {
  res.statusCode = status
  res.setHeader("Content-Type", "application/json; charset=utf-8")
  res.end(JSON.stringify(body))
}

function readJson(req: IncomingMessage) {
  return new Promise<unknown>((resolve, reject) => {
    const chunks: Buffer[] = []
    let size = 0
    req.on("data", (chunk: Buffer) => {
      size += chunk.length
      if (size > BODY_LIMIT) {
        reject(new Error("too-large"))
        req.destroy()
        return
      }
      chunks.push(chunk)
    })
    req.on("end", () => {
      try {
        resolve(JSON.parse(Buffer.concat(chunks).toString("utf8")))
      } catch {
        reject(new Error("요청을 읽지 못했습니다."))
      }
    })
    req.on("error", reject)
  })
}
