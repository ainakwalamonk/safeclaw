import { task, logger } from "@trigger.dev/sdk/v3";
import { mastra } from "../../mastra/index.js";

export const planTask = task({
    id: "plan-task",
    retry: { maxAttempts: 3, minTimeoutInMs: 1000, factor: 2 },
    run: async (payload: { prompt: string }) => {
        logger.info(`Running Planner Task with prompt length: ${payload.prompt.length}`);
        const planner = mastra.getAgent("plannerAgent");

        try {
            const response = await planner.generate(`Plan this objective:\n${payload.prompt}`);
            return response.text;
        } catch (error: unknown) {
            logger.error("Planner failed", { error: error instanceof Error ? error.message : String(error) });
            throw error;
        }
    },
});
