#!/bin/zsh
# Runs the extension in WebKit against tests/pages, one process per group, all at once.
# Test windows and small Picture in Picture windows will flash on screen.
cd "${0:h}" && out=$(mktemp -d) && swiftc -swift-version 5 -suppress-warnings -o "$out/harness" harness.swift || exit 1
node server.mjs > /dev/null & server=$!; trap 'kill $server; rm -rf "$out"' EXIT; sleep 0.5
pids=(); for g in prompt direct embeds click-only; do "$out/harness" "$PWD/../extension" $g > "$out/$g.log" 2>&1 & pids+=($!); done
failed=0; for p in $pids; do wait $p || failed=1; done
cat "$out"/*.log; (( failed )) && { echo "\nFAILURES"; exit 1 } || echo "\nALL PASSED"
