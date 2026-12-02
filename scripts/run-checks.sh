#!/bin/bash
set -u
out="$(mktemp -d)"
failed=0
target="$(uname -m)-apple-macos$(python3 -c "import json; print(json.load(open('version.json'))['minimumOS'])")"

for src in Tests/*Check.swift; do
    name="$(basename "$src" .swift)"
    extra=()
    if [ -f "Tests/$name.sources" ]; then
        while IFS= read -r dep; do
            [ -n "$dep" ] && extra+=("$dep")
        done < "Tests/$name.sources"
    fi
    if ! swiftc -swift-version 6 -enable-actor-data-race-checks -target "$target" -o "$out/$name" "$src" "${extra[@]+"${extra[@]}"}" 2>"$out/$name.build"; then
        echo "FAIL (build) $name"
        cat "$out/$name.build"
        failed=1
        continue
    fi
    if BETTERSHOT_TESTING=1 "$out/$name" >"$out/$name.run" 2>&1; then
        echo "PASS $name: $(tail -1 "$out/$name.run")"
    else
        echo "FAIL (run, exit $?) $name"
        cat "$out/$name.run"
        failed=1
    fi
done

if python3 -I scripts/check-sf-symbols.py . >"$out/SFSymbolsCheck.run" 2>&1; then
    echo "PASS SFSymbolsCheck: $(tail -1 "$out/SFSymbolsCheck.run")"
else
    echo "FAIL (run) SFSymbolsCheck"
    cat "$out/SFSymbolsCheck.run"
    failed=1
fi

rm -rf "$out"
exit $failed
