#!/bin/bash
set -e -o pipefail
rm -rf deps/.did.test src/*.cov src/*/*.cov test/*.cov test/actual/*
# `make precompile` compiled everything the tests load, so neither Pkg nor the test process may compile anything.
export JULIA_DEBUG="" JULIA_NUM_THREADS=4 JULIA_PKG_PRECOMPILE_AUTO=0
# `TEST_RUNNERS` is the number of test processes (by default 1). Several processes share one NestedTests run, in a new
# directory under `.nested_tests`.
TEST_RUNNERS=${TEST_RUNNERS:-1}
if ! [[ "$TEST_RUNNERS" =~ ^[1-9][0-9]*$ ]]; then
    echo "TEST_RUNNERS is not a positive number: $TEST_RUNNERS" >&2
    exit 1
fi
# Pkg runs the tests in `test/`, so a `--continue` directory is made absolute here.
ARGUMENTS=()
while [ $# -gt 0 ]; do
    case "$1" in
        -c|--continue)
            [ $# -ge 2 ] || { echo "$1 needs a directory" >&2; exit 1; }
            ARGUMENTS+=("$1" "`realpath -m "$2"`")
            shift 2;;
        --continue=*)
            ARGUMENTS+=("--continue=`realpath -m "${1#--continue=}"`")
            shift;;
        --)
            ARGUMENTS+=("$@")
            break;;
        *)
            ARGUMENTS+=("$1")
            shift;;
    esac
done
if [ "$TEST_RUNNERS" = 1 ]; then
    julia --compiled-modules=strict --color=no deps/test.jl "${ARGUMENTS[@]}" || (deps/clean.sh && false)
    exit 0
fi
RUN_DIRECTORY="$PWD/.nested_tests/`date +%Y-%m-%d.%H-%M-%S`.`hostname -s`"
RUNNER_PIDS=()
for RUNNER in `seq $TEST_RUNNERS`; do
    julia --compiled-modules=strict --color=no deps/test.jl -r "$RUN_DIRECTORY" "${ARGUMENTS[@]}" &
    RUNNER_PIDS+=($!)
done
DID_ANY_FAIL=""
for RUNNER_PID in "${RUNNER_PIDS[@]}"; do
    wait $RUNNER_PID || DID_ANY_FAIL=1
done
if [ -n "$DID_ANY_FAIL" ]; then
    deps/clean.sh
    exit 1
fi
