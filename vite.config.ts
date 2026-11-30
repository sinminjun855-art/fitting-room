import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import react from "@vitejs/plugin-react"
import { generate } from "selfsigned"
import { defineConfig, loadEnv, type ServerOptions } from "vite"
import { decartApi } from "./server/decartPlugin.ts"
import { tryOnApi } from "./server/tryOnPlugin.ts"

function lanIps() {
  const ips = new Set(["127.0.0.1"])
  for (const entries of Object.values(os.networkInterfaces())) {
    for (const entry of entries ?? []) {
      if (entry.family === "IPv4" && !entry.internal) ips.add(entry.address)
    }
  }
  return [...ips]
}

async function httpsOptions(): Promise<NonNullable<ServerOptions["https"]>> {
  const ips = lanIps()
  const dir = path.resolve(".cert")
  const stamp = ips.join(",")
  const stampFile = path.join(dir, "ips.txt")
  const certFile = path.join(dir, "cert.pem")
  const keyFile = path.join(dir, "key.pem")
  if (
    fs.existsSync(stampFile) &&
    fs.readFileSync(stampFile, "utf8") === stamp &&
    fs.existsSync(certFile) &&
    fs.existsSync(keyFile)
  ) {
    return {
      cert: fs.readFileSync(certFile),
      key: fs.readFileSync(keyFile),
    }
  }

  const pems = await generate([{ name: "commonName", value: "fitting-room" }], {
    algorithm: "sha256",
    keySize: 2048,
    extensions: [
      {
        name: "subjectAltName",
        altNames: [
          { type: 2, value: "localhost" },
          ...ips.map((ip) => ({ type: 7 as const, ip })),
        ],
      },
    ],
  })
  fs.mkdirSync(dir, { recursive: true })
  fs.writeFileSync(certFile, pems.cert)
  fs.writeFileSync(keyFile, pems.private)
  fs.writeFileSync(stampFile, stamp)
  return { cert: pems.cert, key: pems.private }
}

export default defineConfig(async ({ mode }) => ({
  plugins: [
    react(),
    tryOnApi(loadEnv(mode, process.cwd(), "").FASHN_API_KEY),
    decartApi(loadEnv(mode, process.cwd(), "").DECART_API_KEY),
  ],
  server: {
    host: true,
    port: 5173,
    strictPort: true,
    https: await httpsOptions(),
  },
}))
