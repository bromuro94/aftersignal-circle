// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title ArcConstants
/// @notice Arc Testnet parameters, verified against docs.arc.io on 2026-12-10.
/// @dev TESTNET ONLY. Arc mainnet (chain id 5042 per docs.arc.io/arc-chain)
///      contract addresses differ and must be re-verified before any mainnet
///      deployment — never reuse these constants on mainnet.
///      Sources: docs.arc.io/arc/references/contract-addresses,
///      docs.arc.io/integrate/exchanges/cctp-bridging,
///      docs.arc.io/integrate/infrastructure/bridges (updated 2026-11-11).
library ArcConstants {
    uint256 internal constant ARC_TESTNET_CHAIN_ID = 5042002;
    uint256 internal constant ARC_MAINNET_CHAIN_ID = 5042; // docs only; addresses TBD

    /// @notice USDC ERC-20 interface over Arc's native gas balance. 6 decimals
    ///         in the ERC-20 view; the native balance uses 18 decimals and is
    ///         the SAME underlying balance. Always account via this interface.
    address internal constant USDC = 0x3600000000000000000000000000000000000000;
    /// @notice EURC on Arc Testnet. 6 decimals.
    address internal constant EURC = 0x89B50855Aa3bE2F677cD6303Cec089B5F319D72a;

    /// @notice CCTP V2 on Arc Testnet.
    uint32 internal constant CCTP_DOMAIN = 26;
    address internal constant CCTP_TOKEN_MESSENGER_V2 = 0x8FE6B999Dc680CcFDD5Bf7EB0974218be2542DAA;
    address internal constant CCTP_MESSAGE_TRANSMITTER_V2 = 0xE737e5cEBEEBa77EFE34D4aa090756590b1CE275;
}
