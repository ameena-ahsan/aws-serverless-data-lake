-- Curated layer: clean the data, cast types and write partitioned Parquet (Athena CTAS).
-- The target location (s3://YOUR-BUCKET-NAME/curated/) must be empty before running.
CREATE TABLE datalake_db.curated_retail
WITH (
  format = 'PARQUET',
  parquet_compression = 'SNAPPY',
  external_location = 's3://YOUR-BUCKET-NAME/curated/',
  partitioned_by = ARRAY['year', 'month']
) AS
SELECT
  invoiceno,
  stockcode,
  description,
  TRY_CAST(quantity AS integer)  AS quantity,
  d                              AS invoicedate,
  TRY_CAST(unitprice AS double)  AS unitprice,
  customerid,
  country,
  year(d)  AS year,
  month(d) AS month
FROM (
  SELECT *, TRY(date_parse(invoicedate, '%Y-%m-%d %H:%i:%s')) AS d
  FROM datalake_db.raw_retail
)
WHERE d IS NOT NULL;
