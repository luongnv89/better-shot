#!/bin/bash
# Re-checks every SMT proof in this directory with z3; exits non-zero unless each is unsat.
# Usage: bash verification/check.sh   (needs z3 on PATH)
set -u
cd "$(dirname "$0")"
status=0
for proof in INV-*.smt2; do
    result="$(z3 -T:600 "$proof")"
    if [ "$result" = "unsat" ]; then echo "PROVED $proof"; else echo "NOT PROVED $proof: $result"; status=1; fi
done
exit $status
