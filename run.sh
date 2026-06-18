#!/usr/bin/env bash
# run.sh — reproduce the whole 3s → 300ms story end to end.
#
#   ./run.sh "postgresql://devuser:devpass@localhost:5432/capstone_dev"
#
# It: builds the table, times the slow query, adds the index, times it again.
set -euo pipefail

DSN="${1:-postgresql://devuser:devpass@localhost:5432/capstone_dev}"

echo "==> 1/4  Building + seeding 2M-row orders table (this takes a bit)..."
psql "$DSN" -q -f schema.sql

echo
echo "==> 2/4  SLOW query plan (no helpful index):"
psql "$DSN" -f 01_slow_query.sql

echo
echo "==> 3/4  Adding the composite index..."
psql "$DSN" -q -f 02_add_index.sql

echo
echo "==> 4/4  FAST query plan (same query, with index):"
psql "$DSN" -f 01_slow_query.sql

echo
echo "Compare the two 'Execution Time' lines above."
