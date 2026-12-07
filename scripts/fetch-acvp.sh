#!/usr/bin/env bash
# Download the NIST ACVP ML-DSA test vectors used by crates/fips204/tests/acvp.rs.
# Pinned to one ACVP-Server commit so results are reproducible.
set -euo pipefail

COMMIT=c719d09ba78c58c8a2083f0967c23fafb2e088bc
BASE="https://raw.githubusercontent.com/usnistgov/ACVP-Server/$COMMIT/gen-val/json-files"
DEST="$(cd "$(dirname "$0")/.." && pwd)/vectors/acvp"

for set in ML-DSA-keyGen-FIPS204 ML-DSA-sigGen-FIPS204 ML-DSA-sigVer-FIPS204; do
  mkdir -p "$DEST/$set"
  curl -sSf -o "$DEST/$set/internalProjection.json" "$BASE/$set/internalProjection.json"
  echo "fetched $set"
done
