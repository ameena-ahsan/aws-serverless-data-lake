# Serverless Data Lake on AWS: CSV to Partitioned Parquet with Athena

An automated, serverless data lake pipeline on AWS. A CSV file uploaded to S3 triggers a Lambda function and a Step Functions workflow that cleans the data and rebuilds an analytics-ready, partitioned **Parquet** table with Amazon Athena. Failures are reported by email through SNS.

**Result:** the same queries scan up to **97.9% less data** on the Parquet table than on the raw CSV, with identical results.

![Architecture](architecture.png)

---

## Table of contents

1. [Overview](#overview)
2. [Architecture](#architecture)
3. [Tech stack](#tech-stack)
4. [Dataset](#dataset)
5. [Pipeline walkthrough](#pipeline-walkthrough)
6. [Results](#results)
7. [Design decisions](#design-decisions)
8. [Security](#security)
9. [Repository structure](#repository-structure)
10. [How to reproduce](#how-to-reproduce)
11. [Cost and cleanup](#cost-and-cleanup)
12. [Challenges and lessons learned](#challenges-and-lessons-learned)
13. [Future improvements](#future-improvements)
14. [Author](#author)

---

## Overview

**Problem.** Raw CSV files are slow and expensive to analyse with Athena, because Athena bills by the amount of data scanned and a CSV must be read in full even when a query needs only one or two columns.

**Solution.** Keep the original file untouched in a `raw/` layer. Convert it to compressed, columnar, partitioned Parquet in a `curated/` layer, and automate that conversion so that every new upload refreshes the curated data without manual work.

**What this project demonstrates**

- Data lake layering (raw and curated) on Amazon S3
- Schema-on-read with external tables in the Athena / Glue Data Catalog
- Data cleaning and type casting with SQL (`TRY_CAST`, `TRY(date_parse(...))`)
- Columnar storage (Parquet, Snappy) and partitioning by `year` and `month`
- Event-driven orchestration with S3 events, Lambda and Step Functions
- Failure notification with SNS and logging with CloudWatch
- Least-privilege IAM roles and a private, encrypted bucket

---

## Architecture

1. A CSV file is uploaded to `s3://<bucket>/raw/`.
2. An S3 event notification (prefix `raw/`, suffix `.csv`) invokes the **Lambda** function `start-pipeline`.
3. The Lambda function empties the `curated/` prefix (a CTAS target must be empty) and starts the **Step Functions** state machine `datalake-refresh`.
4. The state machine runs two **Athena** queries in order: `DROP TABLE` for the old curated table, then `CREATE TABLE AS SELECT` (CTAS), which writes cleaned, partitioned Parquet to `curated/`.
5. If any step fails, the state machine publishes a message to an **SNS** topic, which sends an email.
6. Analysts query `curated_retail` with Athena and scan far less data.

![Architecture diagram](architecture.png)

---

## Tech stack

| Layer | Service | Purpose |
|---|---|---|
| Storage | Amazon S3 | Raw and curated data lake layers |
| Query and transform | Amazon Athena (CTAS) | SQL analytics and CSV to Parquet conversion |
| Catalog | AWS Glue Data Catalog (through Athena) | Table definitions |
| Orchestration | AWS Step Functions | Runs the drop and create steps with error handling |
| Compute | AWS Lambda (Python 3.12, boto3) | Reacts to uploads and starts the workflow |
| Alerting | Amazon SNS | Email on pipeline failure |
| Monitoring | Amazon CloudWatch Logs | Lambda logs and execution history |
| Security | AWS IAM | Separate least-privilege roles |

---

## Dataset

**Online Retail II**: transactions of a UK-based online retailer between December 2009 and December 2011 (downloaded from Kaggle).

- 1,067,371 rows, about 90 MB as CSV
- 8 columns: `Invoice`, `StockCode`, `Description`, `Quantity`, `InvoiceDate`, `Price`, `Customer ID`, `Country`

The data file is not included in this repository. Download it from Kaggle and upload it to the `raw/` prefix of your own bucket.

---

## Pipeline walkthrough

### 1. S3 data lake structure

A private bucket with three prefixes: `raw/` (original CSV), `curated/` (Parquet) and `athena-results/` (Athena query output). Public access is blocked and default encryption is on.

![S3 bucket structure](screenshots/01-s3-bucket-structure.png)

### 2. Raw table (schema-on-read)

An external table over the CSV file, with every column kept as a string so that nothing is lost at the raw layer. See [`sql/02_create_raw_table.sql`](sql/02_create_raw_table.sql).

![Raw table created](screenshots/02-athena-raw-table-created.png)

![Raw data preview](screenshots/03-raw-data-preview.png)

### 3. Baseline queries on the raw CSV

Two analytical queries were run on the raw table to record the amount of data scanned: rows per country and total revenue. See [`sql/03_raw_queries.sql`](sql/03_raw_queries.sql).

![Raw country count](screenshots/04-raw-country-count.png)

![Raw revenue](screenshots/05-raw-revenue.png)

### 4. Clean and convert to partitioned Parquet (CTAS)

One CTAS statement casts types, parses dates, removes rows with invalid dates, adds `year` and `month` columns and writes Snappy-compressed Parquet partitioned by `year` and `month`. See [`sql/04_ctas_curated.sql`](sql/04_ctas_curated.sql).

![CTAS completed](screenshots/06-ctas-curated-created.png)

![Curated partitions in S3](screenshots/07-s3-curated-partitions.png)

The curated table contains **1,067,371 rows**, the same as the raw table, so no rows were lost.

### 5. The same queries on the curated table

See [`sql/05_curated_queries.sql`](sql/05_curated_queries.sql).

![Curated country count](screenshots/08-curated-country-count.png)

![Curated revenue](screenshots/09-curated-revenue.png)

### 6. Automation with Lambda and Step Functions

The Lambda function ([`lambda/start_pipeline.py`](lambda/start_pipeline.py)) starts the Step Functions workflow ([`stepfunctions/state_machine.json`](stepfunctions/state_machine.json)) whenever a new CSV lands in `raw/`.

![Lambda configuration](screenshots/10-lambda-function.png)

![S3 event notification](screenshots/11-s3-event-notification.png)

![Successful state machine execution](screenshots/12-state-machine-success.png)

### 7. Failure alerting and monitoring

The `Catch` blocks route any error to an SNS topic that emails the owner. Lambda logs go to CloudWatch.

![Failed execution and alert email](screenshots/13-failure-alert.png)

![CloudWatch logs](screenshots/14-cloudwatch-logs.png)

---

## Results

Identical query results, much less data scanned:

| Query | Raw CSV scanned | Curated Parquet scanned | Reduction |
|---|---|---|---|
| Rows per country | 90.46 MB | 29.48 MB | **67.4%** |
| Total revenue | 90.46 MB | 1.91 MB | **97.9%** |

Converting the CSV to partitioned Parquet with Athena CTAS reduced the data scanned by 67.4% for the country count query and by 97.9% for the revenue query, with identical results.

Why the gain differs by query: the revenue query reads only two numeric columns, which compress very well in Parquet, while the country query reads a text column, which compresses less. Queries that filter on `year` and `month` read only the matching partitions.

---

## Design decisions

- **Parquet instead of CSV.** Columnar storage lets Athena read only the columns a query needs, and compression shrinks the files.
- **Partition by year and month.** Date filters read only the relevant folders (partition pruning).
- **Raw layer kept untouched.** The original file is never modified, so the curated layer can always be rebuilt.
- **Strings in the raw table, typed columns in the curated table.** Casting with `TRY_CAST` and `TRY(date_parse(...))` turns bad values into NULL instead of failing the whole query.
- **Athena CTAS instead of a Glue job.** This project was built on a free-tier AWS account where Glue was not available, so the transformation is done in SQL with Athena. It keeps the pipeline fully serverless, with no cluster to manage. For larger data or more complex transformations, AWS Glue with PySpark would be the next step.
- **Full refresh on every upload.** The Lambda function clears `curated/` and the workflow drops and recreates the table. This is simple and reliable for a dataset of this size.

---

## Security

- The bucket is private, with **Block Public Access** on and default encryption enabled.
- Lambda and Step Functions use **separate IAM roles with least-privilege policies** (see [`iam/`](iam/)). The Lambda role can only list the bucket, delete objects under `curated/` and start one specific state machine.
- No credentials, account IDs or real ARNs are stored in this repository. Replace the `YOUR-...` placeholders with your own values.

---

## Repository structure

```
.
├── README.md
├── architecture.png
├── sql/
│   ├── 01_create_database.sql
│   ├── 02_create_raw_table.sql
│   ├── 03_raw_queries.sql
│   ├── 04_ctas_curated.sql
│   └── 05_curated_queries.sql
├── lambda/
│   └── start_pipeline.py
├── stepfunctions/
│   └── state_machine.json
├── iam/
│   ├── lambda_policy.json
│   └── state_machine_policy.json
├── screenshots/
└── .gitignore
```

---

## How to reproduce

1. **Create a bucket** with Block Public Access on, and the prefixes `raw/`, `curated/` and `athena-results/`.
2. **Set the Athena query result location** to `s3://YOUR-BUCKET-NAME/athena-results/`.
3. **Run the SQL files** [`01`](sql/01_create_database.sql) and [`02`](sql/02_create_raw_table.sql) in Athena (replace `YOUR-BUCKET-NAME`).
4. **Upload the extracted CSV** (not the zip file) to `raw/`, then run [`03`](sql/03_raw_queries.sql) to record the baseline.
5. **Run [`04`](sql/04_ctas_curated.sql)** to build the curated Parquet table, then [`05`](sql/05_curated_queries.sql) to compare.
6. **Create an SNS topic** and confirm an email subscription.
7. **Create the state machine** from [`stepfunctions/state_machine.json`](stepfunctions/state_machine.json) and attach [`iam/state_machine_policy.json`](iam/state_machine_policy.json) to its role.
8. **Create the Lambda function** from [`lambda/start_pipeline.py`](lambda/start_pipeline.py) (Python 3.12, timeout 1 minute) with the environment variables `BUCKET` and `STATE_MACHINE_ARN`, and attach [`iam/lambda_policy.json`](iam/lambda_policy.json) to its role.
9. **Add an S3 event notification** on `raw/` with suffix `.csv` that invokes the Lambda function.
10. **Upload the CSV again** and watch the Step Functions execution rebuild the curated table.

---

## Cost and cleanup

Athena, Lambda, Step Functions and SNS usage for this project is very small. Athena charges by data scanned, which is the cost this project reduces. To avoid any ongoing cost after testing:

- Remove the S3 event notification
- Delete the Lambda function, the state machine and the SNS topic
- `DROP TABLE` the raw and curated tables and `DROP DATABASE datalake_db`
- Empty and delete the bucket (including the `athena-results/` prefix)

---

## Challenges and lessons learned

- **Uploaded a zip file instead of the CSV.** Athena read the compressed bytes as text and returned unreadable characters and empty dates. The fix was to upload the extracted CSV. I now check the file type and preview the data before building on top of it.
- **Date format mismatch.** The CTAS initially produced zero rows because the date format in `date_parse` did not match the data. A preview query with `TRY(date_parse(...))` exposed it. Validating a transformation on a small sample first saves time.
- **CTAS needs an empty location.** Re-running the pipeline failed until the Lambda function cleared the `curated/` prefix before the workflow ran.
- **Concurrent runs.** Two executions at the same time interfere with each other because they share the same target location. A production version should serialise runs or write each run to a unique path.

---

## Future improvements

- Use **AWS Glue** (crawler and PySpark ETL job) for larger datasets and richer transformations
- Switch from full refresh to **incremental loads** (`INSERT INTO` with partitions)
- Add **data quality checks** (row counts, null checks) as a workflow step
- Add a **QuickSight dashboard** on top of the curated table
- Define the infrastructure as code with **AWS SAM or CloudFormation**
- Run the pipeline on a **schedule** with Amazon EventBridge

---

## Author

**Ameena Ahsan**: aspiring Data Engineer focused on AWS.

- LinkedIn: [linkedin.com/in/ameena-ahsan-11960b454](https://www.linkedin.com/in/ameena-ahsan-11960b454)
- GitHub: [github.com/ameena-ahsan](https://github.com/ameena-ahsan)
