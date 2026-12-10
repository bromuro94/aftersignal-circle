# AfterSignal — Stable Succession on Circle Arc

**Proof-of-life inheritance for stablecoins.** Deposit USDC/EURC on Arc,
name your heirs and their shares, and heartbeat while you're alive. If you
go silent past your inactivity period plus a grace period, the vault credits
your heirs — who claim on Arc, or **claim-and-bridge via Circle CCTP V2**
straight to their own chain. No seed phrase inheritance, no lawyer-held
keys, no off-chain keeper deciding when you're dead.

Built by Ivan Ghisleni (Italy, solo) for the Circle Developer Grants
program (Arc cohort). This is the Arc adaptation of
[AfterSignal Protocol v2](https://github.com/bromuro94/aftersignal-protocol)
(Reactive Lasna + Base Sepolia, 110 tests, live demo with autonomous
release), re-denominated in stablecoins: on Arc, gas, savings and
inheritance are all dollars/euros — the first chain where a succession
vault's fees don't need a volatile token at all.

## What's here

| Path | What |
|---|---|
| `src/StableSuccessionVault.sol` | USDC+EURC vault: heartbeat, grace, M-of-N guardians (attest/veto), bps splits, pull claims, CCTP claim-and-bridge |
| `src/StableVaultFactory.sol` | Per-owner vault deployment + registry (`VaultCreated` for Reactive auto-watch) |
| `src/ArcConstants.sol` | Verified Arc Testnet addresses (USDC, EURC, CCTP V2, domain 26) |
| `test/` | 30 Foundry tests incl. fuzz (split conservation, no-early-release) |
| `script/DeployArc.s.sol` | Chain-guarded deploy (Arc Testnet 5042002 or local Anvil mocks) |
| `script/demo-local.sh` | One-command local proof: tests + Anvil deployment |
| `frontend/index.html` | Single-file dApp: connect, heartbeat, deposit, claim, claim-and-bridge |
| `docs/ARC_RESEARCH.md` | Verified Arc parameters + gotchas (USDC-as-gas, blocklist, CCTP) |
| `docs/REACTIVE_TRIGGER.md` | Reactive Network automation design + honest status |
| `SUBMISSION.md` | Circle Developer Grant application draft ($18k, 4 milestones) |
| `VIDEO_SCRIPT.md` | 3-minute demo video script |

## Design invariants

- **Nobody releases early** — not owner, guardians, or the authorized
  Reactive trigger. Release requires inactivity + grace to fully expire.
- **Stale-callback protection**: the trigger must present the current
  deadline; a heartbeat since mirroring makes the callback revert.
- **Permissionless fallback**: anyone can release after grace; automation
  is a convenience, never a single point of failure.
- **Pull claims isolate heirs**: a blocklisted/reverting beneficiary
  (USDC/EURC compliance) cannot block the others.
- **Pause can never trap funds**: it blocks deposits only, never release
  or claims.
- **Arc-native accounting**: USDC moves only via its ERC-20 interface;
  plain native transfers revert; forced tokens are recoverable surplus,
  never inflated inheritance.

## Run it

```bash
bash script/demo-local.sh        # 30 tests + local Anvil deployment proof
forge test -vv                   # tests only (Foundry, solc 0.8.29, via-IR)
```

Deploy to Arc Testnet (fund deployer at https://faucet.circle.com first —
USDC is the gas token; use an encrypted keystore, never a raw key in env):

```bash
INACTIVITY_SECONDS=300 GRACE_SECONDS=120 \
forge script script/DeployArc.s.sol --rpc-url arc_testnet \
  --account <keystore-name> --broadcast
```

Then open `frontend/index.html`, connect (it adds Arc Testnet,
chain 5042002), paste the vault address.

## Status — honest

- ✅ Contracts + 30/30 tests passing locally; local Anvil deployment proof.
- ✅ Frontend functional against the vault ABI (needs a deployed vault).
- ⏳ **Not yet deployed to Arc Testnet** — next step, needs a faucet-funded
  deployer wallet (milestone 1). No Arc tx hashes are claimed anywhere.
- ⏳ Circle Wallets beneficiary onboarding + CCTP relay UX: milestone 2
  (needs Circle developer account/API key).
- ⏳ Reactive trigger on Arc: vault side done/tested; Arc support on
  Reactive Network to verify (see docs/REACTIVE_TRIGGER.md).
- Prior work (separate repo): AfterSignal v2 live on Reactive Lasna +
  Base Sepolia with autonomous on-chain release; 2,002 reactive txs /
  1,978 callbacks in load test. Those metrics are v2's, not this repo's.

## License

MIT
