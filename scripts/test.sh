#!/bin/zsh
# Run the AthaCore unit tests (parser, rules, pipeline with a mock provider, context logic, storage).
set -euo pipefail
cd "$(dirname "$0")/.."
swift test "$@"
