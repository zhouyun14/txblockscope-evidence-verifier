// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

// Course policy implementing Tokeny T-REX 4.1.6's IModule ABI.
contract TrexSanctionsModule {
    address public immutable compliance;
    address public immutable authority;
    uint64 public immutable maxConfirmationAge;
    uint64 public confirmationHeight;
    bool private bound;
    mapping(address => bool) public blocked;

    event AddressBlocked(address indexed account);
    event ListConfirmed(uint64 indexed sourceHeight);

    constructor(address modularCompliance, address administrator, uint64 maxAge) {
        compliance = modularCompliance;
        authority = administrator;
        maxConfirmationAge = maxAge;
    }

    function confirmList(uint64 sourceHeight, address[] calldata accounts) external {
        require(msg.sender == authority, "unauthorized authority");
        require(sourceHeight > confirmationHeight && sourceHeight <= block.number, "invalid confirmation height");
        for (uint256 i = 0; i < accounts.length; i++) {
            address account = accounts[i];
            if (!blocked[account]) {
                blocked[account] = true;
                emit AddressBlocked(account);
            }
        }
        confirmationHeight = sourceHeight;
        emit ListConfirmed(sourceHeight);
    }

    function moduleCheck(address from, address to, uint256 amount, address callerCompliance) external view returns (bool) {
        require(callerCompliance == compliance && isComplianceBound(msg.sender), "unbound compliance");
        // Keep the payment experiment separate from authorized issuance and burning.
        if (from == address(0) || to == address(0)) return true;
        require(!blocked[to], "recipient blacklisted");
        if (amount != 0 && maxConfirmationAge != 0) {
            require(confirmationHeight != 0 && confirmationHeight <= block.number &&
                block.number - confirmationHeight <= maxConfirmationAge, "sanctions list expired");
        }
        return true;
    }

    function bindCompliance(address callerCompliance) external {
        require(msg.sender == compliance && callerCompliance == compliance && !bound, "invalid binding");
        bound = true;
    }

    function unbindCompliance(address callerCompliance) external {
        require(callerCompliance == compliance && isComplianceBound(msg.sender), "unbound compliance");
        bound = false;
    }

    function moduleTransferAction(address, address, uint256) external view {
        require(isComplianceBound(msg.sender), "unbound compliance");
    }

    function moduleMintAction(address, uint256) external view {
        require(isComplianceBound(msg.sender), "unbound compliance");
    }

    function moduleBurnAction(address, uint256) external view {
        require(isComplianceBound(msg.sender), "unbound compliance");
    }

    function isComplianceBound(address candidate) public view returns (bool) {
        return bound && candidate == compliance;
    }

    function canComplianceBind(address candidate) external view returns (bool) {
        return !bound && candidate == compliance;
    }

    function isPlugAndPlay() external pure returns (bool) { return false; }
    function name() external pure returns (string memory) { return "Course sanctions freshness"; }
}
