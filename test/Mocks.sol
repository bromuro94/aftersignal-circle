// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @notice 6-decimal mock stablecoin (USDC/EURC stand-in) with blocklist
///         simulation, mirroring Circle compliance behavior.
contract MockStablecoin {
    string public name;
    string public symbol;
    uint8 public constant decimals = 6;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public blocklisted;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(string memory name_, string memory symbol_) {
        name = name_;
        symbol = symbol_;
    }

    function mint(address to, uint256 amount) external {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function setBlocklisted(address account, bool value) external {
        blocklisted[account] = value;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _move(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        require(allowed >= amount, "allowance");
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        _move(from, to, amount);
        return true;
    }

    function _move(address from, address to, uint256 amount) internal {
        require(!blocklisted[from] && !blocklisted[to], "blocklisted");
        require(balanceOf[from] >= amount, "balance");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}

/// @notice Mock CCTP V2 TokenMessenger: pulls (burns) the token and records
///         the depositForBurn call for assertions.
contract MockTokenMessenger {
    struct Burn {
        uint256 amount;
        uint32 destinationDomain;
        bytes32 mintRecipient;
        address burnToken;
        bytes32 destinationCaller;
        uint256 maxFee;
        uint32 minFinalityThreshold;
        address caller;
    }

    Burn[] public burns;
    uint64 public nextNonce = 1;

    event DepositForBurn(uint64 nonce, uint32 destinationDomain, bytes32 mintRecipient, uint256 amount);

    function depositForBurn(
        uint256 amount,
        uint32 destinationDomain,
        bytes32 mintRecipient,
        address burnToken,
        bytes32 destinationCaller,
        uint256 maxFee,
        uint32 minFinalityThreshold
    ) external returns (uint64 nonce) {
        // Pull + burn, like the real messenger.
        (bool ok, bytes memory data) = burnToken.call(
            abi.encodeWithSignature("transferFrom(address,address,uint256)", msg.sender, address(0xdead), amount)
        );
        require(ok && (data.length == 0 || abi.decode(data, (bool))), "burn pull failed");
        nonce = nextNonce++;
        burns.push(
            Burn(amount, destinationDomain, mintRecipient, burnToken, destinationCaller, maxFee, minFinalityThreshold, msg.sender)
        );
        emit DepositForBurn(nonce, destinationDomain, mintRecipient, amount);
    }

    function burnCount() external view returns (uint256) {
        return burns.length;
    }
}
