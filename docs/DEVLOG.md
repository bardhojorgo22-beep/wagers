# Dev log

## 2026-12-15: mainnet demo table (gnoland-1)

Goal: one table on the live mainnet realm with one fully settled bet, so
judges can see the whole flow without a wallet.

- Realm: `gno.land/r/g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx/tavernwagers/v5`
- RPC: `https://rpc.gno.land:443`, chain `gnoland-1`
- Realm deployed earlier: AddPkg in block 2231729 by `g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx`
  (the address that received the organizers' 50 GNOT "Gnome Tavern gas grant", block 2209208)
- Before the run: `TablesJSON()` returned `"[]"` (0 tables)

### First attempt: failed before signing

`gnokey maketx send` rejected `-max-deposit`:

```
flag provided but not defined: -max-deposit
```

Nothing was signed or sent. Checked every subcommand against
`gnokey maketx <cmd> -help` (gnokey v1.8.0): `send` takes `-gas-fee` and
`-gas-wanted`; only `call` also takes `-max-deposit`. The script now adds
`-max-deposit` to `call` transactions only.

Flag check against mainnet with `-simulate only` and a key name that does
not exist (so nothing could be signed):

```
== send (gas caps only)
Key no-such-key not found
== send WITH -max-deposit (the old bug, should fail at parse)
flag provided but not defined: -max-deposit
== call (gas caps + max-deposit)
Key no-such-key not found
== call with -send
Key no-such-key not found
```

Then a full rehearsal of the same script on a local gnodev chain
(`REHEARSAL=1 bash scripts/mainnet-demo.sh`): all 7 transactions OK, bet
settled, exit code 0.

### Real run on mainnet

Command (run by the key owner, who typed "yes" and the `main` password):

```sh
cd ~/tavern-wagers && bash scripts/mainnet-demo.sh
```

Full output: [mainnet-demo-output.txt](mainnet-demo-output.txt). Summary of
the real output, `# mainnet demo run 2026-12-15T17:12:03Z`:

| # | Signer | Transaction | Height | Storage | Total tx cost | Tx hash |
|---|---|---|---|---|---|---|
| 1 | main | `send` 2000000ugnot to demo-bob | 2308936 | none | 100000ugnot fee | `ZXCaj+jY6R+hHuzLjt0V/JXG9jTNeJCKAvq9RMbsHbE=` |
| 2 | main | `CreateTable("Tavern Wagers demo", "Host")` → `(1 int)` | 2308937 | 7470 B | 847000ugnot | `dvW6VNr+UR7EGSJ8/kYZi+B+JxxoCd1ebPURrAIirQ8=` |
| 3 | main | `AddMember(1, demo-bob, "Bob")` | 2308938 | 3299 B | 429900ugnot | `yDqXpp4b6fNH/htZqhsLXiUE7giFVBiVklGs/7XJT1k=` |
| 4 | main | `CreateBet(1, "Demo: Host beats Bob at chess", "Bob", 100000)`, sends 110000ugnot → `(1 int)` | 2308939 | 6536 B | 753600ugnot | `UKYtxGX25aMRn9puBrTD/TqYoj/OynuSVG6411Ixp1s=` |
| 5 | demo-bob | `AcceptBet(1)`, sends 110000ugnot | 2308940 | 1150 B | 215000ugnot | `/yes1zb9pHBzNIYBRAR3/3chNXEc65lXWoDB+GtK+BM=` |
| 6 | main | `Report(1, "a")` | 2308941 | 155 B | 115500ugnot | `HutilfEt+6/2oK1O5lWtKyd0Rx0Raue+pPxmKtpCKA4=` |
| 7 | demo-bob | `Report(1, "a")` → players agree, payout | 2308942 | 8632 B | 963200ugnot | `GX1Lzikd0lh5L58Wk1esFcONzof9Mu9YuTEPs8k1Qag=` |

Payout events of tx 7 (from the realm address `g1rdg56twc3gq02yap2sd0y3ekj8dm8xljumxn4y`):

```
200000ugnot -> g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx   (Host: won the pot)
 10000ugnot -> g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx   (Host: bond back)
 10000ugnot -> g1rmme0557und5zxsqredce67seglmlpwp9gnwt2   (Bob: bond back)
```

Balances:

```
# before: main 39763964ugnot, demo-bob 0ugnot
# after: main 35617964ugnot, demo-bob 721800ugnot
```

### Verification after the run (read-only)

```
$ gnokey query vm/qeval -data "gno.land/r/g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx/tavernwagers/v5.TablesJSON()" -remote https://rpc.gno.land:443
data: ("[{\"id\":1,\"name\":\"Tavern Wagers demo\",\"owner\":\"g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx\",\"ownerNick\":\"Host\",\"members\":2,\"bets\":1}]" string)

$ gnokey query vm/qrender -data "gno.land/r/g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx/tavernwagers/v5:bet/1" -remote https://rpc.gno.land:443
# 🎲 Demo: Host beats Bob at chess
**Status: ✅ settled: Host won**
| Reported | Host won | Host won |
Pot: **0.2 GNOT**
| **Host** | 0.2 GNOT | won the pot |
| **Host** | 0.01 GNOT | bond back |
| **Bob** | 0.01 GNOT | bond back |
```

Both gnoweb pages render in a browser:

- https://gno.land/r/g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx/tavernwagers/v5:table/1
- https://gno.land/r/g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx/tavernwagers/v5:bet/1

## 2026-12-15: web app checks the wallet's chain before every transaction

The hosted app already defaulted to mainnet (`gnoland-1`, `https://rpc.gno.land:443`)
and showed the demo table. But after a page refresh it restored the Adena
account without checking which chain the wallet was on, and `DoContract`
signs on the wallet's current chain. Mainnet and testnet use the same realm
path, so a returning user whose Adena was still on `onyx-1` could click a
button under "Mainnet" and send the transaction to testnet.

Fix (`web/app.js`): `ensureChain()` runs on connect and before every
`DoContract`. It switches Adena to the top-bar network or stops with
"Switch Adena to Mainnet (gnoland-1) and try again". The silent reconnect
only restores the account when the wallet is already on the right chain.

Tested on a local copy of the app with a mock `window.adena` (nothing signed):

```
case1_wallet_on_testnet_switch_ok: log ["SwitchNetwork gnoland-1",
  "DoContract on gnoland-1 pkg gno.land/r/g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx/tavernwagers/v5"], result true
case2_switch_refused: log ["SwitchNetwork gnoland-1"], result false,
  toast "Switch Adena to Mainnet (gnoland-1) and try again"
case3_already_mainnet: log ["DoContract on gnoland-1 pkg gno.land/r/g1sgp0eyezdescdtzd32n2vdktazva4nyt9ppmcx/tavernwagers/v5"], result true
```
