import { openDB, type IDBPDatabase } from "idb"
import type { BodyProfile, Garment } from "../types.ts"

type FittingDB = {
  bodyProfile: {
    key: string
    value: BodyProfile
  }
  garments: {
    key: string
    value: Garment
  }
}

const DB_NAME = "fitting-room"
const PROFILE_KEY = "self"
const DB_VERSION = 2

let dbPromise: Promise<IDBPDatabase<FittingDB>> | null = null

function getDb() {
  if (!dbPromise) {
    dbPromise = openDB<FittingDB>(DB_NAME, DB_VERSION, {
      upgrade(db, oldVersion) {
        if (oldVersion < 1 && !db.objectStoreNames.contains("bodyProfile")) {
          db.createObjectStore("bodyProfile")
        }
        if (oldVersion < 2 && !db.objectStoreNames.contains("garments")) {
          db.createObjectStore("garments", { keyPath: "id" })
        }
      },
    })
  }
  return dbPromise
}

export async function getBodyProfile(): Promise<BodyProfile | null> {
  const db = await getDb()
  const profile = await db.get("bodyProfile", PROFILE_KEY)
  return profile ?? null
}

export async function saveBodyProfile(profile: BodyProfile): Promise<void> {
  const db = await getDb()
  await db.put("bodyProfile", profile, PROFILE_KEY)
}

function normalizeGarment(garment: Garment): Garment {
  return {
    ...garment,
    sideImage: garment.sideImage ?? null,
    backImage: garment.backImage ?? null,
    sizeChartImage: garment.sizeChartImage ?? null,
  }
}

export async function listGarments(): Promise<Garment[]> {
  const db = await getDb()
  const garments = await db.getAll("garments")
  return garments.map(normalizeGarment).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
}

export async function getGarment(id: string): Promise<Garment | null> {
  const db = await getDb()
  const garment = await db.get("garments", id)
  return garment ? normalizeGarment(garment) : null
}

export async function saveGarment(garment: Garment): Promise<void> {
  const db = await getDb()
  await db.put("garments", garment)
}

export async function deleteGarment(id: string): Promise<void> {
  const db = await getDb()
  await db.delete("garments", id)
}
