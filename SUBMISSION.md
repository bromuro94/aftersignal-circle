# Circle Developer Grants — application draft

> Draft for the Questbook form (circle.com/grant → Cohort 2). Fields below
> map to the standard proposal sections; paste and adapt. Placeholders in
> [brackets] need Ivan. Do not submit until milestone-1 demo video exists —
> the program is build-first and requires a Circle integration in video.

## Project name
AfterSignal — Stable Succession on Arc

## Applicant
Ivan Ghisleni, solo builder, Italy. GitHub: github.com/bromuro94 ·
X: @IvanGhisle84404 · Telegram: @IVANNN12023I · Email: [Ivan's email]
Payment address (USDC): [confirm payout chain in live form — other
applicants report Optimism/chainId 10; use an Ivan-controlled wallet]

## One-liner
Proof-of-life inheritance vault for USDC/EURC on Arc: heartbeat while
alive, heirs claim — or claim-and-bridge via CCTP — after silence.

## Problem
An estimated billions in crypto is lost to death/incapacity with no
succession path. Existing answers are custodial (trust a company with
your keys) or fragile (seed phrase in an envelope). Stablecoin savings
make this worse, not better: the people holding USDC/EURC as savings —
especially in Europe, hence EURC — are exactly the non-technical users
who will never set up a multisig will.

## Product (working today)
AfterSignal is a dead-man's-switch succession protocol. v2 is live on
Reactive Lasna + Base Sepolia (autonomous on-chain release after
inactivity, no human transaction; 110 tests; load test 2,002 reactive
txs / 1,978 callbacks — github.com/bromuro94/aftersignal-protocol).

This grant funds the Arc-native version, already built in this repo:
- `StableSuccessionVault`: USDC+EURC deposits, heartbeat, grace period,
  M-of-N guardians (attest-alive / veto), basis-point heir splits,
  pull-payment claims that isolate a blocklisted beneficiary.
- **Circle integration #1 (in contract, in video): CCTP V2
  claim-and-bridge** — an heir burns USDC/EURC on Arc (domain 26) via
  TokenMessengerV2 and mints natively on Base/Ethereum/Arbitrum/… in the
  same flow as claiming. Inheritance settles on Arc; heirs receive where
  they live.
- **Circle integration #2 (milestone 2): Circle Wallets** (`ARC-TESTNET`)
  so beneficiaries claim with email/social login, no seed phrase.
- Automation via Reactive Network RSC (event subscription + CRON +
  callback with stale-deadline protection), with permissionless release
  as fallback. Nobody — owner, guardians, trigger — can release early.
- 30/30 Foundry tests passing incl. fuzz; single-file frontend.

Honest status: contracts/tests/frontend done locally; Arc Testnet
deployment + demo video are milestone 1 (needs faucet-funded deployer).
No Arc mainnet exists yet for these addresses; everything is testnet
until Circle ships mainnet parameters.

## Why Arc / why Circle
Succession is a decades-long, low-frequency, high-trust product. It needs
deterministic finality, dollar-denominated fees, and native EURC for
European families — Arc is the only L1 where gas, savings and inheritance
are the same stable units. CCTP makes the heir's location irrelevant;
Circle Wallets make the heir's technical skill irrelevant. Every vault
is long-lived USDC/EURC balance on Arc plus CCTP volume at release.

## Milestones & budget — $18,000 USDC total

| # | Milestone | Deliverables (verifiable) | Amount | ETA |
|---|---|---|---|---|
| 1 | Arc Testnet live + demo | Factory+vault deployed on Arc Testnet (5042002), verified addresses, hosted frontend, 3-min video showing deposit → silence → release → CCTP claim-and-bridge to Base Sepolia, public repo | $4,000 | 3 weeks |
| 2 | Circle Wallets + relay UX | Beneficiary onboarding via Circle Wallets (ARC-TESTNET), CCTP attestation/relay handled in-app (Iris API), EURC end-to-end flow, guardian invite links | $6,000 | +5 weeks |
| 3 | Automation + hardening | Reactive RSC trigger live for Arc (or keeper fallback if Arc unsupported, documented), invariant/fuzz suite expansion, external security review + fixes, blocklist/compliance edge-case handling | $5,000 | +5 weeks |
| 4 | Mainnet readiness + pilot | Mainnet parameter migration when Circle publishes them, docs/SDK snippet for embedding succession, 10–25 pilot users with real (small) vaults, public metrics post | $3,000 | +4 weeks |

Budget use: solo-builder engineering time (~17 weeks part-time),
security review fee, hosting/indexer costs, pilot user incentives.
No token, no fundraising; grant is the runway.

## Metrics we will report (no vanity numbers)
Vaults created, USDC/EURC locked (testnet, then mainnet), heartbeats,
releases executed, CCTP claim-and-bridge count/volume, guardian quorums,
pilot users retained at 90 days. Current traction is honestly zero users
on Arc — v2's testnet activity is prior-work proof of execution, not
claimed as Arc traction.

## Risks & mitigations
- Arc mainnet timing/addresses: constants isolated in `ArcConstants.sol`,
  re-verified at migration; testnet product works regardless.
- Reactive Arc support unverified: permissionless release + keeper
  fallback ship first; RSC is an upgrade, not a dependency.
- Compliance (blocklisted heir): pull claims isolate heirs; surplus/
  recovery paths documented; legal review of "inheritance" claims —
  product is a technical succession tool, not a will substitute.
- Solo builder: scope is deliberately one vault, two tokens, one bridge.

## Links
- This repo: [publish github.com/bromuro94/aftersignal-circle]
- Prior work: github.com/bromuro94/aftersignal-protocol
- Demo video: [milestone 1]
- Frontend: [milestone 1 hosted URL]
