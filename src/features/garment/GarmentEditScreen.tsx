import { useEffect, useRef, useState, type FormEvent, type PointerEvent as ReactPointerEvent } from "react"
import { getGarment, saveGarment } from "../../lib/db.ts"
import { useAppStore } from "../../store/appStore.ts"
import type { Garment, GarmentCategory, GarmentSize } from "../../types.ts"
import { refillSizesForCategory } from "./analyzeSizeChart.ts"
import { CATEGORY_OPTIONS } from "./categoryLabel.ts"
import {
  clampCropRect,
  defaultCropRect,
  loadImageFromBlob,
  MIN_CROP_SIZE,
  type CropRect,
} from "./cropImage.ts"
import {
  normalizeKoreanSizeLabel,
  type KoreanSizeLabel,
} from "./koreanSizePresets.ts"
import { prepareFrontFromCrop, prepareSizeChart } from "./processGarment.ts"

type SizeDraft = {
  key: string
  label: string
  chestCm: string
  shoulderCm: string
  waistCm: string
  hipCm: string
  lengthCm: string
  sleeveCm: string
  inseamCm: string
}

type SizeFieldKey = Exclude<keyof SizeDraft, "key" | "label">

type ImageDraft = {
  blob: Blob | null
  previewUrl: string | null
}

type ViewTarget = "front" | "side" | "back"

type CropSession = {
  target: ViewTarget
  image: HTMLImageElement
  sourceUrl: string
  rect: CropRect
}

type DragMode = "move" | "nw" | "ne" | "sw" | "se"

const VIEW_TITLE: Record<ViewTarget, string> = {
  front: "전면 옷 사진",
  side: "측면 옷 사진",
  back: "후면 옷 사진",
}

const SIZE_FIELDS: Array<{ key: SizeFieldKey; label: string; min: number; max: number }> = [
  { key: "shoulderCm", label: "어깨너비", min: 30, max: 60 },
  { key: "chestCm", label: "가슴둘레", min: 60, max: 150 },
  { key: "waistCm", label: "허리둘레", min: 50, max: 140 },
  { key: "hipCm", label: "엉덩이둘레", min: 60, max: 160 },
  { key: "lengthCm", label: "총기장", min: 30, max: 160 },
  { key: "sleeveCm", label: "소매 길이", min: 40, max: 90 },
  { key: "inseamCm", label: "다리 안쪽 길이", min: 50, max: 100 },
]

function fieldsForCategory(category: GarmentCategory) {
  if (category === "bottom") {
    return SIZE_FIELDS.filter((field) =>
      ["waistCm", "hipCm", "lengthCm", "inseamCm"].includes(field.key),
    )
  }
  if (category === "dress") {
    return SIZE_FIELDS.filter((field) =>
      ["shoulderCm", "chestCm", "waistCm", "hipCm", "lengthCm"].includes(field.key),
    )
  }
  return SIZE_FIELDS.filter((field) =>
    ["shoulderCm", "chestCm", "waistCm", "lengthCm", "sleeveCm"].includes(field.key),
  )
}

function newId() {
  return crypto.randomUUID()
}

function emptySizeDraft(label = ""): SizeDraft {
  return {
    key: newId(),
    label,
    chestCm: "",
    shoulderCm: "",
    waistCm: "",
    hipCm: "",
    lengthCm: "",
    sleeveCm: "",
    inseamCm: "",
  }
}

function sizeDraftFromGarment(size: GarmentSize): SizeDraft {
  return {
    key: size.id,
    label: size.label,
    chestCm: size.chestCm === null ? "" : String(size.chestCm),
    shoulderCm: size.shoulderCm === null ? "" : String(size.shoulderCm),
    waistCm: size.waistCm === null ? "" : String(size.waistCm),
    hipCm: size.hipCm === null ? "" : String(size.hipCm),
    lengthCm: size.lengthCm === null ? "" : String(size.lengthCm),
    sleeveCm: size.sleeveCm === null ? "" : String(size.sleeveCm),
    inseamCm: size.inseamCm === null ? "" : String(size.inseamCm),
  }
}

function emptyImage(): ImageDraft {
  return { blob: null, previewUrl: null }
}

function parseOptionalCm(raw: string, label: string, min: number, max: number) {
  const text = raw.trim()
  if (text === "") return { value: null as number | null, error: null as string | null }
  const value = Number(text)
  if (!Number.isInteger(value) || value < min || value > max) {
    return {
      value: null,
      error: `${label}는 ${min}에서 ${max} 사이의 정수로 입력해 주세요.`,
    }
  }
  return { value, error: null }
}

function revokeUrl(url: string | null) {
  if (url) URL.revokeObjectURL(url)
}

export function GarmentEditScreen() {
  const editingGarmentId = useAppStore((state) => state.editingGarmentId)
  const openGarmentList = useAppStore((state) => state.openGarmentList)

  const [ready, setReady] = useState(false)
  const [saving, setSaving] = useState(false)
  const [analyzing, setAnalyzing] = useState(false)
  const [formError, setFormError] = useState<string | null>(null)
  const [guide, setGuide] = useState(
    "옷 사진과 기준 사이즈표(XS 85~XXL 110)를 올리면 통일된 치수로 채웁니다. 전·후면은 선택입니다.",
  )
  const [name, setName] = useState("")
  const [category, setCategory] = useState<GarmentCategory>("top")
  const [createdAt, setCreatedAt] = useState<string | null>(null)
  const [front, setFront] = useState<ImageDraft>(emptyImage)
  const [side, setSide] = useState<ImageDraft>(emptyImage)
  const [back, setBack] = useState<ImageDraft>(emptyImage)
  const [chart, setChart] = useState<ImageDraft>(emptyImage)
  const [chartLabels, setChartLabels] = useState<KoreanSizeLabel[]>([])
  const [sizes, setSizes] = useState<SizeDraft[]>([emptySizeDraft()])
  const [crop, setCrop] = useState<CropSession | null>(null)
  const dragRef = useRef<{
    mode: DragMode
    startX: number
    startY: number
    origin: CropRect
  } | null>(null)
  const cropFrameRef = useRef<HTMLDivElement>(null)
  const frontRef = useRef(front)
  const sideRef = useRef(side)
  const backRef = useRef(back)
  const chartRef = useRef(chart)
  const cropRef = useRef(crop)
  frontRef.current = front
  sideRef.current = side
  backRef.current = back
  chartRef.current = chart
  cropRef.current = crop

  useEffect(() => {
    let cancelled = false
    const load = async () => {
      if (!editingGarmentId) {
        setReady(true)
        return
      }
      try {
        const garment = await getGarment(editingGarmentId)
        if (cancelled) return
        if (!garment) {
          setFormError("옷을 찾지 못했습니다.")
          setReady(true)
          return
        }
        const frontUrl = URL.createObjectURL(garment.frontImage)
        const sideUrl = garment.sideImage ? URL.createObjectURL(garment.sideImage) : null
        const backUrl = garment.backImage ? URL.createObjectURL(garment.backImage) : null
        const chartUrl = garment.sizeChartImage ? URL.createObjectURL(garment.sizeChartImage) : null
        setName(garment.name)
        setCategory(garment.category)
        setCreatedAt(garment.createdAt)
        setFront({ blob: garment.frontImage, previewUrl: frontUrl })
        setSide({ blob: garment.sideImage, previewUrl: sideUrl })
        setBack({ blob: garment.backImage, previewUrl: backUrl })
        setChart({ blob: garment.sizeChartImage, previewUrl: chartUrl })
        const labels = garment.sizes
          .map((size) => normalizeKoreanSizeLabel(size.label))
          .filter((label): label is KoreanSizeLabel => label !== null)
        setChartLabels(labels)
        setSizes(garment.sizes.length > 0 ? garment.sizes.map(sizeDraftFromGarment) : [emptySizeDraft()])
        setGuide("저장된 옷입니다. 사이즈표나 전·후면 사진을 다시 올릴 수 있습니다.")
        setReady(true)
      } catch {
        if (!cancelled) {
          setFormError("옷을 읽지 못했습니다.")
          setReady(true)
        }
      }
    }
    void load()
    return () => {
      cancelled = true
    }
  }, [editingGarmentId])

  useEffect(() => {
    return () => {
      revokeUrl(frontRef.current.previewUrl)
      revokeUrl(sideRef.current.previewUrl)
      revokeUrl(backRef.current.previewUrl)
      revokeUrl(chartRef.current.previewUrl)
      if (cropRef.current) URL.revokeObjectURL(cropRef.current.sourceUrl)
    }
  }, [])

  function getView(target: ViewTarget) {
    if (target === "front") return front
    if (target === "side") return side
    return back
  }

  function setView(target: ViewTarget, next: ImageDraft) {
    if (target === "front") setFront(next)
    else if (target === "side") setSide(next)
    else setBack(next)
  }

  async function beginCrop(target: ViewTarget, file: File) {
    setFormError(null)
    try {
      const image = await loadImageFromBlob(file)
      if (image.naturalWidth < MIN_CROP_SIZE || image.naturalHeight < MIN_CROP_SIZE) {
        setFormError("가로·세로 80픽셀 이상인 사진을 골라 주세요.")
        return
      }
      if (crop) URL.revokeObjectURL(crop.sourceUrl)
      setCrop({
        target,
        image,
        sourceUrl: URL.createObjectURL(file),
        rect: defaultCropRect(image.naturalWidth, image.naturalHeight),
      })
    } catch {
      setFormError("옷 사진을 읽지 못했습니다.")
    }
  }

  async function confirmCrop() {
    if (!crop) return
    try {
      const blob = await prepareFrontFromCrop(crop.image, crop.rect)
      const previous = getView(crop.target)
      revokeUrl(previous.previewUrl)
      setView(crop.target, { blob, previewUrl: URL.createObjectURL(blob) })
      URL.revokeObjectURL(crop.sourceUrl)
      setCrop(null)
      setGuide(`${VIEW_TITLE[crop.target]}을 잘랐습니다. 기준 사이즈표를 올리면 호수별 통일 치수를 채웁니다.`)
    } catch (error) {
      setFormError(error instanceof Error ? error.message : "옷 사진을 자르지 못했습니다.")
    }
  }

  function cancelCrop() {
    if (!crop) return
    URL.revokeObjectURL(crop.sourceUrl)
    setCrop(null)
  }

  function clearOptionalView(target: "side" | "back") {
    const previous = getView(target)
    revokeUrl(previous.previewUrl)
    setView(target, emptyImage())
  }

  async function handleChartFile(file: File) {
    setFormError(null)
    setAnalyzing(true)
    setGuide("기준 사이즈표에서 호수(XS 85~XXL 110)를 찾는 중입니다.")
    try {
      const analysis = await prepareSizeChart(file, category)
      revokeUrl(chart.previewUrl)
      setChart({ blob: file, previewUrl: URL.createObjectURL(file) })
      setChartLabels(analysis.labels)
      setSizes(analysis.sizes.map(sizeDraftFromGarment))
      setGuide(analysis.guide)
    } catch {
      setFormError("사이즈표를 분석하지 못했습니다. 다시 올려 주세요.")
      setGuide("사이즈표 분석에 실패했습니다.")
    } finally {
      setAnalyzing(false)
    }
  }

  function handleCategoryChange(next: GarmentCategory) {
    setCategory(next)
    if (chartLabels.length === 0 && !chart.blob) return
    const filled = refillSizesForCategory(chartLabels, next)
    setSizes(filled.map(sizeDraftFromGarment))
    setGuide(
      next === "bottom"
        ? "하의 기준표로 허리·엉덩이·총기장·다리 안쪽 길이를 다시 채웠습니다."
        : next === "dress"
          ? "원피스 기준표로 어깨·가슴·허리·엉덩이·총기장을 다시 채웠습니다."
          : "상의/아우터 기준표로 어깨·가슴·허리·총기장·소매 길이를 다시 채웠습니다.",
    )
  }

  function renderViewPicker(target: ViewTarget, required: boolean) {
    const draft = getView(target)
    return (
      <section className="garment-view-block">
        <div className="garment-view-head">
          <h2>
            {VIEW_TITLE[target]}
            {required ? " (필수)" : " (선택)"}
          </h2>
          {!required && draft.blob && target !== "front" ? (
            <button type="button" className="text-button" onClick={() => clearOptionalView(target)}>
              지우기
            </button>
          ) : null}
        </div>
        {draft.previewUrl ? (
          <img src={draft.previewUrl} alt={`${VIEW_TITLE[target]} 미리보기`} className="garment-preview" />
        ) : (
          <p className="hint-block">
            {required
              ? "자르면 입어보기에 올라갈 기본 이미지가 됩니다."
              : "더 정확한 방향별 피팅을 원할 때만 올리면 됩니다."}
          </p>
        )}
        <div className="garment-pick-row">
          <label className="photo-pick solid">
            촬영
            <input
              type="file"
              accept="image/*"
              capture="environment"
              disabled={!ready || saving || analyzing}
              onChange={(event) => {
                const file = event.target.files?.[0]
                event.target.value = ""
                if (file) void beginCrop(target, file)
              }}
            />
          </label>
          <label className="photo-pick solid">
            앨범
            <input
              type="file"
              accept="image/*"
              disabled={!ready || saving || analyzing}
              onChange={(event) => {
                const file = event.target.files?.[0]
                event.target.value = ""
                if (file) void beginCrop(target, file)
              }}
            />
          </label>
        </div>
      </section>
    )
  }

  function updateSize(key: string, field: keyof SizeDraft, raw: string) {
    const value = field === "label" ? raw : raw.replace(/\D/g, "")
    setSizes((current) => current.map((size) => (size.key === key ? { ...size, [field]: value } : size)))
  }

  function buildSizes(): { sizes: GarmentSize[]; error: string | null } {
    const next: GarmentSize[] = []
    for (const draft of sizes) {
      const label = draft.label.trim()
      const measures: Partial<Record<SizeFieldKey, number | null>> = {}
      let hasMeasure = false
      for (const field of SIZE_FIELDS) {
        const parsed = parseOptionalCm(draft[field.key], field.label, field.min, field.max)
        if (parsed.error) return { sizes: [], error: parsed.error }
        measures[field.key] = parsed.value
        if (parsed.value !== null) hasMeasure = true
      }
      if (label === "" && !hasMeasure) continue
      if (label === "") return { sizes: [], error: "사이즈 라벨을 입력해 주세요." }
      if (!hasMeasure) continue
      next.push({
        id: draft.key,
        label,
        chestCm: measures.chestCm ?? null,
        shoulderCm: measures.shoulderCm ?? null,
        waistCm: measures.waistCm ?? null,
        hipCm: measures.hipCm ?? null,
        lengthCm: measures.lengthCm ?? null,
        sleeveCm: measures.sleeveCm ?? null,
        inseamCm: measures.inseamCm ?? null,
      })
    }
    if (next.length === 0) {
      return { sizes: [], error: "사이즈를 한 개 이상 넣어 주세요. 라벨과 치수 중 하나 이상이 필요합니다." }
    }
    return { sizes: next, error: null }
  }

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (crop) {
      setFormError("옷 사진을 먼저 자르고 저장해 주세요.")
      return
    }
    const trimmedName = name.trim()
    if (!trimmedName) {
      setFormError("옷 이름을 입력해 주세요.")
      return
    }
    if (!front.blob) {
      setFormError("옷 사진을 자르고 등록해 주세요.")
      return
    }
    if (!chart.blob) {
      setFormError("사이즈표 사진을 올려 주세요.")
      return
    }
    const built = buildSizes()
    if (built.error) {
      setFormError(built.error)
      return
    }
    const now = new Date().toISOString()
    const garment: Garment = {
      id: editingGarmentId ?? newId(),
      name: trimmedName,
      category,
      frontImage: front.blob,
      sideImage: side.blob,
      backImage: back.blob,
      sizeChartImage: chart.blob,
      sizes: built.sizes,
      createdAt: createdAt ?? now,
      updatedAt: now,
    }
    setSaving(true)
    setFormError(null)
    try {
      await saveGarment(garment)
      openGarmentList()
    } catch {
      setFormError("옷을 저장하지 못했습니다.")
    } finally {
      setSaving(false)
    }
  }

  function pointerToImage(event: ReactPointerEvent<HTMLDivElement>) {
    const frame = cropFrameRef.current
    if (!frame || !crop) return null
    const bounds = frame.getBoundingClientRect()
    const scaleX = crop.image.naturalWidth / bounds.width
    const scaleY = crop.image.naturalHeight / bounds.height
    return {
      x: (event.clientX - bounds.left) * scaleX,
      y: (event.clientY - bounds.top) * scaleY,
    }
  }

  function onCropPointerDown(mode: DragMode, event: ReactPointerEvent<HTMLElement>) {
    if (!crop) return
    event.preventDefault()
    event.stopPropagation()
    const point = pointerToImage(event as ReactPointerEvent<HTMLDivElement>)
    if (!point) return
    dragRef.current = {
      mode,
      startX: point.x,
      startY: point.y,
      origin: crop.rect,
    }
    event.currentTarget.setPointerCapture(event.pointerId)
  }

  function onCropPointerMove(event: ReactPointerEvent<HTMLDivElement>) {
    if (!crop || !dragRef.current) return
    const point = pointerToImage(event)
    if (!point) return
    const { mode, startX, startY, origin } = dragRef.current
    const dx = point.x - startX
    const dy = point.y - startY
    let next = { ...origin }
    if (mode === "move") {
      next = { ...origin, x: origin.x + dx, y: origin.y + dy }
    } else {
      const right = origin.x + origin.width
      const bottom = origin.y + origin.height
      if (mode === "nw" || mode === "sw") {
        const x = Math.min(origin.x + dx, right - MIN_CROP_SIZE)
        next.x = x
        next.width = right - x
      }
      if (mode === "ne" || mode === "se") {
        next.width = Math.max(MIN_CROP_SIZE, origin.width + dx)
      }
      if (mode === "nw" || mode === "ne") {
        const y = Math.min(origin.y + dy, bottom - MIN_CROP_SIZE)
        next.y = y
        next.height = bottom - y
      }
      if (mode === "sw" || mode === "se") {
        next.height = Math.max(MIN_CROP_SIZE, origin.height + dy)
      }
    }
    setCrop({
      ...crop,
      rect: clampCropRect(next, crop.image.naturalWidth, crop.image.naturalHeight),
    })
  }

  function onCropPointerUp(event: ReactPointerEvent<HTMLDivElement>) {
    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId)
    }
    dragRef.current = null
  }

  if (crop) {
    const left = `${(crop.rect.x / crop.image.naturalWidth) * 100}%`
    const top = `${(crop.rect.y / crop.image.naturalHeight) * 100}%`
    const width = `${(crop.rect.width / crop.image.naturalWidth) * 100}%`
    const height = `${(crop.rect.height / crop.image.naturalHeight) * 100}%`
    return (
      <main className="screen crop-screen">
        <header className="screen-header">
          <button type="button" className="back" onClick={cancelCrop}>
            취소
          </button>
          <h1>{VIEW_TITLE[crop.target]} 자르기</h1>
        </header>
        <p className="lede">옷 가장자리에 사각형을 맞춰 주세요. 배경이 많이 남으면 입어보기에서 그대로 보입니다.</p>
        <div
          ref={cropFrameRef}
          className="crop-frame"
          onPointerMove={onCropPointerMove}
          onPointerUp={onCropPointerUp}
          onPointerCancel={onCropPointerUp}
        >
          <img src={crop.sourceUrl} alt="" className="crop-image" draggable={false} />
          <div
            className="crop-rect"
            style={{ left, top, width, height }}
            onPointerDown={(event) => onCropPointerDown("move", event)}
          >
            <span className="crop-handle nw" onPointerDown={(event) => onCropPointerDown("nw", event)} />
            <span className="crop-handle ne" onPointerDown={(event) => onCropPointerDown("ne", event)} />
            <span className="crop-handle sw" onPointerDown={(event) => onCropPointerDown("sw", event)} />
            <span className="crop-handle se" onPointerDown={(event) => onCropPointerDown("se", event)} />
          </div>
        </div>
        <button type="button" className="primary" onClick={() => void confirmCrop()}>
          자르기 완료
        </button>
      </main>
    )
  }

  return (
    <main className="screen">
      <header className="screen-header">
        <button type="button" className="back" onClick={() => openGarmentList()}>
          목록
        </button>
        <h1>{editingGarmentId ? "옷 수정" : "옷 등록"}</h1>
      </header>
      <p className="lede">
        사이즈는 쇼핑몰 공통 기준표(XS 85, S 90, M 95, L 100, XL 105, XXL 110)로만 통일합니다. 브랜드
        세부 치수는 쓰지 않습니다. 전·후면 사진은 원할 때만 추가하세요.
      </p>
      <p className="hint-block" role="status">
        {guide}
      </p>
      {formError ? (
        <p className="form-error" role="alert">
          {formError}
        </p>
      ) : null}

      <form onSubmit={(event) => void handleSubmit(event)}>
        <label className="field">
          <span>이름 (필수)</span>
          <input
            value={name}
            disabled={!ready || saving || analyzing}
            autoComplete="off"
            onChange={(event) => setName(event.target.value)}
          />
        </label>

        <label className="field">
          <span>카테고리</span>
          <select
            value={category}
            disabled={!ready || saving || analyzing}
            onChange={(event) => handleCategoryChange(event.target.value as GarmentCategory)}
          >
            {CATEGORY_OPTIONS.map((option) => (
              <option key={option.value} value={option.value}>
                {option.label}
              </option>
            ))}
          </select>
        </label>

        {renderViewPicker("front", true)}
        {renderViewPicker("back", false)}
        {renderViewPicker("side", false)}

        <section className="garment-view-block">
          <div className="garment-view-head">
            <h2>사이즈표 사진 (필수)</h2>
          </div>
          {chart.previewUrl ? (
            <img src={chart.previewUrl} alt="사이즈표 미리보기" className="garment-preview" />
          ) : (
            <p className="hint-block">기준 호수표(XS~XXL 또는 85~110)를 올려 주세요.</p>
          )}
          <div className="garment-pick-row">
            <label className="photo-pick solid">
              촬영
              <input
                type="file"
                accept="image/*"
                capture="environment"
                disabled={!ready || saving || analyzing}
                onChange={(event) => {
                  const file = event.target.files?.[0]
                  event.target.value = ""
                  if (file) void handleChartFile(file)
                }}
              />
            </label>
            <label className="photo-pick solid">
              앨범
              <input
                type="file"
                accept="image/*"
                disabled={!ready || saving || analyzing}
                onChange={(event) => {
                  const file = event.target.files?.[0]
                  event.target.value = ""
                  if (file) void handleChartFile(file)
                }}
              />
            </label>
          </div>
        </section>

        <section className="size-section">
          <div className="garment-view-head">
            <h2>사이즈</h2>
            <button
              type="button"
              className="text-button"
              disabled={!ready || saving || analyzing}
              onClick={() => setSizes((current) => [...current, emptySizeDraft()])}
            >
              사이즈 추가
            </button>
          </div>
          {analyzing ? <p className="hint-block">사이즈표를 분석하는 중입니다…</p> : null}
          {sizes.map((size, index) => (
            <div key={size.key} className="size-card">
              <div className="garment-view-head">
                <strong>사이즈 {index + 1}</strong>
                {sizes.length > 1 ? (
                  <button
                    type="button"
                    className="text-button"
                    onClick={() => setSizes((current) => current.filter((item) => item.key !== size.key))}
                  >
                    행 삭제
                  </button>
                ) : null}
              </div>
              <label className="field">
                <span>라벨</span>
                <input
                  value={size.label}
                  placeholder="예: M"
                  disabled={!ready || saving || analyzing}
                  onChange={(event) => updateSize(size.key, "label", event.target.value)}
                />
              </label>
              {fieldsForCategory(category).map((field) => (
                <label key={field.key} className="field">
                  <span>{field.label}</span>
                  <input
                    inputMode="numeric"
                    value={size[field.key]}
                    disabled={!ready || saving || analyzing}
                    onChange={(event) => updateSize(size.key, field.key, event.target.value)}
                  />
                  <small className="hint">
                    {field.min}–{field.max}
                  </small>
                </label>
              ))}
            </div>
          ))}
        </section>

        <button type="submit" className="primary" disabled={!ready || saving || analyzing}>
          {saving ? "저장 중..." : "저장"}
        </button>
      </form>
    </main>
  )
}
