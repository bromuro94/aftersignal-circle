// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {Test} from "forge-std/Test.sol";
import {StableSuccessionVault} from "../src/StableSuccessionVault.sol";
import {StableVaultFactory} from "../src/StableVaultFactory.sol";
import {MockStablecoin, MockTokenMessenger} from "./Mocks.sol";

contract StableSuccessionVaultTest is Test {
    MockStablecoin usdc;
    MockStablecoin eurc;
    MockTokenMessenger messenger;
    StableSuccessionVault vault;

    address owner = makeAddr("owner");
    address heirA = makeAddr("heirA"); // 60%
    address heirB = makeAddr("heirB"); // 40%
    address guardian1 = makeAddr("guardian1");
    address guardian2 = makeAddr("guardian2");
    address guardian3 = makeAddr("guardian3");
    address trigger = makeAddr("reactiveTrigger");
    address stranger = makeAddr("stranger");

    uint256 constant INACTIVITY = 30 days;
    uint256 constant GRACE = 7 days;
    uint256 constant USDC_10K = 10_000e6;
    uint256 constant EURC_5K = 5_000e6;

    function setUp() public {
        usdc = new MockStablecoin("USD Coin", "USDC");
        eurc = new MockStablecoin("Euro Coin", "EURC");
        messenger = new MockTokenMessenger();
        vault = _deployVault();
        usdc.mint(owner, 100_000e6);
        eurc.mint(owner, 100_000e6);
        vm.startPrank(owner);
        usdc.approve(address(vault), type(uint256).max);
        eurc.approve(address(vault), type(uint256).max);
        vault.setAuthorizedTrigger(trigger, true);
        vm.stopPrank();
    }

    function _beneficiaries() internal view returns (StableSuccessionVault.Beneficiary[] memory b) {
        b = new StableSuccessionVault.Beneficiary[](2);
        b[0] = StableSuccessionVault.Beneficiary(heirA, 6000);
        b[1] = StableSuccessionVault.Beneficiary(heirB, 4000);
    }

    function _guardians() internal view returns (address[] memory g) {
        g = new address[](3);
        g[0] = guardian1;
        g[1] = guardian2;
        g[2] = guardian3;
    }

    function _deployVault() internal returns (StableSuccessionVault) {
        return new StableSuccessionVault(
            owner, address(usdc), address(eurc), address(messenger), INACTIVITY, GRACE, _beneficiaries(), _guardians(), 2
        );
    }

    function _fund() internal {
        vm.startPrank(owner);
        vault.deposit(address(usdc), USDC_10K);
        vault.deposit(address(eurc), EURC_5K);
        vm.stopPrank();
    }

    function _release() internal {
        _fund();
        vm.warp(vault.graceEnd());
        vault.triggerRelease(vault.deadline());
    }

    // ------------------------------------------------------------ constructor
    function test_ConstructorState() public view {
        assertEq(vault.owner(), owner);
        assertEq(vault.usdc(), address(usdc));
        assertEq(vault.eurc(), address(eurc));
        assertEq(uint256(vault.status()), uint256(StableSuccessionVault.Status.Active));
        assertEq(vault.deadline(), block.timestamp + INACTIVITY);
        assertEq(vault.graceEnd(), block.timestamp + INACTIVITY + GRACE);
        assertEq(vault.beneficiaryCount(), 2);
        assertEq(vault.guardianThreshold(), 2);
    }

    function test_ConstructorRejectsBadBps() public {
        StableSuccessionVault.Beneficiary[] memory b = _beneficiaries();
        b[1].bps = 3999;
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.InvalidBeneficiaries.selector, "bps must sum to 10000")
        );
        new StableSuccessionVault(
            owner, address(usdc), address(eurc), address(messenger), INACTIVITY, GRACE, b, _guardians(), 2
        );
    }

    function test_ConstructorRejectsDuplicateBeneficiary() public {
        StableSuccessionVault.Beneficiary[] memory b = _beneficiaries();
        b[1].account = heirA;
        vm.expectRevert(abi.encodeWithSelector(StableSuccessionVault.InvalidBeneficiaries.selector, "duplicate"));
        new StableSuccessionVault(
            owner, address(usdc), address(eurc), address(messenger), INACTIVITY, GRACE, b, _guardians(), 2
        );
    }

    function test_ConstructorRejectsShortPeriodAndBadThreshold() public {
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.PeriodTooShort.selector, 59, vault.MIN_INACTIVITY_PERIOD())
        );
        new StableSuccessionVault(
            owner, address(usdc), address(eurc), address(messenger), 59, GRACE, _beneficiaries(), _guardians(), 2
        );
        vm.expectRevert(abi.encodeWithSelector(StableSuccessionVault.InvalidGuardians.selector, "threshold out of range"));
        new StableSuccessionVault(
            owner, address(usdc), address(eurc), address(messenger), INACTIVITY, GRACE, _beneficiaries(), _guardians(), 4
        );
    }

    function test_ConstructorRejectsOwnerAsGuardian() public {
        address[] memory g = new address[](1);
        g[0] = owner;
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.InvalidGuardians.selector, "owner cannot be guardian")
        );
        new StableSuccessionVault(
            owner, address(usdc), address(eurc), address(messenger), INACTIVITY, GRACE, _beneficiaries(), g, 1
        );
    }

    // ------------------------------------------------------------------ funds
    function test_DepositUsdcAndEurcHeartbeats() public {
        vm.warp(block.timestamp + 10 days);
        _fund();
        assertEq(vault.accounted(address(usdc)), USDC_10K);
        assertEq(vault.accounted(address(eurc)), EURC_5K);
        assertEq(vault.lastHeartbeat(), block.timestamp);
        assertEq(usdc.balanceOf(address(vault)), USDC_10K);
    }

    function test_DepositRejectsUnsupportedTokenAndStranger() public {
        MockStablecoin other = new MockStablecoin("Other", "OTH");
        other.mint(owner, 100e6);
        vm.startPrank(owner);
        other.approve(address(vault), 100e6);
        vm.expectRevert(abi.encodeWithSelector(StableSuccessionVault.UnsupportedToken.selector, address(other)));
        vault.deposit(address(other), 100e6);
        vm.stopPrank();
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(StableSuccessionVault.NotOwner.selector, stranger));
        vault.deposit(address(usdc), 1e6);
    }

    function test_WithdrawPartialAndOverdrawReverts() public {
        _fund();
        vm.startPrank(owner);
        vault.withdraw(address(usdc), 4_000e6);
        assertEq(vault.accounted(address(usdc)), 6_000e6);
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.InsufficientBalance.selector, 6_001e6, 6_000e6)
        );
        vault.withdraw(address(usdc), 6_001e6);
        vm.stopPrank();
    }

    function test_PlainNativeTransferRejected() public {
        vm.deal(owner, 1 ether);
        vm.prank(owner);
        (bool ok,) = address(vault).call{value: 1 ether}("");
        assertFalse(ok);
    }

    function test_SurplusForcedTokensRecoverableNotInherited() public {
        _fund();
        // Tokens sent outside deposit() are surplus, not inheritance.
        vm.prank(owner);
        usdc.transfer(address(vault), 777e6);
        assertEq(vault.surplus(address(usdc)), 777e6);
        vm.prank(owner);
        vault.recoverSurplus(address(usdc));
        assertEq(vault.surplus(address(usdc)), 0);
        assertEq(vault.accounted(address(usdc)), USDC_10K);
    }

    // -------------------------------------------------------------- heartbeat
    function test_HeartbeatResetsDeadline() public {
        uint256 firstDeadline = vault.deadline();
        vm.warp(block.timestamp + 29 days);
        vm.prank(owner);
        vault.heartbeat();
        assertEq(vault.deadline(), block.timestamp + INACTIVITY);
        assertGt(vault.deadline(), firstDeadline);
    }

    function test_HeartbeatDuringGraceCancelsRelease() public {
        _fund();
        vm.warp(vault.deadline() + 1 days);
        assertEq(uint256(vault.status()), uint256(StableSuccessionVault.Status.Grace));
        vm.prank(owner);
        vault.heartbeat();
        assertEq(uint256(vault.status()), uint256(StableSuccessionVault.Status.Active));
        vm.warp(block.timestamp + GRACE + 1 days);
        uint256 d = vault.deadline();
        vm.expectRevert(); // still inside new inactivity period
        vault.triggerRelease(d);
    }

    function test_GuardianAttestQuorumHeartbeats() public {
        vm.warp(block.timestamp + 20 days);
        vm.prank(guardian1);
        vault.guardianAttestAlive();
        assertEq(vault.attestationVotes(), 1);
        uint256 deadlineBefore = vault.deadline();
        vm.prank(guardian1); // double-vote in same round does not count
        vault.guardianAttestAlive();
        assertEq(vault.attestationVotes(), 1);
        vm.prank(guardian2); // quorum 2-of-3
        vault.guardianAttestAlive();
        assertEq(vault.lastHeartbeat(), block.timestamp);
        assertGt(vault.deadline(), deadlineBefore);
        assertEq(vault.attestationVotes(), 0);
    }

    function test_GuardianVetoQuorumCancelsGrace() public {
        _fund();
        vm.warp(vault.deadline() + 2 days);
        vm.prank(guardian1);
        vault.guardianVeto();
        assertEq(uint256(vault.status()), uint256(StableSuccessionVault.Status.Grace));
        vm.prank(guardian3);
        vault.guardianVeto();
        assertEq(uint256(vault.status()), uint256(StableSuccessionVault.Status.Active));
    }

    function test_VetoBeforeGraceAndStrangerAttestRevert() public {
        vm.prank(guardian1);
        vm.expectRevert(StableSuccessionVault.NotInGrace.selector);
        vault.guardianVeto();
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(StableSuccessionVault.NotGuardian.selector, stranger));
        vault.guardianAttestAlive();
    }

    // ---------------------------------------------------------------- release
    function test_NoEarlyReleaseByAnyone() public {
        _fund();
        uint256 observed = vault.deadline();
        // Before deadline
        vm.expectRevert();
        vault.triggerRelease(observed);
        vm.prank(owner);
        vm.expectRevert();
        vault.triggerRelease(observed);
        vm.prank(trigger);
        vm.expectRevert();
        vault.triggerRelease(observed);
        // During grace: still too early
        vm.warp(vault.deadline() + GRACE - 1);
        vm.prank(trigger);
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.NotReleasable.selector, block.timestamp, vault.graceEnd())
        );
        vault.triggerRelease(observed);
        assertFalse(vault.released());
    }

    function test_StaleDeadlineTriggerReverts() public {
        _fund();
        uint256 staleDeadline = vault.deadline();
        vm.warp(block.timestamp + 10 days);
        vm.prank(owner);
        vault.heartbeat(); // deadline moves; RSC callback for old one is stale
        vm.warp(vault.graceEnd());
        uint256 currentDeadline = vault.deadline();
        vm.prank(trigger);
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.StaleDeadline.selector, staleDeadline, currentDeadline)
        );
        vault.triggerRelease(staleDeadline);
        // Correct observed deadline works.
        vm.prank(trigger);
        vault.triggerRelease(vault.deadline());
        assertTrue(vault.released());
    }

    function test_PermissionlessReleaseAfterGrace() public {
        _fund();
        vm.warp(vault.graceEnd());
        vm.prank(stranger); // fallback if Reactive path is down
        vault.triggerRelease(0);
        assertTrue(vault.released());
    }

    function test_ReleaseSplitsBothTokensWithDustToLast() public {
        vm.startPrank(owner);
        vault.deposit(address(usdc), 100_001); // 0.100001 USDC — dust-prone
        vault.deposit(address(eurc), EURC_5K);
        vm.stopPrank();
        vm.warp(vault.graceEnd());
        vault.triggerRelease(vault.deadline());
        // 60% of 100001 = 60000 (floor), last heir gets remainder 40001.
        assertEq(vault.claimable(heirA, address(usdc)), 60_000);
        assertEq(vault.claimable(heirB, address(usdc)), 40_001);
        assertEq(vault.claimable(heirA, address(eurc)), 3_000e6);
        assertEq(vault.claimable(heirB, address(eurc)), 2_000e6);
        assertEq(vault.accounted(address(usdc)), 0);
        assertEq(vault.totalClaimable(address(usdc)), 100_001);
    }

    function test_DoubleReleaseReverts() public {
        _release();
        uint256 d = vault.deadline();
        vm.expectRevert(StableSuccessionVault.AlreadyReleased.selector);
        vault.triggerRelease(d);
        vm.prank(owner);
        vm.expectRevert(StableSuccessionVault.AlreadyReleased.selector);
        vault.heartbeat();
    }

    // ----------------------------------------------------------------- claims
    function test_ClaimAndClaimAll() public {
        _release();
        vm.prank(heirA);
        vault.claim(address(usdc));
        assertEq(usdc.balanceOf(heirA), 6_000e6);
        vm.prank(heirA);
        vault.claimAll(); // EURC remainder
        assertEq(eurc.balanceOf(heirA), 3_000e6);
        vm.prank(heirA);
        vm.expectRevert(StableSuccessionVault.NothingToClaim.selector);
        vault.claimAll();
    }

    function test_PushClaimOnlyToBeneficiary() public {
        _release();
        vm.prank(stranger);
        vault.pushClaim(heirB, address(usdc));
        assertEq(usdc.balanceOf(heirB), 4_000e6);
        assertEq(usdc.balanceOf(stranger), 0);
    }

    function test_BlocklistedBeneficiaryDoesNotBlockOthers() public {
        _release();
        usdc.setBlocklisted(heirA, true);
        vm.prank(heirA);
        vm.expectRevert(); // compliance revert, claim stays credited
        vault.claim(address(usdc));
        assertEq(vault.claimable(heirA, address(usdc)), 6_000e6);
        vm.prank(heirB); // unaffected
        vault.claim(address(usdc));
        assertEq(usdc.balanceOf(heirB), 4_000e6);
        // EURC claim of heirA also unaffected.
        vm.prank(heirA);
        vault.claim(address(eurc));
        assertEq(eurc.balanceOf(heirA), 3_000e6);
    }

    function test_PauseBlocksDepositsNeverReleaseOrClaims() public {
        _fund();
        vm.prank(owner);
        vault.setPaused(true);
        vm.prank(owner);
        vm.expectRevert(StableSuccessionVault.PausedError.selector);
        vault.deposit(address(usdc), 1e6);
        vm.warp(vault.graceEnd());
        vault.triggerRelease(vault.deadline()); // release despite pause
        vm.prank(heirA);
        vault.claim(address(usdc)); // claim despite pause
        assertEq(usdc.balanceOf(heirA), 6_000e6);
    }

    // ------------------------------------------------------------- CCTP bridge
    function test_ClaimAndBridgeUsdcToBaseDomain() public {
        _release();
        uint32 baseDomain = 6; // CCTP domain for Base
        vm.prank(heirA);
        uint64 nonce = vault.claimAndBridge(address(usdc), 0, baseDomain, heirA, 100, 1000);
        assertEq(nonce, 1);
        assertEq(vault.claimable(heirA, address(usdc)), 0);
        assertEq(messenger.burnCount(), 1);
        (uint256 amount, uint32 dest, bytes32 recipient, address burnToken,, uint256 maxFee, uint32 finality,) =
            messenger.burns(0);
        assertEq(amount, 6_000e6);
        assertEq(dest, baseDomain);
        assertEq(recipient, bytes32(uint256(uint160(heirA))));
        assertEq(burnToken, address(usdc));
        assertEq(maxFee, 100);
        assertEq(finality, 1000);
        assertEq(usdc.balanceOf(address(0xdead)), 6_000e6); // burned via messenger
        assertEq(usdc.allowance(address(vault), address(messenger)), 0);
    }

    function test_ClaimAndBridgePartialEurc() public {
        _release();
        vm.prank(heirB);
        vault.claimAndBridge(address(eurc), 500e6, 0, heirB, 0, 2000); // domain 0 = Ethereum
        assertEq(vault.claimable(heirB, address(eurc)), 1_500e6);
        assertEq(eurc.balanceOf(address(0xdead)), 500e6);
    }

    function test_ClaimAndBridgeGuards() public {
        _release();
        vm.startPrank(heirA);
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.InvalidBridge.selector, "destination is Arc; use claim()")
        );
        vault.claimAndBridge(address(usdc), 0, 26, heirA, 0, 1000);
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.InvalidBridge.selector, "maxFee must be < amount")
        );
        vault.claimAndBridge(address(usdc), 100, 6, heirA, 100, 1000);
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.InvalidBridge.selector, "zero mint recipient")
        );
        vault.claimAndBridge(address(usdc), 100, 6, address(0), 0, 1000);
        vm.expectRevert(
            abi.encodeWithSelector(StableSuccessionVault.InsufficientBalance.selector, 6_001e6, 6_000e6)
        );
        vault.claimAndBridge(address(usdc), 6_001e6, 6, heirA, 0, 1000);
        vm.stopPrank();
        vm.prank(stranger);
        vm.expectRevert(StableSuccessionVault.NothingToClaim.selector);
        vault.claimAndBridge(address(usdc), 0, 6, stranger, 0, 1000);
    }

    // ---------------------------------------------------------------- factory
    function test_FactoryCreatesAndRegistersVault() public {
        StableVaultFactory factory = new StableVaultFactory(address(usdc), address(eurc), address(messenger));
        vm.prank(owner);
        address v = factory.createVault(INACTIVITY, GRACE, _beneficiaries(), _guardians(), 2);
        assertEq(factory.vaultCount(), 1);
        assertEq(factory.vaultsOfCount(owner), 1);
        assertEq(factory.vaultsOf(owner, 0), v);
        assertEq(StableSuccessionVault(payable(v)).owner(), owner);
    }

    // -------------------------------------------------------------------- fuzz
    function testFuzz_SplitConservesTotal(uint256 amount, uint16 bpsA) public {
        amount = bound(amount, 1, 1_000_000e6);
        bpsA = uint16(bound(bpsA, 1, 9999));
        StableSuccessionVault.Beneficiary[] memory b = new StableSuccessionVault.Beneficiary[](2);
        b[0] = StableSuccessionVault.Beneficiary(heirA, bpsA);
        b[1] = StableSuccessionVault.Beneficiary(heirB, uint16(10_000 - bpsA));
        StableSuccessionVault v = new StableSuccessionVault(
            owner, address(usdc), address(eurc), address(messenger), INACTIVITY, GRACE, b, _guardians(), 2
        );
        usdc.mint(owner, amount);
        vm.startPrank(owner);
        usdc.approve(address(v), amount);
        v.deposit(address(usdc), amount);
        vm.stopPrank();
        vm.warp(v.graceEnd());
        v.triggerRelease(v.deadline());
        assertEq(v.claimable(heirA, address(usdc)) + v.claimable(heirB, address(usdc)), amount);
        assertEq(v.totalClaimable(address(usdc)), amount);
    }

    function testFuzz_NoReleaseBeforeGraceEnd(uint256 warpSeconds) public {
        _fund();
        warpSeconds = bound(warpSeconds, 0, INACTIVITY + GRACE - 1);
        vm.warp(block.timestamp + warpSeconds);
        uint256 d = vault.deadline();
        vm.expectRevert();
        vault.triggerRelease(d);
        assertFalse(vault.released());
    }
}
