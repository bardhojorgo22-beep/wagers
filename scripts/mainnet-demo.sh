#!/usr/bin/env bash
# Creates one demo table on Gno.land MAINNET (gnoland-1) with one fully
# settled 1v1 bet, so judges can see the whole flow on the live realm:
#   main  : CreateTable, AddMember(demo-bob), CreateBet (0.1 GNOT + 0.01 bond)
#   bob   : AcceptBet (0.1 GNOT + 0.01 bond)
#   both  : Report "a" -> players agree -> realm pays out instantly
# Sends 2 GNOT from main to demo-bob first (gas, storage deposit, stake).
# Asks you to type "yes" before anything is sent, then asks the gnokey
# password of "main" once (never stored, never printed).
# Every tx is simulated first (gnokey default) and capped:
#   gas fee <= 0.1 GNOT on every tx, storage deposit <= 2 GNOT on calls.
# All output goes to docs/mainnet-demo-output.txt as well.
set -euo pipefail
cd "$(dirname "$0")/.."

OWNER=g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx
PKG="gno.land/r/$OWNER/tavernwagers/v5"
REMOTE=https://rpc.gno.land:443
CHAIN=gnoland-1
HOST_KEY=main
FUND=2000000          # 2 GNOT to demo-bob
STAKE=100000          # 0.1 GNOT
SEND="$((STAKE + STAKE / 10))ugnot"
# Flags checked against `gnokey maketx <cmd> -help` (gnokey v1.8.0):
# send and call both take -gas-fee/-gas-wanted; only call takes -max-deposit.
GAS_CAPS=(-gas-fee 100000ugnot -gas-wanted 30000000)
DEPOSIT_CAP=(-max-deposit 2000000ugnot)
LOG=docs/mainnet-demo-output.txt

# REHEARSAL=1: same steps on a LOCAL gnodev chain only (scripts/dev.sh),
# with the throwaway demo-alice key as host, no prompts. Never mainnet.
if [ "${REHEARSAL:-}" = 1 ]; then
  REMOTE=127.0.0.1:26657; CHAIN=dev; HOST_KEY=demo-alice
  LOG=/tmp/mainnet-demo-rehearsal.txt
fi

addr() { gnokey list | grep " $1 (local)" | sed -E 's/.*addr: (g1[0-9a-z]+).*/\1/' || true; }
bal()  { gnokey query "bank/balances/$1" -remote "$REMOTE" 2>/dev/null | grep -oE '[0-9]+ugnot' | head -1 || echo 0ugnot; }

MAIN=$(addr "$HOST_KEY"); BOB=$(addr demo-bob)
if [ "${REHEARSAL:-}" != 1 ]; then
  [ "$MAIN" = "$OWNER" ] || { echo "Your 'main' key is '$MAIN', not $OWNER. Stopping."; exit 1; }
fi
[ -n "$MAIN" ] || { echo "No '$HOST_KEY' key. Stopping."; exit 1; }
[ -n "$BOB" ] || { echo "No demo-bob key. Run scripts/demo-keys.sh first."; exit 1; }

tables=$(gnokey query vm/qeval -data "$PKG.TablesJSON()" -remote "$REMOTE" 2>&1 | grep '^data:' || true)
if [ "$tables" != 'data: ("[]" string)' ]; then
  echo "Mainnet already has tables ($tables). Not creating another. Stopping."; exit 1
fi

cat <<EOF
Network : $CHAIN ($REMOTE)
Realm   : $PKG
main    : $MAIN  balance $(bal "$MAIN")
demo-bob: $BOB  balance $(bal "$BOB")

Plan (real GNOT):
  1. send 2 GNOT from main to demo-bob
  2. main: CreateTable "Tavern Wagers demo"
  3. main: AddMember demo-bob as "Bob"
  4. main: CreateBet "Demo: Host beats Bob at chess", stake 0.1 GNOT (sends $SEND)
  5. bob : AcceptBet (sends $SEND)
  6. main and bob: Report "a" -> bet settles, winner paid
Each tx: gas fee <= 0.1 GNOT; each call: storage deposit <= 2 GNOT
(a plain send stores no realm data, so it has no deposit).
EOF
if [ "${REHEARSAL:-}" = 1 ]; then
  echo "REHEARSAL on local gnodev: no prompts."; PW=demo
else
  read -r -p 'Type "yes" to go ahead: ' ok </dev/tty
  [ "$ok" = "yes" ] || { echo "Cancelled. Nothing sent."; exit 0; }
  read -r -s -p "gnokey password for 'main': " PW </dev/tty; echo
fi

exec > >(tee "$LOG") 2>&1
echo "# mainnet demo run $(date -u +%FT%TZ)"
echo "# before: main $(bal "$MAIN"), demo-bob $(bal "$BOB")"

LAST=""
run() { # run <key> <description> -- <send|call> gnokey maketx args...
  local key=$1 desc=$2; shift 3
  local pw=demo; [ "$key" = "$HOST_KEY" ] && pw="$PW"
  local caps=("${GAS_CAPS[@]}"); [ "$1" = call ] && caps+=("${DEPOSIT_CAP[@]}")
  echo; echo ">> [$key] $desc"
  echo "   gnokey maketx $* ${caps[*]} -broadcast -chainid $CHAIN -remote $REMOTE $key"
  LAST=$(echo "$pw" | gnokey maketx "$@" "${caps[@]}" -broadcast -chainid "$CHAIN" \
    -remote "$REMOTE" -insecure-password-stdin "$key" 2>&1 || true)
  echo "$LAST" | sed 's/^/   /'
  echo "$LAST" | grep -q "OK!" || { echo "!! failed, stopping (see above)"; exit 1; }
}
ret() { echo "$LAST" | grep -oE '^\(([0-9]+) int\)' | grep -oE '[0-9]+' | head -1; }

run "$HOST_KEY" "fund demo-bob with 2 GNOT" -- send -to "$BOB" -send "${FUND}ugnot"
run "$HOST_KEY" "CreateTable" -- call -pkgpath "$PKG" -func CreateTable -args "Tavern Wagers demo" -args "Host"
TABLE=$(ret); [ -n "$TABLE" ] || { echo "!! no table id in output"; exit 1; }
run "$HOST_KEY" "AddMember Bob to table $TABLE" -- call -pkgpath "$PKG" -func AddMember -args "$TABLE" -args "$BOB" -args "Bob"
run "$HOST_KEY" "CreateBet at table $TABLE" -- call -pkgpath "$PKG" -func CreateBet -send "$SEND" \
  -args "$TABLE" -args "Demo: Host beats Bob at chess" -args "Bob" -args "$STAKE"
BET=$(ret); [ -n "$BET" ] || { echo "!! no bet id in output"; exit 1; }
run demo-bob "AcceptBet $BET" -- call -pkgpath "$PKG" -func AcceptBet -send "$SEND" -args "$BET"
run "$HOST_KEY" "Report a on bet $BET" -- call -pkgpath "$PKG" -func Report -args "$BET" -args a
run demo-bob "Report a on bet $BET" -- call -pkgpath "$PKG" -func Report -args "$BET" -args a

echo; echo "# after: main $(bal "$MAIN"), demo-bob $(bal "$BOB")"
echo; echo ">> render table $TABLE"
gnokey query vm/qrender -data "$PKG:table/$TABLE" -remote "$REMOTE" 2>&1 | sed -n 1,40p
echo; echo "Table: https://gno.land/r/$OWNER/tavernwagers/v5:table/$TABLE"
echo "Bet id: $BET"
