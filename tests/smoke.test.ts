import { describe, it, expect } from "vitest";
import dotenv from "dotenv";

dotenv.config();

describe("Smoke Tests", () => {
    it("should have AI configuration in environment", () => {
        expect(process.env.AI_BASE_URL).toBeDefined();
        expect(process.env.AI_API_KEY).toBeDefined();
        expect(process.env.MODEL_ID).toBeDefined();
    });

    it("should have a DATABASE_URL for Mastra", () => {
        expect(process.env.DATABASE_URL).toBeDefined();
    });

    it("should export an initialized model provider", async () => {
        // Dynamic import to verify it doesn't throw on startup
        const { model } = await import("../src/config/model.js");
        expect(model).toBeDefined();
    });

    it("should export Mastra instance without crashing", async () => {
        const { mastra } = await import("../src/mastra/index.js");
        expect(mastra).toBeDefined();

        const planner = mastra.getAgent("plannerAgent");
        const reviewer = mastra.getAgent("reviewerAgent");

        expect(planner).toBeDefined();
        expect(reviewer).toBeDefined();
    });
});
