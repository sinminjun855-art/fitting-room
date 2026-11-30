import { useState } from "react"
import { getBodyProfile, listGarments } from "../../lib/db.ts"
import { useAppStore } from "../../store/appStore.ts"

export function HomeScreen() {
  const setScreen = useAppStore((state) => state.setScreen)
  const openGarmentList = useAppStore((state) => state.openGarmentList)
  const openGarmentEdit = useAppStore((state) => state.openGarmentEdit)
  const [tryOnBlock, setTryOnBlock] = useState<string | null>(null)

  async function openTryOn() {
    try {
      const [profile, garments] = await Promise.all([getBodyProfile(), listGarments()])
      if (!profile?.height.manualCm) {
        setTryOnBlock("내 신체 정보에서 키를 저장해 주세요.")
        return
      }
      if (garments.length === 0) {
        setTryOnBlock("옷을 한 벌 등록해 주세요.")
        return
      }
      setTryOnBlock(null)
      setScreen("tryon")
    } catch {
      setTryOnBlock("입어보기를 열지 못했습니다.")
    }
  }

  return (
    <main className="screen">
      <header className="screen-header">
        <p className="eyebrow">fitting room</p>
        <h1>피팅룸</h1>
      </header>
      <p className="lede">
        키를 저장하고 옷을 등록한 뒤, 카메라 앞에서 옷을 겹쳐 볼 수 있습니다.
      </p>
      {tryOnBlock ? (
        <p className="form-error" role="alert">
          {tryOnBlock}
        </p>
      ) : null}
      <div className="home-actions">
        <button type="button" className="primary" onClick={() => setScreen("body")}>
          내 신체 정보
        </button>
        <button type="button" className="primary secondary" onClick={() => setScreen("measure")}>
          길이 추정
        </button>
        <button type="button" className="primary secondary" onClick={() => openGarmentEdit(null)}>
          옷 등록
        </button>
        <button type="button" className="primary secondary" onClick={() => openGarmentList()}>
          등록한 옷
        </button>
        <button type="button" className="primary" onClick={() => void openTryOn()}>
          입어보기
        </button>
      </div>
    </main>
  )
}
