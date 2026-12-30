-- Baseline queries on the raw CSV table (note "Data scanned" for each one)

-- Preview
SELECT * FROM datalake_db.raw_retail LIMIT 10;

-- Row count
SELECT COUNT(*) AS total_rows FROM datalake_db.raw_retail;

-- Date format check
SELECT invoicedate,
       TRY(date_parse(invoicedate, '%Y-%m-%d %H:%i:%s')) AS parsed
FROM datalake_db.raw_retail
LIMIT 5;

-- Query 1: rows per country
SELECT country, COUNT(*) AS rows
FROM datalake_db.raw_retail
GROUP BY country
ORDER BY rows DESC;

-- Query 2: total revenue
SELECT ROUND(SUM(TRY_CAST(quantity AS integer) * TRY_CAST(unitprice AS double)), 2) AS revenue
FROM datalake_db.raw_retail;
