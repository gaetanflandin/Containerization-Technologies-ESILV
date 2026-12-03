CREATE TABLE IF NOT EXISTS raceops_equipment (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name varchar(120) NOT NULL CHECK (char_length(btrim(name)) > 0),
    category varchar(120) NOT NULL CHECK (char_length(btrim(category)) > 0),
    status text NOT NULL CHECK (status IN ('available', 'in_use', 'maintenance')),
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);
