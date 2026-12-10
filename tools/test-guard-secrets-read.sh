#!/bin/bash
# Checks tools/guard-secrets-read.sh: real secret names and their look-alikes
# stay blocked; only a file named exactly .env.example passes.
# Usage: tools/test-guard-secrets-read.sh   (exit 0 = all cases pass)

GUARD="${GUARD:-$(cd "$(dirname "$0")" && pwd)/guard-secrets-read.sh}"
FAIL=0

run() { # tool, key, value -> guard exit code
    jq -cn --arg t "$1" --arg k "$2" --arg v "$3" \
        '{tool_name: $t, tool_input: {($k): $v}}' | "$GUARD" 2>/dev/null
    echo $?
}

expect() { # want, tool, key, value
    local got
    got=$(run "$2" "$3" "$4")
    if [[ "$got" != "$1" ]]; then
        echo "FAIL: $2 $3='$4' exit $got, want $1"
        FAIL=1
    fi
}

ALLOW=0
BLOCK=2

for p in .env.example ios/fastlane/.env.example /abs/repo/e2e/.env.example; do
    expect $ALLOW Read file_path "$p"
done
for c in 'cat .env.example' 'cat ios/fastlane/.env.example' \
    'grep -n KEY e2e/.env.example | head' 'diff a/.env.example b/.env.example' \
    'sed -n 1,5p ".env.example"'; do
    expect $ALLOW Bash command "$c"
done
expect $ALLOW Grep glob '**/.env.example'

for p in .env .env.local .env.e2e .env.production e2e/.env ios/fastlane/.env \
    .env.example.bak .env.examples x.keystore key.pem \
    gh-app-token.json; do
    expect $BLOCK Read file_path "$p"
done
for c in 'cat .env' 'cat .env.local' 'cat e2e/.env' 'cat .env.e2e' \
    'cat .env.example.bak' 'cat .env.examples' 'cat .env.example .env' \
    'cat .env.example;cat .env.local' 'cp .env .env.example' \
    'cat android/app/release.keystore' 'cat key.pem'; do
    expect $BLOCK Bash command "$c"
done
for g in '.env*' '*.keystore' '.env.local' '*~'; do
    expect $BLOCK Grep glob "$g"
done

# Editor backups (trailing ~) of every secret name, the example included.
for p in .env~ .env.local~ e2e/.env~~ .env.example~ ios/fastlane/.env.example~ \
    x.keystore~ key.pem~ gh-app-token.json~; do
    expect $BLOCK Read file_path "$p"
done
for c in 'cat .env~' 'cat .env.local~' 'cat .env.example~' 'cat key.pem~' \
    'cat release.keystore~' 'cat gh-app-token.json~ | head'; do
    expect $BLOCK Bash command "$c"
done

[[ $FAIL == 0 ]] && echo "guard-secrets-read: all cases pass"
exit $FAIL
