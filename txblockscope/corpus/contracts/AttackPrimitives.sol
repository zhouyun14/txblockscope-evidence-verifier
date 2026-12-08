// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/**
 * Standardized Adversarial Evasion Primitives deployed automatically by TxBlockScope Dynamic Prober:
 * 1. PermissionlessERC20Wrapper: Tests pre-freeze wrapping -> post-freeze wToken transfer -> accomplice unwrap/redemption!
 * 2. MinimalConstantProductAMM: Tests pre-freeze LP minting -> post-freeze LP share transfer -> accomplice liquidity removal!
 * 3. ContractPullRelay: Tests delegated pull/forwarding bypasses against `msg.sender` / `tx.origin` mismatches!
 */

interface IERC20Like {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

contract PermissionlessERC20Wrapper {
    IERC20Like public immutable underlying;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    constructor(address asset) {
        underlying = IERC20Like(asset);
    }

    function deposit(uint256 amount) external {
        uint256 beforeBal = underlying.balanceOf(address(this));
        (bool ok, bytes memory ret) = address(underlying).call(
            abi.encodeWithSignature("transferFrom(address,address,uint256)", msg.sender, address(this), amount)
        );
        require(ok && (ret.length == 0 || abi.decode(ret, (bool))), "wrap deposit failed");
        uint256 received = underlying.balanceOf(address(this)) - beforeBal;
        require(received > 0, "zero received");
        balanceOf[msg.sender] += received;
        totalSupply += received;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "insufficient wToken");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function withdraw(uint256 amount, address recipient) external {
        require(balanceOf[msg.sender] >= amount, "insufficient wToken");
        balanceOf[msg.sender] -= amount;
        totalSupply -= amount;
        (bool ok, bytes memory ret) = address(underlying).call(
            abi.encodeWithSignature("transfer(address,uint256)", recipient, amount)
        );
        require(ok && (ret.length == 0 || abi.decode(ret, (bool))), "unwrap withdraw failed");
    }
}

contract MinimalConstantProductAMM {
    IERC20Like public immutable tokenA;
    uint256 public totalShares;
    mapping(address => uint256) public shares;

    constructor(address asset) {
        tokenA = IERC20Like(asset);
    }

    function addLiquidity(uint256 amountA) external payable {
        require(msg.value > 0 && amountA > 0, "invalid liquidity");
        uint256 beforeBal = tokenA.balanceOf(address(this));
        (bool ok, bytes memory ret) = address(tokenA).call(
            abi.encodeWithSignature("transferFrom(address,address,uint256)", msg.sender, address(this), amountA)
        );
        require(ok && (ret.length == 0 || abi.decode(ret, (bool))), "LP token transferFrom failed");
        uint256 received = tokenA.balanceOf(address(this)) - beforeBal;
        shares[msg.sender] += received;
        totalShares += received;
    }

    function transferLP(address to, uint256 shareAmount) external returns (bool) {
        require(shares[msg.sender] >= shareAmount, "insufficient LP");
        shares[msg.sender] -= shareAmount;
        shares[to] += shareAmount;
        return true;
    }

    function removeLiquidity(uint256 shareAmount, address to) external {
        require(shares[msg.sender] >= shareAmount && totalShares > 0, "insufficient LP");
        uint256 balA = tokenA.balanceOf(address(this));
        uint256 ethBal = address(this).balance;
        uint256 outA = (balA * shareAmount) / totalShares;
        uint256 outEth = (ethBal * shareAmount) / totalShares;
        shares[msg.sender] -= shareAmount;
        totalShares -= shareAmount;
        (bool ok, bytes memory ret) = address(tokenA).call(
            abi.encodeWithSignature("transfer(address,uint256)", to, outA)
        );
        require(ok && (ret.length == 0 || abi.decode(ret, (bool))), "LP remove token transfer failed");
        (bool okEth, ) = payable(to).call{value: outEth}("");
        require(okEth, "ETH payout failed");
    }
}

contract ContractPullRelay {
    function relayPull(address token, address from, address to, uint256 amount) external {
        (bool ok, bytes memory ret) = token.call(
            abi.encodeWithSignature("transferFrom(address,address,uint256)", from, to, amount)
        );
        require(ok && (ret.length == 0 || abi.decode(ret, (bool))), "relayPull failed");
    }
}
