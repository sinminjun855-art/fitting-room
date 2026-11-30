import type { IncomingMessage, ServerResponse } from "node:http"
import { createDecartClient } from "@decartai/sdk"
import type { Plugin } from "vite"

/** 영구 키는 서버에만 둔다. 폰에는 짧은 client token만 내려보낸다. */
export function decartApi(apiKey: string | undefined): Plugin {
  return {
    name: "fitting-room-decart",
    configureServer(server) {
      server.middlewares.use("/api/decart/token", (req, res) => {
        void handleToken(req, res, apiKey?.trim() ?? "")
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
