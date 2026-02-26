-- Initial schema for Mastra framework.
-- Currently, we rely on Mastra DB's built-in creation logic, but this file
-- serves as a custom application-level schema initialization if needed.

CREATE TABLE IF NOT EXISTS system_metadata (
    id SERIAL PRIMARY KEY,
    key VARCHAR(255) UNIQUE NOT NULL,
    value JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);
