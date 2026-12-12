---
title: "mlrd ~ Differences from DynamoDB"
description: "How mlrd differs from DynamoDB by design: architecture, consistency, capacity, numbers, TTL, security, and AWS features that don't translate."
layout: doc
---

# Differences from DynamoDB

DynamoDB is a proprietary AWS service: a black box.
mlrd is open-source software that implements the DynamoDB protocol on MySQL, which you run and can see into.
mlrd aims to work the same as DynamoDB for your application (see [Compatibility](/compatibility)), but some things are different by design, and some DynamoDB features don't translate to MySQL.

## Architecture

DynamoDB: every app instance calls one managed service.

```
┌────────────┐ ┌────────────┐       ┌────────────┐
│   app 1    │ │   app 2    │  ...  │   app N    │
└─────┬──────┘ └─────┬──────┘       └─────┬──────┘
      └──────────────┼────────────────────┘
                     │  DynamoDB API
           ┌─────────▼─────────┐
           │     DynamoDB      │
           └───────────────────┘
```

mlrd: one mlrd runs as a sidecar next to each app instance, and all of them share a sharded MySQL, such as [PlanetScale](https://planetscale.com/).

```
┌─ host 1 ───────┐ ┌─ host 2 ───────┐       ┌─ host N ───────┐
│ ┌─────┐ ┌────┐ │ │ ┌─────┐ ┌────┐ │       │ ┌─────┐ ┌────┐ │
│ │ app ├▶│mlrd│ │ │ │ app ├▶│mlrd│ │  ...  │ │ app ├▶│mlrd│ │
│ └─────┘ └─┬──┘ │ │ └─────┘ └─┬──┘ │       │ └─────┘ └─┬──┘ │
└───────────┼────┘ └───────────┼────┘       └───────────┼────┘
            └──────────────────┼────────────────────────┘
                               │  MySQL protocol
                    ┌──────────▼──────────┐
                    │ PlanetScale (router)│
                    └───┬─────┬─────┬─────┘
                        │     │     │
                   ┌────▼─┐ ┌─▼────┐ ┌▼─────┐
                   │MySQL │ │MySQL │ │MySQL │
                   │shard1│ │shard2│ │shardM│
                   └──────┘ └──────┘ └──────┘
```

Each app talks to its local mlrd with the DynamoDB API (no network hop), and mlrd talks to MySQL.
The app and mlrd scale together, and the shards scale separately.

* **You run it.** mlrd is a single Go binary. There's no AWS account, region, ARN, or IAM.
* **Stateless, scale out.** mlrd keeps no data. Run one mlrd or many behind a load balancer.
* **Sharding.** mlrd was designed from the start to scale out: many mlrd instances in front of a sharded MySQL, such as [PlanetScale](https://planetscale.com/). A single mlrd on a single MySQL instance also works, which is probably enough for most uses.
* **Two table modes.** In SQL mode, mlrd stores data in MySQL and needs no AWS access. In DDB mode, mlrd proxies requests to DynamoDB. Migration modes in between are planned.

## Your data is in MySQL

Each DynamoDB table is one MySQL (InnoDB) table:

| Column | Holds |
|--------|-------|
| `pk` | Partition key: `VARBINARY` for `S` and `B`, `DECIMAL` for `N` |
| `sk` | Sort key, if the table has one |
| `item` | The whole item as MySQL `JSON` |
| Generated columns | Global secondary index keys, extracted from `item` |

Because it's MySQL, you can read your data with SQL, back it up and replicate it with MySQL tools, and run it wherever MySQL runs.
Nothing is hidden or locked in.

## Tables

DynamoDB tables are created by API.
In mlrd, tables are usually defined in YAML config files that mlrd reads on startup:

```yaml
ddb:
  table_name: Albums
  primary_key:
    partition_key: "S,Artist"
    sort_key: "S,Title"
  indexes:
    Year:
      partition_key: "N,Year"
sql:
  hostname: "db.local:3306"
  password: "${MLRD_PASSWORD}"
```

mlrd creates the MySQL table and indexes if they don't exist.
CreateTable and DeleteTable are supported, but they're disabled unless a table admin is configured.
UpdateTable is not supported: edit the config file.

## Consistency

DynamoDB reads are eventually consistent by default, and reads on a global secondary index are _always_ eventually consistent.

mlrd reads from MySQL, so **every read is strongly consistent**, including Query on a global secondary index.
`ConsistentRead` is accepted and ignored.

Secondary indexes are MySQL indexes, so they're updated in the same transaction as the item.
There's no index propagation delay.

## Capacity and cost

DynamoDB charges for read and write capacity units, storage, and each index.
mlrd has none of that:

* No provisioned or on-demand capacity, and no capacity units
* `ConsumedCapacity` isn't returned
* No throttling by capacity; throughput is however much your MySQL can handle
* No hot-partition limits per partition key
* Indexes, strongly consistent reads, and larger items cost nothing extra in mlrd; they cost what they cost in MySQL

## Numbers

DynamoDB numbers have up to 38 digits of precision, from 1E-130 to 1E+126.

mlrd stores numbers in the item as exact strings, but compares them and does arithmetic with MySQL `DECIMAL(65,30)`: up to 35 integer digits and 30 decimal places.
Numeric partition and sort keys are stored as `DECIMAL(65,30)` by default, which can be changed per table.
Numbers that fit `DECIMAL(65,30)` behave the same as in DynamoDB; very large or very small numbers don't.

## Order of items

Query returns items in sort key order, the same as DynamoDB.

Scan in DynamoDB returns items in an unspecified (hash) order.
Scan in mlrd returns items in primary key order.
Applications shouldn't depend on either.

## Limits

mlrd starts with DynamoDB's limits, but they're just defaults.
Batch sizes, page sizes, key sizes, and request sizes can be changed per mlrd instance or per table.
There's no 400 KB item size limit: an item is bounded by the request size (16 MB by default).
See [Compatibility](/compatibility#limits) for the full list.

## TTL

| | DynamoDB | mlrd |
|-|----------|------|
| Enable | UpdateTimeToLive | Table config file |
| Deletes expired items | Usually within a few days | Every hour by default (configurable, down to 1 second) |
| Runs as | AWS background process | mlrd background job, coordinated so that many mlrd instances don't delete at the same time |

## Security

DynamoDB authenticates every request with AWS SigV4 and authorizes it with IAM.

mlrd doesn't use AWS credentials: it accepts any.
Secure mlrd the way you'd secure a database: on a private network, with TLS (supported), and with MySQL users and grants for mlrd's own access to MySQL.
Encryption at rest is whatever your MySQL provides.

## AWS features that don't translate

Many DynamoDB features are AWS services built around the table.
mlrd doesn't implement them because MySQL already has an equivalent:

| DynamoDB | With mlrd and MySQL |
|----------|---------------------|
| On-demand backups, point-in-time recovery | MySQL backups and binary logs |
| Export to S3, import from S3 | MySQL dump and load tools, or plain SQL |
| Global tables | MySQL replication |
| Streams, Kinesis streaming | MySQL binary log change data capture |
| Contributor Insights, CloudWatch metrics | mlrd OpenTelemetry metrics, MySQL Performance Schema |
| Tags, resource policies, IAM | Not applicable |
| Auto scaling, capacity modes | Not applicable: scale mlrd and MySQL |
| Deletion protection | MySQL grants |

When mlrd is configured with AWS access, requests it doesn't support are forwarded to DynamoDB.
Otherwise, they return an error.

## Extras

mlrd has a few things DynamoDB doesn't:

* **Read-only tables.** Make a table read-only at runtime over HTTP (`/table/{name}/read-only`), for maintenance or migration.
* **Status endpoint.** `GET /status` for health checks.
* **Metrics.** Per-table request, latency, and SQL metrics via OpenTelemetry.
* **Open source.** Read the code, fix a bug, run it anywhere.
