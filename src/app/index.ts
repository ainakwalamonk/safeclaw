import dotenv from "dotenv";
dotenv.config();

import express from "express";
import { runExamplePipeline } from "../pipelines/example.js";

const app = express();
app.use(express.json());

app.get("/health", (req, res) => {
  res.json({ status: "ok", timestamp: new Date().toISOString() });
});

app.post("/pipeline", async (req, res) => {
  try {
    const { prompt } = req.body;
    if (!prompt) {
      return res.status(400).json({ error: "Missing 'prompt' in request body" });
    }

    // This invokes the trigger.dev wrapped module
    const result = await runExamplePipeline(prompt);
    res.json({ success: true, ...result });

  } catch (error: unknown) {
    console.error("Pipeline error:", error);
    const message = error instanceof Error ? error.message : "Internal server error";
    res.status(500).json({ error: message });
  }
});

const PORT = process.env.PORT || 3000;
app.listen(PORT, () => {
  console.log(`🚀 Bare Infrastructure Server running on port ${PORT}`);
});
