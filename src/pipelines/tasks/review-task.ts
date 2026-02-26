import { task, logger } from "@trigger.dev/sdk/v3";
import { mastra } from "../../mastra/index.js";

export const reviewTask = task({
    id: "review-task",
    retry: { maxAttempts: 3, minTimeoutInMs: 1000, factor: 2 },
    run: async (payload: { plan: string }) => {
        logger.info(`Running Reviewer Task on plan length: ${payload.plan.length}`);
        const reviewer = mastra.getAgent("reviewerAgent");

        try {
            // Provide the generated plan to the reviewer to critique.
            const response = await reviewer.generate(`Review this technical plan:\n${payload.plan}`);
            return response.text;
        } catch (error: unknown) {
            logger.error("Reviewer failed", { error: error instanceof Error ? error.message : String(error) });
            throw error;
        }
    },
});
