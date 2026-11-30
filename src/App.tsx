import { BodyScreen } from "./features/body/BodyScreen.tsx"
import { GarmentEditScreen } from "./features/garment/GarmentEditScreen.tsx"
import { GarmentListScreen } from "./features/garment/GarmentListScreen.tsx"
import { HomeScreen } from "./features/home/HomeScreen.tsx"
import { MeasurementScreen } from "./features/measurement/MeasurementScreen.tsx"
import { TryOnScreen } from "./features/tryon/TryOnScreen.tsx"
import { useAppStore } from "./store/appStore.ts"

function App() {
  const screen = useAppStore((state) => state.screen)
  const cameraScreen = screen === "measure" || screen === "tryon"

  return (
    <div className={cameraScreen ? "app-shell app-shell-camera" : "app-shell"}>
      {screen === "home" ? <HomeScreen /> : null}
      {screen === "body" ? <BodyScreen /> : null}
      {screen === "measure" ? <MeasurementScreen /> : null}
      {screen === "garments" ? <GarmentListScreen /> : null}
      {screen === "garmentEdit" ? <GarmentEditScreen /> : null}
      {screen === "tryon" ? <TryOnScreen /> : null}
    </div>
  )
}

export default App
