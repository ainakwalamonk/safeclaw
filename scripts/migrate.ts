import fs from "fs";
import path from "path";
import pg from "pg";
import dotenv from "dotenv";

dotenv.config();

const { Client } = pg;

async function runMigrations() {
    const dbUrl = process.env.DATABASE_URL;
    if (!dbUrl) {
        console.error("DATABASE_URL is not set. Run ./setup.sh or set it in .env");
        process.exit(1);
    }
    const client = new Client({ connectionString: dbUrl });

    console.log("Connecting to database:", dbUrl.replace(/\/\/.*@/, "//*****@"));
    await client.connect();

    // Ensure migration tracking table exists
    await client.query(`
        CREATE TABLE IF NOT EXISTS _migrations (
            filename VARCHAR(255) PRIMARY KEY,
            applied_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
        )
    `);

    const migrationsDir = path.join(process.cwd(), "db", "migrations");
    if (!fs.existsSync(migrationsDir)) {
        console.log("No migrations directory found. Skipping.");
        await client.end();
        return;
    }

    const { rows: applied } = await client.query("SELECT filename FROM _migrations");
    const appliedSet = new Set(applied.map((r: { filename: string }) => r.filename));

    const files = fs.readdirSync(migrationsDir).sort();

    for (const file of files) {
        if (!file.endsWith(".sql")) continue;

        if (appliedSet.has(file)) {
            console.log(`Skipping (already applied): ${file}`);
            continue;
        }

        console.log(`Running migration: ${file}`);
        const sql = fs.readFileSync(path.join(migrationsDir, file), "utf8");
        try {
            await client.query("BEGIN");
            await client.query(sql);
            await client.query("INSERT INTO _migrations (filename) VALUES ($1)", [file]);
            await client.query("COMMIT");
            console.log(`Migration ${file} completed.`);
        } catch (err) {
            await client.query("ROLLBACK");
            console.error(`Error running migration ${file}:`, err);
            process.exit(1);
        }
    }

    console.log("All migrations completed successfully.");
    await client.end();
}

runMigrations().catch(err => {
    console.error("Migration failed:", err);
    process.exit(1);
});
