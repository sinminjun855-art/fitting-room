import { create } from "zustand"

export type Screen = "home" | "body" | "measure" | "garments" | "garmentEdit" | "tryon"

type AppState = {
  screen: Screen
  editingGarmentId: string | null
  setScreen: (screen: Screen) => void
  openGarmentList: () => void
  openGarmentEdit: (id: string | null) => void
}

export const useAppStore = create<AppState>((set) => ({
  screen: "home",
  editingGarmentId: null,
  setScreen: (screen) => set({ screen }),
  openGarmentList: () => set({ screen: "garments", editingGarmentId: null }),
  openGarmentEdit: (id) => set({ screen: "garmentEdit", editingGarmentId: id }),
}))
