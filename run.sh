#!/bin/bash

set -eu

rm -rf public/*

hugo server \
  --minify \
  --disableKinds rss,taxonomy,term \
  --baseURL http://localhost:1313
