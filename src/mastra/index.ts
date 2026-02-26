import { Mastra } from "@mastra/core";
import { plannerAgent } from "../agents/planner/planner.js";
import { reviewerAgent } from "../agents/reviewer/reviewer.js";

export const mastra = new Mastra({
  agents: { plannerAgent, reviewerAgent },
});
