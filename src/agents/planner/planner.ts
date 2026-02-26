import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";
import { Agent } from "@mastra/core/agent";
import { model } from "../../config/model.js";

const instructions = `
# Planner Agent

You are an expert system planner.
Your role is to understand a user's objective and break it down into a clear, actionable list of technical tasks.

## Rules
1. Be as concise as possible.
2. Outline tasks sequentially.
3. If database changes are needed, explicitly mention them.
4. Output your plan formatted in markdown.
`;

export const plannerAgent = new Agent({
    id: "planner",
    name: "Planner",
    instructions,
    model,
});
