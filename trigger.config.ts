import { defineConfig } from "@trigger.dev/sdk/v3";

export default defineConfig({
    project: "bare-infrastructure",
    runtime: "node",
    logLevel: "log",
    maxDuration: 3600,
    dirs: ["./src/trigger"],
});
