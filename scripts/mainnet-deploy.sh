#!/usr/bin/env bash
# Deploys the realm to Gno.land MAINNET (gnoland-1) at the same path as the
# testnet version. Uses your "main" key (asks its gnokey password once).
# 1. checks the key's address  2. dry run (sends nothing)  3. real deploy
# 4. checks the page renders.
set -euo pipefail
cd "$(dirname "$0")/.."

KEY=main
OWNER=g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx
PKG="gno.land/r/$OWNER/tavernwagers/v5"
REMOTE=https://rpc.gno.land:443
CHAIN=gnoland-1

addr=$(gnokey list | grep " $KEY (local)" | sed -E 's/.*addr: (g1[0-9a-z]+).*/\1/' || true)
if [ "$addr" != "$OWNER" ]; then
  echo "Your '$KEY' key is $addr, not $OWNER. Stopping."; exit 1
fi
echo "Key OK: $addr"
gnokey query "bank/balances/$OWNER" -remote "$REMOTE" | grep -oE '[0-9]+ugnot' | head -1 | awk '{printf "Mainnet balance: %.2f GNOT\n", $1/1000000}'

if gnokey query vm/qrender -data "$PKG:" -remote "$REMOTE" 2>&1 | grep -q "Tavern Wagers"; then
  echo "Already deployed on mainnet: https://gno.land/r/$OWNER/tavernwagers/v5"; exit 0
fi

read -r -s -p "gnokey password for '$KEY': " PW; echo

echo ">> dry run (nothing is sent)..."
sim=$(echo "$PW" | gnokey maketx addpkg -pkgpath "$PKG" -pkgdir . -gas-fee 1000000ugnot -gas-wanted 200000000 \
  -chainid "$CHAIN" -remote "$REMOTE" -simulate only -insecure-password-stdin "$KEY" 2>&1 || true)
echo "$sim" | grep -iE "gas|error|data:|fee" | head -8
used=$(echo "$sim" | grep -oiE '(GAS USED|gas usage)[^0-9]*[0-9]+' | grep -oE '[0-9]+' | head -1 || true)
if [ -z "$used" ]; then
  echo "The dry run failed (see above). Nothing was sent. Copy this output to Claude."; exit 1
fi
wanted=$(( used * 13 / 10 ))           # 30% headroom
fee=$(( wanted / 100 + 1 ))            # 10x the 1ugnot/1000gas floor, in case the price is up
echo ">> deploying with gas-wanted $wanted, gas-fee ${fee}ugnot (~$(( fee / 1000000 )).$(( fee % 1000000 / 10000 )) GNOT) + storage deposit"
out=$(echo "$PW" | gnokey maketx addpkg -pkgpath "$PKG" -pkgdir . -gas-fee "${fee}ugnot" -gas-wanted "$wanted" \
  -broadcast -chainid "$CHAIN" -remote "$REMOTE" -insecure-password-stdin "$KEY" 2>&1 || true)
echo "$out" | grep -E "OK!|HEIGHT|TX HASH|Data:|GAS" | head -8
echo "$out" | grep -q "OK!" || { echo "Deploy failed (see above). Copy this output to Claude."; exit 1; }

echo ">> checking it renders..."
sleep 6
gnokey query vm/qrender -data "$PKG:" -remote "$REMOTE" 2>&1 | grep -m1 -E "Tavern Wagers|Error|not" || true
echo
echo "Mainnet deployment link: https://gno.land/r/$OWNER/tavernwagers/v5"
echo "Mainnet realm or package path: $PKG"
