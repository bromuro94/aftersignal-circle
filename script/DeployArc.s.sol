// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Script, console2} from "forge-std/Script.sol";
import {StableSuccessionVault} from "../src/StableSuccessionVault.sol";
import {StableVaultFactory} from "../src/StableVaultFactory.sol";
import {ArcConstants} from "../src/ArcConstants.sol";
import {MockStablecoin, MockTokenMessenger} from "../test/Mocks.sol";

/// @notice Deploy AfterSignal Stable Succession to Arc Testnet (5042002),
///         or to a local Anvil (31337, with mock USDC/EURC + messenger)
///         for dry-run proof. Refuses every other chain.
///
/// @dev NO keys in code. Broadcast with an encrypted keystore account:
///        forge script script/DeployArc.s.sol --rpc-url arc_testnet \
///          --account <keystore-name> --broadcast
///      Fund the deployer first at https://faucet.circle.com (Arc Testnet;
///      USDC is the gas token). Optional env:
///        DEMO_BENEFICIARY   beneficiary for a demo vault (default: deployer)
///        INACTIVITY_SECONDS default 7776000 (90 days); demo: 300
///        GRACE_SECONDS      default 1209600 (14 days); demo: 120
///        REACTIVE_TRIGGER   authorized trigger address to allowlist (optional)
contract DeployArc is Script {
    function run() external {
        uint256 chainId = block.chainid;
        require(
            chainId == ArcConstants.ARC_TESTNET_CHAIN_ID || chainId == 31337,
            "DeployArc: only Arc Testnet (5042002) or local Anvil (31337)"
        );

        address usdc = ArcConstants.USDC;
        address eurc = ArcConstants.EURC;
        address messenger = ArcConstants.CCTP_TOKEN_MESSENGER_V2;

        uint256 inactivity = vm.envOr("INACTIVITY_SECONDS", uint256(90 days));
        uint256 grace = vm.envOr("GRACE_SECONDS", uint256(14 days));
        address beneficiary = vm.envOr("DEMO_BENEFICIARY", address(0));
        address reactiveTrigger = vm.envOr("REACTIVE_TRIGGER", address(0));

        vm.startBroadcast();
        address deployer = msg.sender;
        if (beneficiary == address(0)) beneficiary = deployer;

        if (chainId == 31337) {
            // Local proof only: stand-ins for Circle contracts.
            usdc = address(new MockStablecoin("USD Coin", "USDC"));
            eurc = address(new MockStablecoin("Euro Coin", "EURC"));
            messenger = address(new MockTokenMessenger());
            MockStablecoin(usdc).mint(deployer, 100_000e6);
            MockStablecoin(eurc).mint(deployer, 100_000e6);
            console2.log("LOCAL mock USDC:", usdc);
            console2.log("LOCAL mock EURC:", eurc);
            console2.log("LOCAL mock TokenMessenger:", messenger);
        }

        StableVaultFactory factory = new StableVaultFactory(usdc, eurc, messenger);
        console2.log("StableVaultFactory:", address(factory));

        StableSuccessionVault.Beneficiary[] memory beneficiaries = new StableSuccessionVault.Beneficiary[](1);
        beneficiaries[0] = StableSuccessionVault.Beneficiary(beneficiary, 10_000);
        address[] memory noGuardians = new address[](0);
        address vault = factory.createVault(inactivity, grace, beneficiaries, noGuardians, 0);
        console2.log("Demo StableSuccessionVault:", vault);
        console2.log("  owner:", deployer);
        console2.log("  beneficiary:", beneficiary);
        console2.log("  inactivity (s):", inactivity);
        console2.log("  grace (s):", grace);

        if (reactiveTrigger != address(0)) {
            StableSuccessionVault(payable(vault)).setAuthorizedTrigger(reactiveTrigger, true);
            console2.log("  authorized Reactive trigger:", reactiveTrigger);
        }
        vm.stopBroadcast();
    }
}
