import { task, logger } from "@trigger.dev/sdk/v3";

export const dummyTask = task({
    id: "dummy-task",
    retry: { maxAttempts: 1 },
    run: async (payload: { message?: string }) => {
        const msg = payload.message || "hello from dummy";
        logger.info(`Dummy task running: ${msg}`);
        return { ok: true, message: msg, ranAt: new Date().toISOString() };
    },
});
