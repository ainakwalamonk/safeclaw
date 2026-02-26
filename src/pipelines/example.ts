import { planTask } from "./tasks/plan-task.js";
import { reviewTask } from "./tasks/review-task.js";

/**
 * An example pipeline chaining two Trigger.dev tasks that use Mastra Agents.
 */
export async function runExamplePipeline(prompt: string) {
    console.log("Starting Pipeline for prompt:", prompt.substring(0, 50) + "...");

    // Step 1: Trigger the plan task
    const planResult = await planTask.triggerAndWait({ prompt });
    if (!planResult.ok) {
        throw new Error(`Plan task failed`);
    }

    console.log("Plan generated. Passing to reviewer...");

    // Step 2: Pass result to reviewer task
    const reviewResult = await reviewTask.triggerAndWait({ plan: planResult.output });
    if (!reviewResult.ok) {
        throw new Error(`Review task failed`);
    }

    return {
        plan: planResult.output,
        review: reviewResult.output,
        runIdPlan: planResult.id,
        runIdReview: reviewResult.id
    };
}
