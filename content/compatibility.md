---
title: "mlrd ~ DynamoDB Compatibility"
description: "Which DynamoDB requests, parameters, expressions, data types, and limits mlrd supports."
layout: doc
---

# DynamoDB Compatibility

mlrd implements the DynamoDB wire protocol on MySQL.
An application using an AWS SDK or the AWS CLI talks to mlrd as if it were DynamoDB: change the endpoint, keep the code.

mlrd aims to match DynamoDB as closely as possible, and it focuses first on the **data plane**: the classic item API (GetItem, PutItem, UpdateItem, DeleteItem, Query, Scan, and batches).
Many DynamoDB features are AWS services more than database features, and some have no equivalent in mlrd.
Those are covered in [Differences](/differences).

> mlrd is brand-new and not yet production-ready.
> This page describes mlrd as of December 2026.

## Connecting

mlrd listens on port `7999` and speaks the same JSON-over-HTTP protocol as DynamoDB (`X-Amz-Target: DynamoDB_20120810.<Operation>`).
Point your SDK at mlrd with any region and any static credentials.
For example, in Go with AWS SDK v2:

```go
opts := dynamodb.Options{
    Region:       "local",
    Credentials:  credentials.NewStaticCredentialsProvider("local", "local", "local"),
    BaseEndpoint: aws.String("http://10.0.0.1:7999"),

    DisableValidateResponseChecksum: true,
}

client := dynamodb.New(opts)
```

## Requests

### Data plane

| Request | mlrd | Notes |
|---------|------|-------|
| GetItem | ✅ | |
| PutItem | ✅ | |
| UpdateItem | ✅ | |
| DeleteItem | ✅ | |
| Query | ✅ | Tables and global secondary indexes |
| Scan | ✅ | Parallel scan (`Segment`, `TotalSegments`) not yet supported |
| BatchGetItem | ✅ | |
| BatchWriteItem | ✅ | |
| TransactGetItems | Planned | |
| TransactWriteItems | Planned | |
| ExecuteStatement, BatchExecuteStatement, ExecuteTransaction | ❌ | PartiQL is not supported |

### Control plane

| Request | mlrd | Notes |
|---------|------|-------|
| CreateTable | ✅ | Optional; must be enabled. Usually tables are defined in mlrd config files. |
| DescribeTable | ✅ | |
| DeleteTable | ✅ | Optional; must be enabled |
| ListTables | ✅ | |
| UpdateTable | ❌ | Change the table config file instead |
| UpdateTimeToLive, DescribeTimeToLive | ❌ | TTL is supported, but set in the table config file |

All other DynamoDB requests (backups, exports and imports, global tables, Kinesis streaming, Contributor Insights, tags, resource policies, and so on) are not supported because they're AWS services, not data access.
See [Differences](/differences) for their MySQL equivalents.

## Expressions

mlrd supports every DynamoDB expression type, with expression attribute names (`#name`) and values (`:value`):

| Request | Condition | Filter | Key condition | Projection | Update |
|---------|:---------:|:------:|:-------------:|:----------:|:------:|
| GetItem | | | | ✅ | |
| BatchGetItem | | | | ✅ | |
| Query | | ✅ | ✅ | ✅ | |
| Scan | | ✅ | | ✅ | |
| PutItem | ✅ | | | | |
| UpdateItem | ✅ | | | | ✅ |
| DeleteItem | ✅ | | | | |

Conditions and filters support every comparator (`=`, `<>`, `<`, `<=`, `>`, `>=`), `BETWEEN`, `IN`, `AND`, `OR`, `NOT`, and parentheses.

Functions:

* `attribute_exists`
* `attribute_not_exists`
* `attribute_type`
* `begins_with`
* `contains`
* `size`
* `if_not_exists` (update)
* `list_append` (update)

Update expressions support `SET` (including `+` and `-` arithmetic), `REMOVE`, `ADD`, and `DELETE`, on top-level and nested paths (`a.b[2].c`).

### Legacy parameters

The legacy (pre-expression) parameters are supported and translated to expressions:

| Legacy parameter | Expression equivalent |
|------------------|-----------------------|
| `AttributesToGet` | `ProjectionExpression` |
| `AttributeUpdates` | `UpdateExpression` |
| `Expected` | `ConditionExpression` |
| `KeyConditions` | `KeyConditionExpression` |
| `QueryFilter`, `ScanFilter` | `FilterExpression` |
| `ConditionalOperator` | `AND` / `OR` in the expression |

New code should use expressions.

## Return values

| Request | `NONE` | `ALL_OLD` | `ALL_NEW` | `UPDATED_OLD` | `UPDATED_NEW` |
|---------|:------:|:---------:|:---------:|:-------------:|:-------------:|
| PutItem | ✅ | ✅ | | | |
| UpdateItem | ✅ | ✅ | ✅ | ✅ | ✅ |
| DeleteItem | ✅ | ✅ | | | |

`ReturnValuesOnConditionCheckFailure: ALL_OLD` is supported: a failed condition returns `ConditionalCheckFailedException` with the current item.

## Query and Scan

* `Limit`, `ExclusiveStartKey`, and `LastEvaluatedKey` pagination
* `ScanIndexForward` (Query)
* `Select`: `ALL_ATTRIBUTES`, `ALL_PROJECTED_ATTRIBUTES`, `SPECIFIC_ATTRIBUTES`, `COUNT`
* `IndexName` for global secondary indexes
* 1 MB page size, like DynamoDB (configurable)

## Data types

All DynamoDB data types are supported:

| Type | Code | mlrd |
|------|------|------|
| String | `S` | ✅ |
| Number | `N` | ✅ ([precision differs](/differences#numbers)) |
| Binary | `B` | ✅ |
| Boolean | `BOOL` | ✅ |
| Null | `NULL` | ✅ |
| Map | `M` | ✅ |
| List | `L` | ✅ |
| String set | `SS` | ✅ |
| Number set | `NS` | ✅ |
| Binary set | `BS` | ✅ |

Partition and sort keys can be `S`, `N`, or `B`, as in DynamoDB.
String and binary keys are compared byte by byte, so Query sort order matches DynamoDB.

## Indexes

| Index | mlrd | Notes |
|-------|------|-------|
| Global secondary index (GSI) | ✅ | A MySQL secondary index. Projection types are not yet fully supported: keys are always projected. |
| Local secondary index (LSI) | Planned | CreateTable accepts LSIs but doesn't create them yet |

## Time to live (TTL)

TTL is supported: set the TTL attribute in the table config file and mlrd deletes expired items in the background.
See [Differences](/differences#ttl) for how timing differs.

## Limits

mlrd defaults to DynamoDB limits, and most can be changed per mlrd instance or per table:

| Limit | DynamoDB | mlrd default | mlrd max |
|-------|----------|--------------|----------|
| Partition key size | 2,048 bytes | 2,048 bytes | Configurable |
| Sort key size | 1,024 bytes | 1,024 bytes | Configurable |
| BatchGetItem items | 100 | 100 | 1,000 |
| BatchGetItem request size | | 16 MB | 16 MB |
| BatchWriteItem items | 25 | 25 | 250 |
| BatchWriteItem request size | 16 MB | 16 MB | 16 MB |
| Query and Scan page size | 1 MB | 1 MB | 16 MB |
| Query and Scan `Limit` | None | 100,000 | 1,000,000 |
| Item size | 400 KB | None (bounded by request size and MySQL `max_allowed_packet`) | |
| Request size | | 16 MB | 64 MB |

## Errors

mlrd returns DynamoDB exception types, so SDK error handling works as-is:

* `ConditionalCheckFailedException`
* `ValidationException`
* `ResourceNotFoundException`
* `ThrottlingException` (only when proxying to DynamoDB)

Error _messages_ are not always the same as DynamoDB's.
Applications should check the exception type, not the message text.
