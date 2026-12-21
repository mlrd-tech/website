---
layout: post
date: "2026-12-20"
title: "MySQL JSON Value Collation"
summary: "MySQL `JSON_VALUE()` and `->>` have mismatched character set and collation."
ai:
  - research
  - edit
---

DynamoDB uses a binary collation: it compares byte values, not characters.
The `JSON` column type uses utf8mb4/utf8mb4_bin (character set/collation) and, as a column, takes precedence, so other operands are coerced to its collation.
"Good, then use utf8mb4/utf8mb4_bin everywhere."
Then `JSON_VALUE(...) = :value` throws an error:

> Error 1267 (HY000): Illegal mix of collations (utf8mb4_0900_bin,COERCIBLE) and (utf8mb4_bin,COERCIBLE) for operation '='

The problem is `JSON_VALUE()` uses utf8mb4_0900_bin but `:value` uses the connection collation (utf8mb4_bin) and the two can't mix because they have equal coercibility&mdash;neither can take precedence.
"No problem, just use utf8mb4/utf8mb4_0900_bin everywhere."
Then using [`->>`](https://dev.mysql.com/doc/refman/8.4/en/json-search-functions.html#operator_json-inline-path) throws error 1267 again because it uses utf8mb4_bin.

| &nbsp;           | `->>`       | `JSON_VALUE()`   |
|------------------|-------------|------------------|
| Collation        | utf8mb4_bin | utf8mb4_0900_bin |
| Pad Attribute    | PAD SPACE   | NO PAD           |
| Return Data Type | LONGTEXT    | VARCHAR(512)     |
| Indexability     | Must CAST   | Can use directly |

Since `->>` and `JSON_VALUE()` use different collations, use only one or the other and set the connection collation to match.[^1]

[^1]: `JSON_VALUE(...) = :value COLLATE utf8mb4_0900_bin` works, too, but suffixing every comparison is fragile and a waste of network bytes.

Also, `JSON_VALUE()` defaults to `VARCHAR(512)`, which is rather small, so `RETURNING CHAR` is required else values longer than 512 characters are returned as `NULL`.[^2]
This is unfortunate because `JSON_VALUE()`, utf8mb4_0900_bin, and NO PAD match DynamoDB, so mlrd uses it but has to be careful to compensate with `RETURNING CHAR`.

[^2]: This might be one of the worst MySQL quirks ever because it's a silently wrong result: the value is fine but MySQL returns a different value: `NULL`. A database must return correct values _or_ throw an error.

Why the mismatch of collations?
According to Claude:

> I haven't found an official MySQL statement of the reason, so this is my inference from history. It looks like
> a historical artifact, not a deliberate difference.
>
> - `->>` is shorthand for `JSON_UNQUOTE(JSON_EXTRACT(...))`. It dates from MySQL 5.7, when the JSON type was
>   introduced. JSON text is always utf8mb4, and the only binary collation for utf8mb4 was utf8mb4_bin. That is
>   also the collation of the JSON type itself, and JSON string comparison is case-sensitive and binary. So
>   `JSON_UNQUOTE` returns utf8mb4_bin.
> - `JSON_VALUE()` arrived in 8.0.21. By then 8.0 had added the utf8mb4_0900_* collations, including
>   utf8mb4_0900_bin, and made utf8mb4_0900_ai_ci the default. Newer code in 8.0 uses the 0900 family, so
>   `JSON_VALUE` got utf8mb4_0900_bin.

I haven't researched this, but based on 20+ years of experience with MySQL that sounds plausible.

The funny thing is that the mismatch probably doesn't matter 99% of the time.
But that 1% when "foo " should (or should not) equal "foo" can be the quiet&mdash;perhaps unknown&mdash;detail on which a business relies.
