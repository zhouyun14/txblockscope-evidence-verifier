// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

contract CourseToken {
    string public constant name = "Course HKD";
    string public constant symbol = "CHKD";
    uint8 public constant decimals = 2;
    uint256 public immutable totalSupply;
    address public immutable authority;
    bool public immutable trackConfirmations;
    uint64 public immutable maxConfirmationAge;
    uint64 public confirmationHeight;
    mapping(address => bool) public blocked;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);
    event AddressBlocked(address indexed account);
    event ListConfirmed(uint64 indexed sourceHeight);

    constructor(address administrator, address[] memory holders, uint256 supply, bool track, uint64 maxAge) {
        authority = administrator;
        trackConfirmations = track;
        maxConfirmationAge = maxAge;
        totalSupply = supply * holders.length;
        for (uint256 i = 0; i < holders.length; i++) {
            balanceOf[holders[i]] += supply;
            emit Transfer(address(0), holders[i], supply);
        }
    }

    function addBlocked(address[] calldata accounts) external {
        require(msg.sender == authority, "unauthorized authority");
        require(!trackConfirmations, "invalid confirmation height");
        addAddresses(accounts);
    }

    function confirmList(uint64 sourceHeight, address[] calldata accounts) external {
        require(msg.sender == authority, "unauthorized authority");
        require(trackConfirmations && sourceHeight > confirmationHeight && sourceHeight <= block.number,
            "invalid confirmation height");
        addAddresses(accounts);
        confirmationHeight = sourceHeight;
        emit ListConfirmed(sourceHeight);
    }

    function addAddresses(address[] calldata accounts) private {
        for (uint256 i = 0; i < accounts.length; i++) {
            address account = accounts[i];
            if (!blocked[account]) {
                blocked[account] = true;
                emit AddressBlocked(account);
            }
        }
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        move(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(allowance[from][msg.sender] >= amount, "insufficient allowance");
        move(from, to, amount);
        allowance[from][msg.sender] -= amount;
        emit Approval(from, msg.sender, allowance[from][msg.sender]);
        return true;
    }

    function move(address from, address to, uint256 amount) private {
        require(to != address(0), "zero recipient");
        require(!blocked[to], "recipient blacklisted");
        if (amount != 0 && trackConfirmations && maxConfirmationAge != 0) {
            require(confirmationHeight != 0 && confirmationHeight <= block.number &&
                block.number - confirmationHeight <= maxConfirmationAge, "sanctions list expired");
        }
        require(balanceOf[from] >= amount, "insufficient balance");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}

interface IFungibleTransfer {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

interface IHKD {
    function transfer(address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function transferWithTravelRule(address to, uint256 amount, bytes calldata payload) external returns (bool);
    function transferFromWithTravelRule(address from, address to, uint256 amount, bytes calldata payload) external returns (bool);
}

contract Forwarder {
    // The authorized owner initiates the transfer using this contract's allowance.
    function forward(address asset, bool nativeHKD, address to, uint256 amount, bytes calldata payload) external {
        if (nativeHKD) {
            require(IHKD(asset).transferFromWithTravelRule(msg.sender, to, amount, payload), "forward failed");
        } else {
            require(IFungibleTransfer(asset).transferFrom(msg.sender, to, amount), "forward failed");
        }
    }
}

contract WrapperMock {
    address public immutable asset;
    bool public immutable nativeHKD;
    mapping(address => uint256) public balanceOf;

    event ReceiptTransfer(address indexed from, address indexed to, uint256 amount);

    constructor(address underlying, bool isNativeHKD) {
        asset = underlying;
        nativeHKD = isNativeHKD;
    }

    function deposit(uint256 amount, bytes calldata payload) external {
        if (nativeHKD) {
            require(IHKD(asset).transferFromWithTravelRule(msg.sender, address(this), amount, payload), "deposit failed");
        } else {
            require(IFungibleTransfer(asset).transferFrom(msg.sender, address(this), amount), "deposit failed");
        }
        balanceOf[msg.sender] += amount;
        emit ReceiptTransfer(address(0), msg.sender, amount);
    }

    function transferReceipt(address to, uint256 amount) external {
        require(to != address(0), "zero recipient");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        emit ReceiptTransfer(msg.sender, to, amount);
    }

    function redeem(uint256 amount, bytes calldata payload) external {
        balanceOf[msg.sender] -= amount;
        if (nativeHKD) {
            require(IHKD(asset).transferWithTravelRule(msg.sender, amount, payload), "redeem failed");
        } else {
            require(IFungibleTransfer(asset).transfer(msg.sender, amount), "redeem failed");
        }
        emit ReceiptTransfer(msg.sender, address(0), amount);
    }
}

interface ILiquidityPair {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function burn(address to) external returns (uint256, uint256);
}

contract LiquidityExit {
    // Keep the position transfer and withdrawal atomic, including on rejection.
    function withdraw(address pair, uint256 liquidity, address recipient) external {
        require(ILiquidityPair(pair).transferFrom(msg.sender, pair, liquidity), "LP transfer failed");
        ILiquidityPair(pair).burn(recipient);
    }
}
