#!/usr/bin/env bash

failures=0

check_structure() {
  local missing=0
  for d in "batches" "scripts" "tests/sample_batches"; do
    if [[ ! -d "$d" ]]; then
      echo "[FAIL] Missing directory: $d" >&2
      missing=1
    fi
  done
  if [[ ! -f "tests/expected_output.txt" ]]; then
    echo "[FAIL] Missing file: tests/expected_output.txt" >&2
    missing=1
  fi
  if (( missing == 0 )); then
    echo "[PASS] Phase 1: Structure check passed."
  else
    failures=$((failures + 1))
  fi
}

check_scripts() {
  local bad=0
  local script
  shopt -s nullglob
  for script in scripts/*.sh; do
    local first_line
    first_line=$(head -n 1 "$script")
    if [[ "$first_line" != "#!/usr/bin/env bash" && "$first_line" != "#!/bin/bash" ]]; then
      echo "[FAIL] Invalid shebang in $script: $first_line" >&2
      bad=1
    fi
    if [[ ! -x "$script" ]]; then
      echo "[FAIL] Script not executable: $script" >&2
      bad=1
    fi
    if ! bash -n "$script"; then
      echo "[FAIL] Syntax error in $script" >&2
      bad=1
    fi
  done
  shopt -u nullglob
  if (( bad == 0 )); then
    echo "[PASS] Phase 2: Script hygiene and syntax check passed."
  else
    failures=$((failures + 1))
  fi
}

check_secrets() {
  if grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/ >/dev/null 2>&1; then
    echo "[FAIL] Potential secret detected in batches/ or scripts/" >&2
    failures=$((failures + 1))
  else
    echo "[PASS] Phase 3: Secret scan passed."
  fi
}

check_batches() {
  local bad=0
  local csv_file
  shopt -s nullglob
  for csv_file in batches/*.csv; do
    if [[ ! -s "$csv_file" ]]; then
      echo "[FAIL] Empty CSV file: $csv_file" >&2
      bad=1
      continue
    fi
    local line_num=0
    while IFS=, read -r tx_id category status amount extra; do
      line_num=$((line_num + 1))
      tx_id="${tx_id//$'\r'/}"
      category="${category//$'\r'/}"
      status="${status//$'\r'/}"
      amount="${amount//$'\r'/}"
      extra="${extra//$'\r'/}"

      [[ -z "$tx_id" && -z "$category" && -z "$status" && -z "$amount" && -z "$extra" ]] && continue

      if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
        echo "[FAIL] Invalid column count in $csv_file line $line_num" >&2
        bad=1
      fi
      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        echo "[FAIL] Invalid status '$status' in $csv_file line $line_num" >&2
        bad=1
      fi
      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        echo "[FAIL] Invalid amount '$amount' in $csv_file line $line_num" >&2
        bad=1
      fi
    done < "$csv_file"
  done
  shopt -u nullglob
  if (( bad == 0 )); then
    echo "[PASS] Phase 4: CSV batch validation passed."
  else
    failures=$((failures + 1))
  fi
}

check_functional_test() {
  if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
    echo "[PASS] Phase 5: Functional test passed."
  else
    echo "[FAIL] Functional test mismatch against tests/expected_output.txt" >&2
    failures=$((failures + 1))
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
else
  echo "RESULT: $failures CHECK(S) FAILED!" >&2
  exit 1
fi
