const RUN_URL = "https://api.fashn.ai/v1/run"
const STATUS_URL = "https://api.fashn.ai/v1/status"

export type FashnCategory = "tops" | "bottoms" | "one-pieces"

type RunResponse = {
  id?: string
  error?: string | { name?: string; message?: string }
  message?: string
}

type StatusResponse = {
  id?: string
  status?: "starting" | "in_queue" | "processing" | "completed" | "failed"
  output?: string[]
  error?: { name?: string; message?: string } | null
}

export function fashnCategory(category: string): FashnCategory {
  if (category === "bottom") return "bottoms"
  if (category === "dress") return "one-pieces"
  return "tops"
}

export async function runFashnTryOn(input: {
  apiKey: string
  personImage: string
  garmentImage: string
  category: FashnCategory
}): Promise<string> {
  const started = await fetch(RUN_URL, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${input.apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model_name: "tryon-v1.6",
      inputs: {
        model_image: input.personImage,
        garment_image: input.garmentImage,
        category: input.category,
        garment_photo_type: "auto",
        mode: "balanced",
        output_format: "jpeg",
        return_base64: true,
        num_samples: 1,
      },
    }),
  })
  const startedBody = (await started.json()) as RunResponse
  if (!started.ok || !startedBody.id) {
    throw new Error(koreanError(startedBody.error ?? startedBody.message, started.status))
  }

  const deadline = Date.now() + 70_000
  while (Date.now() < deadline) {
    await delay(1500)
    const statusResponse = await fetch(`${STATUS_URL}/${startedBody.id}`, {
      headers: { Authorization: `Bearer ${input.apiKey}` },
    })
    const status = (await statusResponse.json()) as StatusResponse
    if (status.status === "completed") {
      const output = status.output?.[0]
      if (!output) throw new Error("결과 이미지가 없습니다.")
      if (output.startsWith("data:")) return output
      if (output.startsWith("http")) return output
      return `data:image/jpeg;base64,${output}`
    }
    if (status.status === "failed") {
      throw new Error(koreanError(status.error, statusResponse.status))
    }
  }
  throw new Error("시간이 너무 오래 걸렸습니다. 다시 시도해 주세요.")
}

function koreanError(error: RunResponse["error"] | StatusResponse["error"], status: number) {
  const name = typeof error === "object" && error ? error.name : undefined
  const message = typeof error === "string" ? error : error?.message
  if (status === 401 || name === "UnauthorizedAccess") return "FASHN API 키가 올바르지 않습니다."
  if (status === 402 || name === "OutOfCredits" || name === "PaymentRequired") {
    return "FASHN 크레딧이 없습니다. 대시보드에서 크레딧을 충전해 주세요."
  }
  if (name === "PoseError") return "사람 자세를 읽지 못했습니다. 머리부터 발끝까지 나오게 다시 찍어 주세요."
  if (message) return message
  return "옷을 입히지 못했습니다."
}

function delay(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms))
}
