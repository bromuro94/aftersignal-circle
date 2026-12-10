# READY — Circle Arc grant (prepared 2026-12-10, NOT submitted)

## Verified today
- `forge test`: **30/30 passing** (incl. fuzz), solc 0.8.29.
- Local Anvil lifecycle: `bash script/demo-local.sh` → ONCHAIN EXECUTION COMPLETE & SUCCESSFUL; factory 0x5FC8d32690cc91D4c39d9d3abcBD16989F875707, demo vault 0x61c36a8d610163660E21a8b7359e1Cac0C9133e1 (local mocks only, chain 31337).
- Demo video 72.5s (local-proof version, honest status on screen): `~/workspace/aftersignal-circle-demo.mp4`. Re-record live version after Arc deploy showing real CCTP burn/mint.
- Frontend: `frontend/index.html` single-file, adds Arc Testnet 5042002. Host via GitHub Pages once repo `bromuro94/aftersignal-circle` is published (needs Ivan GitHub session; not done in this run).

## Blocker: Arc Testnet deploy
- Deployer: 0xf254f79B63EcaAD9B0A4a3A0dD841D239c16b209 (existing wallet; key never printed).
- Circle faucet (faucet.circle.com) gives 20 USDC / 2h on Arc Testnet, no account, **reCAPTCHA required — cannot be scripted**. Ivan (or parent agent in a user-requested browser task) must claim USDC+EURC to the deployer address, then run:
  `INACTIVITY_SECONDS=300 GRACE_SECONDS=120 forge script script/DeployArc.s.sol --rpc-url arc_testnet --broadcast` with the deployer keystore.
- Then: deposit, wait 300+120s, release, heir claim-and-bridge to Base Sepolia, record live video, paste addresses/tx hashes here + README + SUBMISSION.md.

## Submission (Questbook) — Ivan required
- Do NOT submit until live video exists (build-first program).
- Ivan provides: email, USDC payout wallet + chain confirmation in live form.
- Draft ready in SUBMISSION.md ($18,000, 4 milestones). Repo link placeholder until published.
