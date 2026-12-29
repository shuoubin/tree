-- 「树枝」 stores the complete local state as one JSONB document.
-- Keep this in sync with PostgresStore.schemaSQL in Sources/ShuzhiCore/PostgresStore.swift.
CREATE TABLE IF NOT EXISTS tree_state (
    id smallint PRIMARY KEY CHECK (id = 1),
    payload jsonb NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE VIEW tree_tasks AS
SELECT
    (t->>'title') AS title,
    COALESCE((t->>'completedPomodoros')::int, 0) AS completed_branches,
    COALESCE((t->>'estimatedPomodoros')::int, 0) AS estimated_branches,
    (t->>'isCompleted')::boolean AS is_completed,
    (t->>'minutesPerBranch')::int AS minutes_per_branch
FROM tree_state, jsonb_array_elements(tree_state.payload->'tasks') AS t
WHERE tree_state.id = 1;

CREATE OR REPLACE VIEW tree_records AS
SELECT
    (r->>'taskTitle') AS task_title,
    (r->>'actualSeconds')::int AS actual_seconds,
    (r->>'completed')::boolean AS completed,
    to_timestamp((r->>'endedAt')::double precision) AS ended_at
FROM tree_state, jsonb_array_elements(tree_state.payload->'records') AS r
WHERE tree_state.id = 1;

CREATE OR REPLACE VIEW tree_notes AS
SELECT
    (n->>'title') AS title,
    (n->>'kind') AS kind,
    (n->>'mood') AS mood,
    COALESCE((n->>'isPinned')::boolean, false) AS is_pinned,
    COALESCE((n->>'isTrashed')::boolean, false) AS is_trashed,
    to_timestamp((n->>'entryDate')::double precision) AS entry_date,
    to_timestamp((n->>'updatedAt')::double precision) AS updated_at
FROM tree_state, jsonb_array_elements(COALESCE(tree_state.payload->'notes', '[]'::jsonb)) AS n
WHERE tree_state.id = 1;
