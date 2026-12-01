CREATE SCHEMA IF NOT EXISTS economics;

CREATE TABLE IF NOT EXISTS economics.indicators (
    country_code VARCHAR(3) NOT NULL,
    country_name TEXT NOT NULL,
    indicator_code TEXT NOT NULL,
    indicator_name TEXT NOT NULL,
    year SMALLINT NOT NULL,
    value DOUBLE PRECISION,
    PRIMARY KEY (country_code, indicator_code, year)
);

COMMENT ON TABLE economics.indicators IS
    'Annual economic indicators from the World Bank Indicators API';
COMMENT ON COLUMN economics.indicators.value IS
    'Indicator value in its documented units; NULL means the value is unavailable';
