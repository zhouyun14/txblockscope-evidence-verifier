// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/**
 * Representative & Faithful Solidity Implementations of Real-World Stablecoin / RWA
 * Transaction-Blocking Paradigms and Documented Vulnerability Classes.
 * (Paired alongside verified Mainnet bytecode fixtures for Circle USDC v2.2, Legacy USDT, and Tokeny ERC-3643 T-REX.)
 */

/// 1. Paxos / PYUSD-style AssetProtection Token (bidirectional freeze + approve lock + wipeFrozenAddress)
contract PaxosStylePYUSD {
    string public constant name = "PayPal USD (Paxos Model)";
    string public constant symbol = "mPYUSD";
    uint8 public constant decimals = 6;

    address public owner;
    address public assetProtectionRole;
    bool public paused;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public isFrozen;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event AddressFrozen(address indexed addr);
    event AddressUnfrozen(address indexed addr);
    event FrozenAddressWiped(address indexed addr);

    modifier onlyAssetProtection() {
        require(msg.sender == assetProtectionRole || msg.sender == owner, "onlyAssetProtection");
        _;
    }

    modifier whenNotPaused() {
        require(!paused, "whenNotPaused");
        _;
    }

    constructor(uint256 initialSupply) {
        owner = msg.sender;
        assetProtectionRole = msg.sender;
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
        emit Transfer(address(0), msg.sender, initialSupply);
    }

    function pause() external onlyAssetProtection { paused = true; }
    function unpause() external onlyAssetProtection { paused = false; }

    function freeze(address addr) external onlyAssetProtection {
        require(!isFrozen[addr], "address already frozen");
        isFrozen[addr] = true;
        emit AddressFrozen(addr);
    }

    function unfreeze(address addr) external onlyAssetProtection {
        require(isFrozen[addr], "address already unfrozen");
        isFrozen[addr] = false;
        emit AddressUnfrozen(addr);
    }

    function wipeFrozenAddress(address addr) external onlyAssetProtection {
        require(isFrozen[addr], "address is not frozen");
        uint256 bal = balanceOf[addr];
        balanceOf[addr] = 0;
        totalSupply -= bal;
        emit FrozenAddressWiped(addr);
        emit Transfer(addr, address(0), bal);
    }

    function approve(address spender, uint256 value) external whenNotPaused returns (bool) {
        require(!isFrozen[msg.sender] && !isFrozen[spender], "address frozen");
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transfer(address to, uint256 value) external whenNotPaused returns (bool) {
        require(to != address(0), "cannot transfer to address zero");
        require(!isFrozen[to] && !isFrozen[msg.sender], "address frozen");
        require(value <= balanceOf[msg.sender], "insufficient funds");
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        emit Transfer(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external whenNotPaused returns (bool) {
        require(to != address(0), "cannot transfer to address zero");
        require(!isFrozen[to] && !isFrozen[from] && !isFrozen[msg.sender], "address frozen");
        require(value <= balanceOf[from], "insufficient funds");
        require(value <= allowance[from][msg.sender], "insufficient allowance");
        balanceOf[from] -= value;
        balanceOf[to] += value;
        allowance[from][msg.sender] -= value;
        emit Transfer(from, to, value);
        return true;
    }
}

/// 2. PAXG-style RWA Token (bidirectional freeze + transfer fee bps + wipeFrozenAddress)
contract PaxGoldStyleRWA {
    string public constant name = "Paxos Gold RWA Model";
    string public constant symbol = "mPAXG";
    uint8 public constant decimals = 6;

    address public assetProtectionRole;
    address public feeRecipient;
    uint256 public feePartsPerMillion = 200; // 0.02%
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public isFrozen;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event AddressFrozen(address indexed addr);

    constructor(uint256 initialSupply) {
        assetProtectionRole = msg.sender;
        feeRecipient = msg.sender;
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
    }

    function freeze(address addr) external {
        require(msg.sender == assetProtectionRole, "unauthorized");
        isFrozen[addr] = true;
        emit AddressFrozen(addr);
    }

    function unfreeze(address addr) external {
        require(msg.sender == assetProtectionRole, "unauthorized");
        isFrozen[addr] = false;
    }

    function wipeFrozenAddress(address addr) external {
        require(msg.sender == assetProtectionRole && isFrozen[addr], "not frozen");
        uint256 bal = balanceOf[addr];
        balanceOf[addr] = 0;
        totalSupply -= bal;
        emit Transfer(addr, address(0), bal);
    }

    function approve(address spender, uint256 value) external returns (bool) {
        require(!isFrozen[msg.sender] && !isFrozen[spender], "address frozen");
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function _moveWithFee(address from, address to, uint256 value) internal {
        require(to != address(0), "zero to");
        require(!isFrozen[from] && !isFrozen[to] && !isFrozen[msg.sender], "address frozen");
        require(balanceOf[from] >= value, "insufficient balance");
        uint256 fee = (value * feePartsPerMillion) / 1_000_000;
        uint256 net = value - fee;
        balanceOf[from] -= value;
        balanceOf[to] += net;
        if (fee > 0) balanceOf[feeRecipient] += fee;
        emit Transfer(from, to, net);
    }

    function transfer(address to, uint256 value) external returns (bool) {
        _moveWithFee(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        require(allowance[from][msg.sender] >= value, "insufficient allowance");
        allowance[from][msg.sender] -= value;
        _moveWithFee(from, to, value);
        return true;
    }
}

/// 3. Vulnerability Class A: Residual Allowance / Missing `from` Check in transferFrom
/// Blocks `msg.sender` and `to`, but forgets `from` in `transferFrom` (and allows `approve` while unblocked or even blocked).
/// A pre-approved accomplice can drain 100% of a blacklisted holder's balance AFTER freeze!
contract AllowanceBypassToken {
    string public constant name = "Allowance-Bypass Vulnerable USD";
    string public constant symbol = "vABUSD";
    uint8 public constant decimals = 6;

    address public complianceAdmin;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public blacklisted;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Blacklisted(address indexed account);

    constructor(uint256 initialSupply) {
        complianceAdmin = msg.sender;
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
    }

    function blacklist(address account) external {
        require(msg.sender == complianceAdmin, "unauthorized");
        blacklisted[account] = true;
        emit Blacklisted(account);
    }

    function unBlacklist(address account) external {
        require(msg.sender == complianceAdmin, "unauthorized");
        blacklisted[account] = false;
    }

    function approve(address spender, uint256 value) external returns (bool) {
        // Bug 1: approve does not check blacklisted[msg.sender]
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transfer(address to, uint256 value) external returns (bool) {
        require(!blacklisted[msg.sender] && !blacklisted[to], "blacklisted");
        require(balanceOf[msg.sender] >= value, "insufficient");
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        emit Transfer(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        // Bug 2: Checks msg.sender (spender) and to, but omits !blacklisted[from]!
        require(!blacklisted[msg.sender] && !blacklisted[to], "blacklisted");
        require(allowance[from][msg.sender] >= value && balanceOf[from] >= value, "insufficient");
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
        return true;
    }
}

/// 4. Vulnerability Class B: Sender-Only / Relay-Vulnerable Check (`tx.origin` + missing `to`)
/// Blocks `tx.origin` instead of `from` in delegated flows and omits `to` check.
contract OriginOnlyBlacklistToken {
    string public constant name = "Origin-Check Vulnerable Token";
    string public constant symbol = "vORIG";
    uint8 public constant decimals = 6;

    address public admin;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public isBlackListed;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(uint256 initialSupply) {
        admin = msg.sender;
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
    }

    function addBlackList(address evilUser) external {
        require(msg.sender == admin, "unauthorized");
        isBlackListed[evilUser] = true;
    }

    function removeBlackList(address clearedUser) external {
        require(msg.sender == admin, "unauthorized");
        isBlackListed[clearedUser] = false;
    }

    function approve(address spender, uint256 value) external returns (bool) {
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transfer(address to, uint256 value) external returns (bool) {
        require(!isBlackListed[tx.origin], "origin blacklisted");
        require(balanceOf[msg.sender] >= value, "insufficient");
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        emit Transfer(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        // Flaw: checks tx.origin only! An unblacklisted relayer/contract triggered by clean EOA moves blacklisted `from` funds!
        require(!isBlackListed[tx.origin], "origin blacklisted");
        require(allowance[from][msg.sender] >= value && balanceOf[from] >= value, "insufficient");
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
        return true;
    }
}

/// 5. Global Pause-Only Emergency Token (No surgical address freeze -> 100% collateral UX freeze)
contract GlobalPauseOnlyToken {
    string public constant name = "Emergency Pause-Only Token";
    string public constant symbol = "mPAUSE";
    uint8 public constant decimals = 6;

    address public guardian;
    bool public paused;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(uint256 initialSupply) {
        guardian = msg.sender;
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
    }

    function pause() external { require(msg.sender == guardian, "unauthorized"); paused = true; }
    function unpause() external { require(msg.sender == guardian, "unauthorized"); paused = false; }

    function approve(address spender, uint256 value) external returns (bool) {
        require(!paused, "paused");
        allowance[msg.sender][spender] = value;
        return true;
    }

    function transfer(address to, uint256 value) external returns (bool) {
        require(!paused, "paused");
        require(balanceOf[msg.sender] >= value, "insufficient");
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        emit Transfer(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        require(!paused, "paused");
        require(allowance[from][msg.sender] >= value && balanceOf[from] >= value, "insufficient");
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
        return true;
    }
}

/// 6. Contract-Hook Guarded Token (Blocks unapproved smart-contract wrappers/pools + full bidirectional freeze + seize)
contract ContractGuardCompliantToken {
    string public constant name = "Contract-Guarded Compliant USD";
    string public constant symbol = "cgUSD";
    uint8 public constant decimals = 6;

    address public complianceOfficer;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public frozen;
    mapping(address => bool) public approvedContract;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(uint256 initialSupply) {
        complianceOfficer = msg.sender;
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
    }

    function setContractApproved(address target, bool ok) external {
        require(msg.sender == complianceOfficer, "unauthorized");
        approvedContract[target] = ok;
    }

    function freeze(address account) external {
        require(msg.sender == complianceOfficer, "unauthorized");
        frozen[account] = true;
    }

    function unfreeze(address account) external {
        require(msg.sender == complianceOfficer, "unauthorized");
        frozen[account] = false;
    }

    function seizeFrozenFunds(address account, address treasury) external {
        require(msg.sender == complianceOfficer && frozen[account] && !frozen[treasury], "invalid seize");
        uint256 bal = balanceOf[account];
        balanceOf[account] = 0;
        balanceOf[treasury] += bal;
        emit Transfer(account, treasury, bal);
    }

    function _checkParties(address from, address to, address spender) internal view {
        require(!frozen[from] && !frozen[to] && !frozen[spender], "party frozen");
        if (to.code.length > 0) {
            require(approvedContract[to], "unapproved contract receiver");
        }
        if (from.code.length > 0) {
            require(approvedContract[from], "unapproved contract sender");
        }
    }

    function approve(address spender, uint256 value) external returns (bool) {
        require(!frozen[msg.sender] && !frozen[spender], "party frozen");
        if (spender.code.length > 0) {
            require(approvedContract[spender], "unapproved contract spender");
        }
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transfer(address to, uint256 value) external returns (bool) {
        _checkParties(msg.sender, to, msg.sender);
        require(balanceOf[msg.sender] >= value, "insufficient");
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        emit Transfer(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        _checkParties(from, to, msg.sender);
        require(allowance[from][msg.sender] >= value && balanceOf[from] >= value, "insufficient");
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
        return true;
    }
}
