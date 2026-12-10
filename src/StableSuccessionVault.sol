// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function decimals() external view returns (uint8);
}

/// @notice Circle CCTP V2 TokenMessenger (subset used for claim-and-bridge).
interface ITokenMessengerV2 {
    function depositForBurn(
        uint256 amount,
        uint32 destinationDomain,
        bytes32 mintRecipient,
        address burnToken,
        bytes32 destinationCaller,
        uint256 maxFee,
        uint32 minFinalityThreshold
    ) external returns (uint64 nonce);
}

/// @title StableSuccessionVault — AfterSignal for Circle Arc
/// @notice Proof-of-life succession vault holding USDC + EURC on Arc.
///         The owner heartbeats; if silence outlasts the inactivity period
///         plus a grace period, the stablecoin balances are credited to
///         beneficiaries (basis-point splits) as pull-payment claims.
///         A beneficiary may claim on Arc or claim-and-bridge via Circle
///         CCTP V2 to another chain in one transaction.
///
/// @dev Safety invariants:
///      - NOBODY can release early: not the owner, not guardians, not the
///        authorized Reactive trigger. Release requires
///        block.timestamp >= lastHeartbeat + inactivityPeriod + gracePeriod.
///      - The authorized trigger (Reactive Network callback sender) must
///        present the deadline it observed; a stale deadline (owner has
///        heartbeated since) reverts. Permissionless release after grace is
///        the fallback if the trigger path is down.
///      - Pause blocks deposits only. It can never block release or claims,
///        so a dead owner cannot leave the vault paused forever.
///      - Pull claims isolate beneficiaries: a blocklisted / reverting
///        beneficiary (USDC/EURC compliance) cannot block the others.
///      - Accounting is internal (`accounted`, `claimable`); tokens forced
///        into the vault outside deposit() are surplus, recoverable by the
///        owner pre-release, and never inflate beneficiary shares.
///      - Arc note: USDC is the native gas token; its ERC-20 interface at
///        0x3600…0000 is a 6-decimal view of the same balance. This vault
///        only ever moves USDC through that ERC-20 interface and rejects
///        plain native transfers, so gas/native accounting cannot be mixed
///        up with inheritance accounting.
contract StableSuccessionVault {
    // ---------------------------------------------------------------- errors
    error NotOwner(address caller);
    error NotGuardian(address caller);
    error ZeroAddress();
    error PeriodTooShort(uint256 period, uint256 minimum);
    error AlreadyReleased();
    error NotReleasable(uint256 nowTs, uint256 releasableAt);
    error StaleDeadline(uint256 observed, uint256 current);
    error UnsupportedToken(address token);
    error InsufficientBalance(uint256 requested, uint256 available);
    error InvalidBeneficiaries(string reason);
    error InvalidGuardians(string reason);
    error NothingToClaim();
    error PausedError();
    error Reentrant();
    error NotInGrace();
    error UseDeposit();
    error InvalidBridge(string reason);
    error TransferFailed();

    // ---------------------------------------------------------------- events
    // Liveness events end with (timestamp, deadline, graceEnd) so a Reactive
    // Smart Contract can mirror vault state by decoding the last three words
    // uniformly — same convention as AfterSignal v2 on Base.
    event Heartbeat(address indexed actor, uint256 timestamp, uint256 deadline, uint256 graceEnd);
    event Deposited(
        address indexed token, uint256 amount, uint256 timestamp, uint256 deadline, uint256 graceEnd
    );
    event Withdrawn(
        address indexed token, uint256 amount, uint256 timestamp, uint256 deadline, uint256 graceEnd
    );
    event Configured(uint256 timestamp, uint256 deadline, uint256 graceEnd);
    event ReleaseCancelled(address indexed actor, uint256 timestamp, uint256 deadline, uint256 graceEnd);
    event GraceEntered(uint256 deadline, uint256 graceEnd);
    event Released(uint256 usdcTotal, uint256 eurcTotal, uint256 timestamp);
    event ClaimCredited(address indexed beneficiary, address indexed token, uint256 amount);
    event Claimed(address indexed beneficiary, address indexed token, uint256 amount);
    event ClaimBridged(
        address indexed beneficiary,
        address indexed token,
        uint256 amount,
        uint32 destinationDomain,
        address mintRecipient,
        uint64 nonce
    );
    event GuardianAttested(address indexed guardian, uint256 votes, uint256 threshold);
    event GuardianVetoed(address indexed guardian, uint256 votes, uint256 threshold);
    event TriggerSet(address indexed trigger, bool authorized);
    event PausedChanged(bool paused);
    event SurplusRecovered(address indexed token, uint256 amount);

    // ----------------------------------------------------------------- types
    struct Beneficiary {
        address account;
        uint16 bps; // share in basis points; all shares sum to 10_000
    }

    enum Status {
        Active, // before deadline
        Grace, // deadline passed, grace running — heartbeat/veto still cancels
        Releasable, // grace expired, release() may be called
        Released
    }

    // ------------------------------------------------------------- constants
    uint256 public constant MIN_INACTIVITY_PERIOD = 60; // testnet-demo friendly; use days in prod
    uint256 public constant MAX_BENEFICIARIES = 10;
    uint256 public constant MAX_GUARDIANS = 10;
    uint256 public constant BPS_TOTAL = 10_000;
    uint32 public constant ARC_CCTP_DOMAIN = 26;

    // ----------------------------------------------------------------- state
    address public immutable owner;
    address public immutable usdc;
    address public immutable eurc;
    ITokenMessengerV2 public immutable tokenMessenger;

    uint256 public inactivityPeriod;
    uint256 public gracePeriod;
    uint256 public lastHeartbeat;
    bool public released;
    bool public paused;
    bool public graceAnnounced;

    Beneficiary[] public beneficiaries;
    address[] public guardians;
    mapping(address => bool) public isGuardian;
    uint256 public guardianThreshold; // M of N; 0 = guardians disabled

    /// @notice Internal accounting, per token (usdc / eurc only).
    mapping(address => uint256) public accounted; // pre-release inheritance
    mapping(address => mapping(address => uint256)) public claimable; // [beneficiary][token]
    mapping(address => uint256) public totalClaimable; // per token

    /// @notice Reactive callback senders / keepers allowed to trigger with a
    ///         deadline check. Authorization grants NO early-release power.
    mapping(address => bool) public authorizedTrigger;

    uint256 public attestationRound;
    mapping(address => uint256) public attestedRound;
    uint256 public attestationVotes;
    mapping(address => uint256) public vetoedForDeadline;
    uint256 public vetoVotes;

    uint256 private _lock = 1;

    // -------------------------------------------------------------- modifiers
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }
    modifier notReleased() {
        if (released) revert AlreadyReleased();
        _;
    }
    modifier whenNotPaused() {
        if (paused) revert PausedError();
        _;
    }
    modifier nonReentrant() {
        if (_lock != 1) revert Reentrant();
        _lock = 2;
        _;
        _lock = 1;
    }

    // ------------------------------------------------------------ constructor
    constructor(
        address owner_,
        address usdc_,
        address eurc_,
        address tokenMessenger_,
        uint256 inactivityPeriod_,
        uint256 gracePeriod_,
        Beneficiary[] memory beneficiaries_,
        address[] memory guardians_,
        uint256 guardianThreshold_
    ) {
        if (owner_ == address(0) || usdc_ == address(0) || eurc_ == address(0) || tokenMessenger_ == address(0)) {
            revert ZeroAddress();
        }
        if (usdc_ == eurc_) revert UnsupportedToken(eurc_);
        if (inactivityPeriod_ < MIN_INACTIVITY_PERIOD) {
            revert PeriodTooShort(inactivityPeriod_, MIN_INACTIVITY_PERIOD);
        }
        owner = owner_;
        usdc = usdc_;
        eurc = eurc_;
        tokenMessenger = ITokenMessengerV2(tokenMessenger_);
        inactivityPeriod = inactivityPeriod_;
        gracePeriod = gracePeriod_;
        lastHeartbeat = block.timestamp;
        _setBeneficiaries(beneficiaries_);
        _setGuardians(guardians_, guardianThreshold_);
        emit Configured(block.timestamp, deadline(), graceEnd());
    }

    /// @dev Plain native transfers are rejected: on Arc native value IS USDC,
    ///      and unaccounted native deposits would corrupt share accounting.
    receive() external payable {
        revert UseDeposit();
    }

    // ------------------------------------------------------------------ views
    function deadline() public view returns (uint256) {
        return lastHeartbeat + inactivityPeriod;
    }

    function graceEnd() public view returns (uint256) {
        return deadline() + gracePeriod;
    }

    function status() public view returns (Status) {
        if (released) return Status.Released;
        if (block.timestamp >= graceEnd()) return Status.Releasable;
        if (block.timestamp >= deadline()) return Status.Grace;
        return Status.Active;
    }

    function beneficiaryCount() external view returns (uint256) {
        return beneficiaries.length;
    }

    function guardianCount() external view returns (uint256) {
        return guardians.length;
    }

    function surplus(address token) public view returns (uint256) {
        _requireSupported(token);
        uint256 actual = IERC20(token).balanceOf(address(this));
        uint256 owed = accounted[token] + totalClaimable[token];
        return actual > owed ? actual - owed : 0;
    }

    // -------------------------------------------------------------- heartbeat
    /// @notice Owner proof-of-life. Also cancels a pending release in grace.
    function heartbeat() external onlyOwner notReleased {
        _heartbeat(msg.sender);
    }

    /// @notice Guardians attest the owner is alive; M-of-N quorum heartbeats.
    function guardianAttestAlive() external notReleased {
        if (!isGuardian[msg.sender]) revert NotGuardian(msg.sender);
        if (attestedRound[msg.sender] != attestationRound) {
            attestedRound[msg.sender] = attestationRound;
            attestationVotes++;
            emit GuardianAttested(msg.sender, attestationVotes, guardianThreshold);
            if (guardianThreshold > 0 && attestationVotes >= guardianThreshold) {
                _heartbeat(msg.sender);
            }
        }
    }

    /// @notice During grace, M-of-N guardians may veto the release (e.g. the
    ///         owner is alive but incapacitated / travelling without keys).
    function guardianVeto() external notReleased {
        if (!isGuardian[msg.sender]) revert NotGuardian(msg.sender);
        if (status() != Status.Grace) revert NotInGrace();
        if (vetoedForDeadline[msg.sender] != deadline()) {
            vetoedForDeadline[msg.sender] = deadline();
            vetoVotes++;
            emit GuardianVetoed(msg.sender, vetoVotes, guardianThreshold);
            if (guardianThreshold > 0 && vetoVotes >= guardianThreshold) {
                emit ReleaseCancelled(msg.sender, block.timestamp, deadline(), graceEnd());
                _heartbeat(msg.sender);
            }
        }
    }

    function _heartbeat(address actor) internal {
        lastHeartbeat = block.timestamp;
        graceAnnounced = false;
        attestationRound++;
        attestationVotes = 0;
        vetoVotes = 0;
        emit Heartbeat(actor, block.timestamp, deadline(), graceEnd());
    }

    // ------------------------------------------------------------------ funds
    /// @notice Deposit USDC or EURC. A deposit is also a heartbeat.
    function deposit(address token, uint256 amount) external onlyOwner notReleased whenNotPaused nonReentrant {
        _requireSupported(token);
        if (amount == 0) revert InsufficientBalance(0, 0);
        uint256 before = IERC20(token).balanceOf(address(this));
        if (!IERC20(token).transferFrom(msg.sender, address(this), amount)) revert TransferFailed();
        uint256 received = IERC20(token).balanceOf(address(this)) - before;
        if (received == 0) revert TransferFailed();
        accounted[token] += received; // account what actually arrived
        _heartbeat(msg.sender);
        emit Deposited(token, received, block.timestamp, deadline(), graceEnd());
    }

    function withdraw(address token, uint256 amount) external onlyOwner notReleased nonReentrant {
        _requireSupported(token);
        if (amount > accounted[token]) revert InsufficientBalance(amount, accounted[token]);
        accounted[token] -= amount;
        if (!IERC20(token).transfer(owner, amount)) revert TransferFailed();
        emit Withdrawn(token, amount, block.timestamp, deadline(), graceEnd());
    }

    /// @notice Recover tokens sent outside deposit() (never beneficiary funds).
    function recoverSurplus(address token) external onlyOwner notReleased nonReentrant {
        uint256 amount = surplus(token);
        if (amount == 0) revert NothingToClaim();
        if (!IERC20(token).transfer(owner, amount)) revert TransferFailed();
        emit SurplusRecovered(token, amount);
    }

    // ----------------------------------------------------------------- config
    // Owner config is immediate by design: the owner can always withdraw
    // pre-release, so a timelock would not protect beneficiaries from the
    // owner — it would only add a failure mode. (Same reasoning as v2 docs.)
    function setPeriods(uint256 inactivityPeriod_, uint256 gracePeriod_) external onlyOwner notReleased {
        if (inactivityPeriod_ < MIN_INACTIVITY_PERIOD) {
            revert PeriodTooShort(inactivityPeriod_, MIN_INACTIVITY_PERIOD);
        }
        inactivityPeriod = inactivityPeriod_;
        gracePeriod = gracePeriod_;
        emit Configured(block.timestamp, deadline(), graceEnd());
    }

    function setBeneficiaries(Beneficiary[] calldata beneficiaries_) external onlyOwner notReleased {
        _setBeneficiaries(beneficiaries_);
        emit Configured(block.timestamp, deadline(), graceEnd());
    }

    function setGuardians(address[] calldata guardians_, uint256 threshold_) external onlyOwner notReleased {
        _setGuardians(guardians_, threshold_);
        emit Configured(block.timestamp, deadline(), graceEnd());
    }

    function setAuthorizedTrigger(address trigger, bool authorized) external onlyOwner notReleased {
        if (trigger == address(0)) revert ZeroAddress();
        authorizedTrigger[trigger] = authorized;
        emit TriggerSet(trigger, authorized);
    }

    /// @notice Pause deposits only — never release, never claims.
    function setPaused(bool paused_) external onlyOwner {
        paused = paused_;
        emit PausedChanged(paused_);
    }

    function _setBeneficiaries(Beneficiary[] memory list) internal {
        if (list.length == 0 || list.length > MAX_BENEFICIARIES) {
            revert InvalidBeneficiaries("count");
        }
        uint256 totalBps;
        for (uint256 i = 0; i < list.length; i++) {
            if (list[i].account == address(0)) revert InvalidBeneficiaries("zero address");
            if (list[i].bps == 0) revert InvalidBeneficiaries("zero bps");
            for (uint256 j = i + 1; j < list.length; j++) {
                if (list[i].account == list[j].account) revert InvalidBeneficiaries("duplicate");
            }
            totalBps += list[i].bps;
        }
        if (totalBps != BPS_TOTAL) revert InvalidBeneficiaries("bps must sum to 10000");
        delete beneficiaries;
        for (uint256 i = 0; i < list.length; i++) beneficiaries.push(list[i]);
    }

    function _setGuardians(address[] memory list, uint256 threshold) internal {
        if (list.length > MAX_GUARDIANS) revert InvalidGuardians("count");
        if (list.length == 0) {
            if (threshold != 0) revert InvalidGuardians("threshold without guardians");
        } else if (threshold == 0 || threshold > list.length) {
            revert InvalidGuardians("threshold out of range");
        }
        for (uint256 i = 0; i < guardians.length; i++) isGuardian[guardians[i]] = false;
        delete guardians;
        for (uint256 i = 0; i < list.length; i++) {
            if (list[i] == address(0)) revert InvalidGuardians("zero address");
            if (list[i] == owner) revert InvalidGuardians("owner cannot be guardian");
            if (isGuardian[list[i]]) revert InvalidGuardians("duplicate");
            isGuardian[list[i]] = true;
            guardians.push(list[i]);
        }
        guardianThreshold = threshold;
        attestationRound++;
        attestationVotes = 0;
        vetoVotes = 0;
    }

    // ---------------------------------------------------------------- release
    /// @notice Announce grace entry (event for indexers / Reactive mirror).
    function enterGrace() external notReleased {
        if (status() != Status.Grace) revert NotInGrace();
        if (!graceAnnounced) {
            graceAnnounced = true;
            emit GraceEntered(deadline(), graceEnd());
        }
    }

    /// @notice Release entry point for the Reactive trigger and for anyone.
    /// @param observedDeadline Deadline the caller observed. Authorized
    ///        triggers must match the current deadline (stale-callback
    ///        protection); permissionless callers are checked only against
    ///        the clock. Either way, release before graceEnd always reverts.
    function triggerRelease(uint256 observedDeadline) external notReleased nonReentrant {
        if (authorizedTrigger[msg.sender] && observedDeadline != deadline()) {
            revert StaleDeadline(observedDeadline, deadline());
        }
        if (block.timestamp < graceEnd()) revert NotReleasable(block.timestamp, graceEnd());
        _release();
    }

    function _release() internal {
        released = true;
        uint256 usdcTotal = accounted[usdc];
        uint256 eurcTotal = accounted[eurc];
        accounted[usdc] = 0;
        accounted[eurc] = 0;
        _credit(usdc, usdcTotal);
        _credit(eurc, eurcTotal);
        emit Released(usdcTotal, eurcTotal, block.timestamp);
    }

    function _credit(address token, uint256 total) internal {
        if (total == 0) return;
        uint256 credited;
        uint256 n = beneficiaries.length;
        for (uint256 i = 0; i < n; i++) {
            // Last beneficiary receives the rounding remainder (dust-safe).
            uint256 share =
                i == n - 1 ? total - credited : (total * beneficiaries[i].bps) / BPS_TOTAL;
            credited += share;
            if (share > 0) {
                claimable[beneficiaries[i].account][token] += share;
                totalClaimable[token] += share;
                emit ClaimCredited(beneficiaries[i].account, token, share);
            }
        }
    }

    // ----------------------------------------------------------------- claims
    /// @notice Pull-claim one token to the caller (beneficiary).
    function claim(address token) external nonReentrant {
        _claim(msg.sender, token, claimable[msg.sender][token]);
    }

    /// @notice Pull-claim both USDC and EURC.
    function claimAll() external nonReentrant {
        uint256 u = claimable[msg.sender][usdc];
        uint256 e = claimable[msg.sender][eurc];
        if (u == 0 && e == 0) revert NothingToClaim();
        if (u > 0) _claim(msg.sender, usdc, u);
        if (e > 0) _claim(msg.sender, eurc, e);
    }

    /// @notice Anyone may push a beneficiary's claim to that beneficiary
    ///         (convenience; funds can only ever go to the beneficiary).
    function pushClaim(address beneficiary, address token) external nonReentrant {
        _claim(beneficiary, token, claimable[beneficiary][token]);
    }

    function _claim(address beneficiary, address token, uint256 amount) internal {
        _requireSupported(token);
        if (amount == 0) revert NothingToClaim();
        claimable[beneficiary][token] -= amount;
        totalClaimable[token] -= amount;
        if (!IERC20(token).transfer(beneficiary, amount)) revert TransferFailed();
        emit Claimed(beneficiary, token, amount);
    }

    /// @notice Claim-and-bridge via Circle CCTP V2: burn USDC/EURC on Arc
    ///         (domain 26) and mint natively to `mintRecipient` on the
    ///         destination domain. This is the Circle integration surface:
    ///         inheritance settles on Arc, heirs receive on their own chain.
    /// @param amount 0 = claim the full claimable balance of `token`.
    /// @param maxFee CCTP fast-transfer fee cap (must be < amount).
    /// @param minFinalityThreshold 1000 = fast, 2000 = finalized (CCTP V2).
    function claimAndBridge(
        address token,
        uint256 amount,
        uint32 destinationDomain,
        address mintRecipient,
        uint256 maxFee,
        uint32 minFinalityThreshold
    ) external nonReentrant returns (uint64 nonce) {
        _requireSupported(token);
        if (destinationDomain == ARC_CCTP_DOMAIN) revert InvalidBridge("destination is Arc; use claim()");
        if (mintRecipient == address(0)) revert InvalidBridge("zero mint recipient");
        uint256 available = claimable[msg.sender][token];
        if (amount == 0) amount = available;
        if (amount == 0) revert NothingToClaim();
        if (amount > available) revert InsufficientBalance(amount, available);
        if (maxFee >= amount) revert InvalidBridge("maxFee must be < amount");

        claimable[msg.sender][token] -= amount;
        totalClaimable[token] -= amount;

        if (!IERC20(token).approve(address(tokenMessenger), amount)) revert TransferFailed();
        nonce = tokenMessenger.depositForBurn(
            amount,
            destinationDomain,
            bytes32(uint256(uint160(mintRecipient))),
            token,
            bytes32(0), // destinationCaller: anyone may relay receiveMessage
            maxFee,
            minFinalityThreshold
        );
        // Clear any residual allowance (messenger should consume it fully).
        IERC20(token).approve(address(tokenMessenger), 0);
        emit ClaimBridged(msg.sender, token, amount, destinationDomain, mintRecipient, nonce);
    }

    function _requireSupported(address token) internal view {
        if (token != usdc && token != eurc) revert UnsupportedToken(token);
    }
}
