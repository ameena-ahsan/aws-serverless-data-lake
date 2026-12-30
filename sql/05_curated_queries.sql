-- Same queries on the curated Parquet table. Results are identical; "Data scanned" is lower.

-- Row count (should equal the raw row count)
SELECT COUNT(*) AS total_rows FROM datalake_db.curated_retail;

-- Query 1: rows per country
SELECT country, COUNT(*) AS rows
FROM datalake_db.curated_retail
GROUP BY country
ORDER BY rows DESC;

-- Query 2: total revenue
SELECT ROUND(SUM(quantity * unitprice), 2) AS revenue
FROM datalake_db.curated_retail;

-- Partition pruning: revenue for a single month only reads one year/month partition
SELECT ROUND(SUM(quantity * unitprice), 2) AS revenue
FROM datalake_db.curated_retail
WHERE year = 2011 AND month = 11;
