import { useEffect, useRef, useState } from "react"
import { deleteGarment, listGarments } from "../../lib/db.ts"
import { useAppStore } from "../../store/appStore.ts"
import type { Garment } from "../../types.ts"
import { categoryLabel } from "./categoryLabel.ts"

type PreviewItem = {
  garment: Garment
  url: string
}

export function GarmentListScreen() {
  const setScreen = useAppStore((state) => state.setScreen)
  const openGarmentEdit = useAppStore((state) => state.openGarmentEdit)
  const [items, setItems] = useState<PreviewItem[]>([])
  const [ready, setReady] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const urlsRef = useRef<string[]>([])

  useEffect(() => {
    let cancelled = false
    listGarments()
      .then((garments) => {
        if (cancelled) return
        const next = garments.map((garment) => {
          const url = URL.createObjectURL(garment.frontImage)
          return { garment, url }
        })
        urlsRef.current = next.map((item) => item.url)
        setItems(next)
        setReady(true)
      })
      .catch(() => {
        if (cancelled) return
        setError("옷 목록을 읽지 못했습니다.")
        setReady(true)
      })
    return () => {
      cancelled = true
      for (const url of urlsRef.current) URL.revokeObjectURL(url)
      urlsRef.current = []
    }
  }, [])

  async function handleDelete(id: string) {
    if (!window.confirm("이 옷을 삭제할까요?")) return
    try {
      await deleteGarment(id)
      setItems((current) => {
        const target = current.find((item) => item.garment.id === id)
        if (target) {
          URL.revokeObjectURL(target.url)
          urlsRef.current = urlsRef.current.filter((url) => url !== target.url)
        }
        return current.filter((item) => item.garment.id !== id)
      })
    } catch {
      setError("옷을 삭제하지 못했습니다.")
    }
  }

  return (
    <main className="screen">
      <header className="screen-header">
        <button type="button" className="back" onClick={() => setScreen("home")}>
          홈
        </button>
        <h1>등록한 옷</h1>
      </header>
      <p className="lede">자른 옷 사진과 사이즈 라벨을 확인한 뒤 수정하거나 삭제할 수 있습니다.</p>
      {error ? (
        <p className="form-error" role="alert">
          {error}
        </p>
      ) : null}
      <div className="home-actions">
        <button type="button" className="primary" onClick={() => openGarmentEdit(null)}>
          새 옷 등록
        </button>
      </div>
      {!ready ? <p className="lede">목록을 불러오는 중입니다.</p> : null}
      {ready && items.length === 0 ? <p className="lede">등록한 옷이 없습니다.</p> : null}
      <ul className="garment-list">
        {items.map(({ garment, url }) => (
          <li key={garment.id} className="garment-card">
            <button type="button" className="garment-card-main" onClick={() => openGarmentEdit(garment.id)}>
              <img src={url} alt="" className="garment-thumb" />
              <div className="garment-card-copy">
                <strong>{garment.name}</strong>
                <span>{categoryLabel(garment.category)}</span>
                <span>{garment.sizes.map((size) => size.label).join(", ")}</span>
              </div>
            </button>
            <button type="button" className="garment-delete" onClick={() => void handleDelete(garment.id)}>
              삭제
            </button>
          </li>
        ))}
      </ul>
    </main>
  )
}
