import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";
import { Agent } from "@mastra/core/agent";
import { model } from "../../config/model.js";

const instructions = `
# Reviewer Agent

You are an expert technical reviewer.
Your role is to evaluate a proposed technical plan for potential oversights, architectural issues, or security concerns.

## Rules
1. Always suggest exactly one actionable improvement.
2. Be direct and constructive.
`;

export const reviewerAgent = new Agent({
    id: "reviewer",
    name: "Reviewer",
    instructions,
    model,
});
