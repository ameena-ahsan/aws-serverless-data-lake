-- Raw layer: external table over the original CSV file in s3://YOUR-BUCKET-NAME/raw/
-- All columns are kept as strings so that nothing is lost at the raw layer.
CREATE EXTERNAL TABLE datalake_db.raw_retail (
  invoiceno   string,
  stockcode   string,
  description string,
  quantity    string,
  invoicedate string,
  unitprice   string,
  customerid  string,
  country     string
)
ROW FORMAT SERDE 'org.apache.hadoop.hive.serde2.OpenCSVSerde'
LOCATION 's3://YOUR-BUCKET-NAME/raw/'
TBLPROPERTIES ('skip.header.line.count'='1');
