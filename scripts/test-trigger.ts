import dotenv from "dotenv";
dotenv.config();

const apiUrl = process.env.TRIGGER_API_URL || "http://localhost:3040";
const secretKey = process.env.TRIGGER_SECRET_KEY;

if (!secretKey) {
    console.error("TRIGGER_SECRET_KEY is not set in .env");
    process.exit(1);
}

async function triggerDummyTask() {
    console.log(`Triggering dummy-task on ${apiUrl} ...`);

    const res = await fetch(`${apiUrl}/api/v1/tasks/dummy-task/trigger`, {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${secretKey}`,
        },
        body: JSON.stringify({ payload: { message: "setup verification" } }),
    });

    if (!res.ok) {
        const text = await res.text();
        console.error(`Failed to trigger task: ${res.status} ${text}`);
        process.exit(1);
    }

    const data = await res.json();
    console.log("Task triggered:", data.id || data);

    // Poll for completion
    const runId = data.id;
    if (!runId) {
        console.log("Task triggered successfully (no run ID to poll).");
        return;
    }

    console.log("Waiting for completion ...");
    for (let i = 0; i < 30; i++) {
        await new Promise((r) => setTimeout(r, 2000));

        const poll = await fetch(`${apiUrl}/api/v3/runs/${runId}`, {
            headers: { Authorization: `Bearer ${secretKey}` },
        });

        if (!poll.ok) continue;

        const run = await poll.json();
        const status = run.status;
        console.log(`  Status: ${status}`);

        if (status === "COMPLETED") {
            console.log("Dummy task completed successfully.");
            console.log("Output:", JSON.stringify(run.output, null, 2));
            return;
        }

        if (status === "FAILED" || status === "CANCELED" || status === "SYSTEM_FAILURE") {
            console.error(`Task ${status}.`);
            process.exit(1);
        }
    }

    console.error("Timed out waiting for task to complete.");
    process.exit(1);
}

triggerDummyTask();
