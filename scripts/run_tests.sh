#!/usr/bin/env bash
set -euo pipefail

# SilkPlayer Automated Test Suite Runner (SwiftPM Standard)
# Target: macOS 14.0+, Apple Silicon arm64

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

cd "${PROJECT_DIR}"

FILTER_PATTERN=""
LOCAL_ONLY="false"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --filter)
            if [[ $# -lt 2 || -z "${2:-}" ]]; then
                echo "Error: --filter requires a test pattern argument." >&2
                exit 1
            fi
            FILTER_PATTERN="$2"
            shift 2
            ;;
        --local-only)
            LOCAL_ONLY="true"
            shift
            ;;
        -h|--help)
            echo "Usage: $(basename "$0") [--filter <Pattern>] [--local-only]"
            echo "  --filter <Pattern>  Run only tests matching <Pattern>."
            echo "  --local-only        Skip simulated CI mock pass (.build-ci)."
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

SWIFT_TEST_ARGS=()
if [[ -n "${FILTER_PATTERN}" ]]; then
    SWIFT_TEST_ARGS+=(--filter "${FILTER_PATTERN}")
fi

echo "=================================================="
echo " SilkPlayer Automated Test Suite Runner"
if [[ -n "${FILTER_PATTERN}" ]]; then
    echo " Filter: ${FILTER_PATTERN}"
fi
echo "=================================================="

echo "[Gate] Validating .xcstrings String Catalogs & Swift Localization Keys..."
if ! python3 "${PROJECT_DIR}/scripts/validate_xcstrings.py" --audit-code; then
    echo "Error: .xcstrings validation gate failed." >&2
    exit 1
fi

if [[ "${GITHUB_ACTIONS:-false}" == "true" ]]; then
    # CI Runner Environment: use xcodebuild test so .xcstrings compiles into .lproj across all Xcode versions
    XCODEBUILD_ARGS=(test -scheme SilkPlayer -destination "platform=macOS" CODE_SIGNING_ALLOWED=NO TEST_RUNNER_GITHUB_ACTIONS=true)
    if [[ -n "${FILTER_PATTERN}" ]]; then
        XCODEBUILD_ARGS+=(-only-testing:"SilkPlayerTests/${FILTER_PATTERN}")
    fi
    xcodebuild "${XCODEBUILD_ARGS[@]}"
elif [[ "${LOCAL_ONLY}" == "true" ]]; then
    # Developer fast local pass
    echo "[1/1] Verifying Local Binary Framework Integration..."
    swift test ${SWIFT_TEST_ARGS[@]+"${SWIFT_TEST_ARGS[@]}"}
else
    # Local Developer Pre-Flight: verify BOTH binary target & CI mock target
    echo "[1/2] Verifying Local Binary Framework Integration..."
    swift test ${SWIFT_TEST_ARGS[@]+"${SWIFT_TEST_ARGS[@]}"}

    echo "[2/2] Verifying Simulated CI Mock Integration (isolated scratch cache)..."
    GITHUB_ACTIONS=true swift test --scratch-path .build-ci ${SWIFT_TEST_ARGS[@]+"${SWIFT_TEST_ARGS[@]}"}
fi

echo "=================================================="
echo " All tests executed successfully!"
echo "=================================================="
