#!/usr/bin/env bash
# Run real local Linux/WASI gates; generated outputs remain in .qualification.
set -euo pipefail
if [ "$#" -ne 1 ]; then echo 'Usage: run-linux.sh PROVISIONED_DIRECTORY' >&2; exit 2; fi
CI_ROOT="$1"
CI_PYTHON="${SWIFT_SQL_CI_PYTHON:-/usr/bin/python3}"
if [ ! -x "$CI_PYTHON" ]; then echo "Explicit Python executable unavailable" >&2; exit 2; fi
export PATH="$CI_ROOT/swift/usr/bin:$PATH"
export LD_LIBRARY_PATH="$CI_ROOT/sqlite/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
if [ -e .qualification/ci ]; then echo 'Qualification output already exists' >&2; exit 2; fi
mkdir -p .qualification/ci
{
  git rev-parse HEAD HEAD^{tree}
  git status --short --branch
  uname -a
  cat /etc/os-release
  printf 'runner_image_os=%s runner_image_version=%s\n' "${ImageOS:-unknown}" "${ImageVersion:-unknown}"
  swift --version
  swiftc -print-target-info
  "$CI_PYTHON" --version
  cc --version
  wasmkit --version
} > .qualification/ci/environment.log 2>&1
sha256sum Tools/CI/bootstrap-linux.sh Tools/CI/run-linux.sh .github/workflows/linux-wasi.yml > .qualification/ci/ci-inputs.sha256
"$CI_PYTHON" -B Handoff/validate_handoff.py > .qualification/ci/handoff.json
"$CI_PYTHON" -B Tools/build_capability_matrix.py --check > .qualification/ci/capability-matrix.log
"$CI_PYTHON" -B Tools/qualify.py --oracle-python "$CI_PYTHON" \
  --sqlite-library-dir "$CI_ROOT/sqlite/lib" --require-sqlite-version 3.54.1 \
  --output-dir .qualification/ci/core > .qualification/ci/core-driver.log 2>&1
"$CI_PYTHON" -B Tools/build_documentation.py --output-dir .qualification/ci/documentation \
  > .qualification/ci/documentation-driver.log 2>&1
"$CI_PYTHON" -B Tools/qualify_portability.py --sdk-dir "$CI_ROOT/sdks" \
  --sdk-archive "$CI_ROOT/downloads/wasi.tar.gz" \
  --output .qualification/ci/portability/receipt.json > .qualification/ci/portability-driver.log 2>&1
sha256sum --check .qualification/ci/ci-inputs.sha256
echo 'PASS: strict core/native SQLite, DocC and Linux/WASI external consumers'
