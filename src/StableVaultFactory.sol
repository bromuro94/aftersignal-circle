// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {StableSuccessionVault} from "./StableSuccessionVault.sol";

/// @title StableVaultFactory
/// @notice Deploys per-owner StableSuccessionVaults on Arc and keeps a
///         registry. The VaultCreated event (with deadline/graceEnd tail)
///         is what a Reactive Smart Contract subscribes to in order to
///         auto-watch every new vault — no off-chain keeper registration.
contract StableVaultFactory {
    event VaultCreated(
        address indexed owner, address indexed vault, uint256 timestamp, uint256 deadline, uint256 graceEnd
    );

    address public immutable usdc;
    address public immutable eurc;
    address public immutable tokenMessenger;

    address[] public allVaults;
    mapping(address => address[]) public vaultsOf;

    constructor(address usdc_, address eurc_, address tokenMessenger_) {
        require(usdc_ != address(0) && eurc_ != address(0) && tokenMessenger_ != address(0), "zero address");
        usdc = usdc_;
        eurc = eurc_;
        tokenMessenger = tokenMessenger_;
    }

    function createVault(
        uint256 inactivityPeriod,
        uint256 gracePeriod,
        StableSuccessionVault.Beneficiary[] calldata beneficiaries,
        address[] calldata guardians,
        uint256 guardianThreshold
    ) external returns (address vault) {
        StableSuccessionVault v = new StableSuccessionVault(
            msg.sender, usdc, eurc, tokenMessenger, inactivityPeriod, gracePeriod, beneficiaries, guardians, guardianThreshold
        );
        vault = address(v);
        allVaults.push(vault);
        vaultsOf[msg.sender].push(vault);
        emit VaultCreated(msg.sender, vault, block.timestamp, v.deadline(), v.graceEnd());
    }

    function vaultCount() external view returns (uint256) {
        return allVaults.length;
    }

    function vaultsOfCount(address owner) external view returns (uint256) {
        return vaultsOf[owner].length;
    }
}
