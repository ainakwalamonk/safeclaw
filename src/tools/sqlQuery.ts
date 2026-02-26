import { createTool } from "@mastra/core/tools";
import { z } from "zod";
import pg from "pg";

const FORBIDDEN_PATTERN = /\b(INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|TRUNCATE|GRANT|REVOKE)\b/i;

let pool: pg.Pool | null = null;

function getPool(): pg.Pool {
    if (!pool) {
        const dbUrl = process.env.DATABASE_URL;
        if (!dbUrl) throw new Error("DATABASE_URL is not set.");
        pool = new pg.Pool({ connectionString: dbUrl, max: 5 });
    }
    return pool;
}

export const sqlQuery = createTool({
    id: "sqlQuery",
    description: "Executes a read-only SQL query against the database. Rejects any write operations.",
    inputSchema: z.object({
        query: z.string().describe("A SELECT query to execute."),
    }),
    execute: async ({ query }) => {
        if (FORBIDDEN_PATTERN.test(query)) {
            return { error: "Only read-only (SELECT) queries are allowed." };
        }

        const client = await getPool().connect();
        try {
            await client.query("SET TRANSACTION READ ONLY");
            const res = await client.query(query);
            return {
                rows: res.rows,
                rowCount: res.rowCount,
            };
        } catch (e: unknown) {
            return { error: e instanceof Error ? e.message : String(e) };
        } finally {
            client.release();
        }
    },
});
