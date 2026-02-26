import { createOpenAI } from "@ai-sdk/openai";

const baseURL = process.env.AI_BASE_URL;
const apiKey = process.env.AI_API_KEY;
const modelId = process.env.MODEL_ID;

if (!baseURL || !apiKey || !modelId) {
    throw new Error(
        "Missing AI config. Run ./setup.sh or set AI_BASE_URL, AI_API_KEY, MODEL_ID in .env"
    );
}

const provider = createOpenAI({ baseURL, apiKey });

export const model = provider(modelId);
