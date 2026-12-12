#!/bin/bash

set -eu

rm -rf public/*

build() {
  hugo --minify --disableKinds rss,taxonomy,term --baseURL "$1"
}

build "https://mlrd.tech/"
