import { defineConfig, devices } from "@playwright/test";

/** `pnpm test` builds both first: the page as it is, and the page as it will be after the release. */
export const port = 8431;
export const samplePort = 8432;

const server = (dir: string, serverPort: number) => ({
  command: `node tests/serve.ts ${dir} ${serverPort}`,
  url: `http://localhost:${serverPort}`,
  reuseExistingServer: false,
});

export default defineConfig({
  testDir: "tests",
  fullyParallel: true,
  workers: 3,
  reporter: "list",
  use: { baseURL: `http://localhost:${port}` },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"], viewport: { width: 1440, height: 1000 } } },
    { name: "webkit", use: { ...devices["Desktop Safari"], viewport: { width: 1440, height: 1000 } } },
  ],
  webServer: [server("dist", port), server("dist-sample", samplePort)],
});
