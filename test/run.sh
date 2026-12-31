#!/bin/bash
# Checks the rules that choose each day's second. Works on a Mac, or on Linux with swiftc.
set -e; cd "$(dirname "$0")"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
${SWIFTC:-swiftc} -O -swift-version 5 -o "$T/test" ../ios/Core/*.swift main.swift && "$T/test" ../ios/Resources/places.bin
