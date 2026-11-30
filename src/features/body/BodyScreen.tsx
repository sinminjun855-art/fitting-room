import { useEffect, useState, type FormEvent } from "react"
import { getBodyProfile, saveBodyProfile } from "../../lib/db.ts"
import { useAppStore } from "../../store/appStore.ts"
import type { BodyProfile } from "../../types.ts"

type FieldKey = keyof Omit<BodyProfile, "updatedAt">

type FieldSpec = {
  key: FieldKey
  label: string
  required: boolean
  min: number
  max: number
}

const FIELDS: FieldSpec[] = [
  { key: "height", label: "키", required: true, min: 120, max: 220 },
  { key: "shoulder", label: "어깨너비", required: false, min: 30, max: 60 },
  { key: "chest", label: "가슴둘레", required: false, min: 60, max: 150 },
  { key: "waist", label: "허리둘레", required: false, min: 50, max: 140 },
  { key: "hip", label: "엉덩이둘레", required: false, min: 60, max: 160 },
  { key: "armLength", label: "팔 길이", required: false, min: 40, max: 90 },
  { key: "inseam", label: "다리 안쪽 길이", required: false, min: 50, max: 100 },
]

function emptyDraft(): Record<FieldKey, string> {
  return {
    height: "",
    shoulder: "",
    chest: "",
    waist: "",
    hip: "",
    armLength: "",
    inseam: "",
  }
}

function draftFromProfile(profile: BodyProfile): Record<FieldKey, string> {
  const draft = emptyDraft()
  for (const field of FIELDS) {
    const value = profile[field.key].manualCm
    draft[field.key] = value === null ? "" : String(value)
  }
  return draft
}

export function BodyScreen() {
  const setScreen = useAppStore((state) => state.setScreen)
  const [draft, setDraft] = useState(emptyDraft)
  const [saved, setSaved] = useState<BodyProfile | null>(null)
  const [errors, setErrors] = useState<Partial<Record<FieldKey, string>>>({})
  const [formError, setFormError] = useState<string | null>(null)
  const [ready, setReady] = useState(false)

  useEffect(() => {
    let cancelled = false
    getBodyProfile()
      .then((profile) => {
        if (cancelled) return
        if (profile) {
          setSaved(profile)
          setDraft(draftFromProfile(profile))
        }
        setReady(true)
      })
      .catch(() => {
        if (cancelled) return
        setFormError("저장된 치수를 읽지 못했습니다.")
        setReady(true)
      })
    return () => {
      cancelled = true
    }
  }, [])

  function updateField(key: FieldKey, raw: string) {
    const digits = raw.replace(/\D/g, "")
    setDraft((current) => ({ ...current, [key]: digits }))
    setErrors((current) => ({ ...current, [key]: undefined }))
  }

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const nextErrors: Partial<Record<FieldKey, string>> = {}
    const manual = {} as Record<FieldKey, number | null>

    for (const field of FIELDS) {
      const raw = draft[field.key].trim()
      if (raw === "") {
        if (field.required) {
          nextErrors[field.key] = `${field.label}를 입력해 주세요.`
        }
        manual[field.key] = null
        continue
      }
      const value = Number(raw)
      if (!Number.isInteger(value) || value < field.min || value > field.max) {
        nextErrors[field.key] =
          `${field.label}는 ${field.min}에서 ${field.max} 사이의 정수로 입력해 주세요.`
        manual[field.key] = null
        continue
      }
      manual[field.key] = value
    }

    if (Object.keys(nextErrors).length > 0) {
      setErrors(nextErrors)
      return
    }

    const profile: BodyProfile = {
      height: {
        manualCm: manual.height,
        estimatedCm: null,
        confidence: null,
      },
      shoulder: {
        manualCm: manual.shoulder,
        estimatedCm: saved?.shoulder.estimatedCm ?? null,
        confidence: saved?.shoulder.confidence ?? null,
      },
      chest: {
        manualCm: manual.chest,
        estimatedCm: saved?.chest.estimatedCm ?? null,
        confidence: saved?.chest.confidence ?? null,
      },
      waist: {
        manualCm: manual.waist,
        estimatedCm: saved?.waist.estimatedCm ?? null,
        confidence: saved?.waist.confidence ?? null,
      },
      hip: {
        manualCm: manual.hip,
        estimatedCm: saved?.hip.estimatedCm ?? null,
        confidence: saved?.hip.confidence ?? null,
      },
      armLength: {
        manualCm: manual.armLength,
        estimatedCm: saved?.armLength.estimatedCm ?? null,
        confidence: saved?.armLength.confidence ?? null,
      },
      inseam: {
        manualCm: manual.inseam,
        estimatedCm: saved?.inseam.estimatedCm ?? null,
        confidence: saved?.inseam.confidence ?? null,
      },
      updatedAt: new Date().toISOString(),
    }

    try {
      await saveBodyProfile(profile)
      setScreen("home")
    } catch {
      setFormError("치수를 저장하지 못했습니다. 다시 시도해 주세요.")
    }
  }

  return (
    <main className="screen">
      <header className="screen-header">
        <button type="button" className="back" onClick={() => setScreen("home")}>
          홈
        </button>
        <h1>내 신체 정보</h1>
      </header>
      <p className="lede">
        단위는 cm입니다. 키만 필수이고, 나머지는 알고 있는 치수만 입력하면 됩니다.
      </p>
      {formError ? (
        <p className="form-error" role="alert">
          {formError}
        </p>
      ) : null}
      <form onSubmit={handleSubmit}>
        {FIELDS.map((field) => (
          <label key={field.key} className="field">
            <span>
              {field.label}
              {field.required ? " (필수)" : ""}
            </span>
            <input
              inputMode="numeric"
              autoComplete="off"
              disabled={!ready}
              value={draft[field.key]}
              aria-invalid={errors[field.key] ? true : undefined}
              onChange={(event) => updateField(field.key, event.target.value)}
            />
            {errors[field.key] ? (
              <small role="alert">{errors[field.key]}</small>
            ) : (
              <small className="hint">
                {field.min}–{field.max}
              </small>
            )}
          </label>
        ))}
        <button type="submit" className="primary" disabled={!ready}>
          저장
        </button>
      </form>
    </main>
  )
}
