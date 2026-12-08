// Mainnet Verified Contract: PAXG (0x7da4c5d9eCa180A03765a6d27196F2A0380fa543)
// Compiler: v0.8.28+commit.7893614a

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { PaxosTokenV2 } from "./../PaxosTokenV2.sol";

/**
 * @title PAXG Smart contract
 * @dev This contract is a {PaxosTokenV2} ERC20 token for Paxos Gold.
 *
 * The deployed PAXG (Solidity 0.4.24) has a different storage layout from
 * BaseStorage in slots 4-8. Two active fields need special handling:
 *
 * 1. `paused` — at slot 5 byte 20 in deployed PAXG, but slot 4 byte 20 in
 *    BaseStorage. Migrated during initialize by repacking into slot 4.
 *
 * 2. `frozen` mapping — at slot 7 in deployed PAXG, slot 6 in BaseStorage.
 *    Moving would require re-writing every entry (mapping data lives at
 *    keccak256(key, slot)), so frozen accessors are overridden to read/write
 *    from slot 7 instead.
 *
 * Deprecated slots with public getters (5, 8) are zeroed during migration
 * so the auto-generated getters return 0x0 rather than misleading V1 values.
 * Slot 7 (supplyControllerDeprecated) is already 0x0 — Solidity never writes
 * to a mapping's base slot. All other deprecated slots are left as-is.
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract PAXG is PaxosTokenV2 {
    /**
     * @dev The base slot number where the frozen mapping data lives in the
     * deployed PAXG contract. BaseStorage declares frozen at slot 6, but
     * the deployed data is at slot 7. Mapping values are stored at
     * keccak256(abi.encode(key, slot)), so we must use the original slot.
     *
     * NOTE: BaseStorage's `frozen` mapping (slot 6) is intentionally unused
     * for PAXG. All frozen access goes through the slot 7 overrides below.
     * Do not access `frozen[addr]` directly — it will return incorrect results.
     */
    uint256 private constant _PAXG_FROZEN_SLOT = 7;

    /*
     * @dev Returns the name of the token.
     */
    function name() public view virtual override returns (string memory) {
        return "Paxos Gold";
    }

    /*
     * @dev Returns the symbol of the token.
     */
    function symbol() public view virtual override returns (string memory) {
        return "PAXG";
    }

    /*
     * @dev Returns the decimal count of the token.
     */
    function decimals() public view virtual override returns (uint8) {
        return 18;
    }

    /**
     * @dev Migrates PAXG's V1 storage layout to BaseStorage layout during upgrade.
     */
    function _onUpgradeInitialize() internal override {
        _migratePAXGStorage();
    }

    /**
     * @dev Override to read frozen state from PAXG's original slot 7
     * instead of BaseStorage's slot 6.
     */
    function _isAddrFrozen(address addr) internal view override returns (bool) {
        bytes32 slot = keccak256(abi.encode(addr, _PAXG_FROZEN_SLOT));
        bool val;
        // solhint-disable-next-line no-inline-assembly
        assembly {
            val := sload(slot)
        }
        return val;
    }

    /**
     * @dev Override to write frozen state to PAXG's original slot 7
     * instead of BaseStorage's slot 6.
     */
    function _freeze(address addr) internal override {
        bytes32 slot = keccak256(abi.encode(addr, _PAXG_FROZEN_SLOT));
        // solhint-disable-next-line no-inline-assembly
        assembly {
            sstore(slot, 1)
        }
        emit FreezeAddress(addr);
    }

    /**
     * @dev Override to clear frozen state from PAXG's original slot 7
     * instead of BaseStorage's slot 6.
     */
    function _unfreeze(address addr) internal override {
        bytes32 slot = keccak256(abi.encode(addr, _PAXG_FROZEN_SLOT));
        // solhint-disable-next-line no-inline-assembly
        assembly {
            sstore(slot, 0)
        }
        emit UnfreezeAddress(addr);
    }

    /**
     * @dev Migrate storage from PAXG V1 layout to BaseStorage layout.
     *
     * Active field migration:
     *   paused: slot 5 byte 20 (PAXG) → slot 4 byte 20 (BaseStorage)
     *   frozen: stays at slot 7 (handled by virtual overrides, not migration)
     *
     * Deprecated slot cleanup:
     *   Unlike the PYUSD upgrade (where deprecated slots held correctly-labeled
     *   stale values), PAXG's slot shuffling means deprecated slots would hold
     *   values from different V1 fields. All such slots are zeroed to avoid
     *   mislabeled data in raw storage inspection:
     *   - Slots 5, 8: public getters would return wrong V1 values
     *   - Slot 6: no getter (mapping base), but holds stale assetProtectionRole
     *   - Slots 14-15: in BaseStorage's gap, but hold stale fee addresses
     *   Slot 13 (feeRate) is not zeroed — setSupplyControl() overwrites it.
     *
     * Slots left as-is:
     *   slot 4 low bytes: owner address (same position in both layouts)
     *   slot 7: still the active frozen mapping base (used by overrides)
     *   slots 9-12: deprecated values at matching positions in both layouts
     */
    function _migratePAXGStorage() private {
        // No separate guard needed — reinitializer(2) in the parent initialize
        // already ensures this function can only run once.

        // solhint-disable-next-line no-inline-assembly
        assembly {
            let slot4Val := sload(4) // owner address (low 20 bytes)
            let slot5Val := sload(5) // proposedOwner (low 20 bytes) + paused (byte 20)

            let ownerAddr := and(slot4Val, 0xffffffffffffffffffffffffffffffffffffffff)
            let pausedFlag := and(shr(160, slot5Val), 0xff)

            // Pack owner + paused into slot 4 (BaseStorage layout)
            sstore(4, or(ownerAddr, shl(160, pausedFlag)))

            // Zero deprecated slots that hold mislabeled V1 data.
            // Slot 7 is left alone — it's still the active frozen mapping base
            // (PAXG reads/writes frozen data at keccak256(addr, 7) via overrides).
            sstore(5, 0)  // was proposedOwner+paused → assetProtectionRoleDeprecated
            sstore(6, 0)  // was assetProtectionRole  → frozen mapping base (no getter)
            sstore(8, 0)  // was supplyController     → proposedOwnerDeprecated
            sstore(14, 0) // was feeController        → in BaseStorage gap
            sstore(15, 0) // was feeRecipient         → in BaseStorage gap
        }
    }
}


// --- File: @openzeppelin/contracts/utils/structs/EnumerableSet.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/structs/EnumerableSet.sol)
// This file was procedurally generated from scripts/generate/templates/EnumerableSet.js.

pragma solidity ^0.8.0;

/**
 * @dev Library for managing
 * https://en.wikipedia.org/wiki/Set_(abstract_data_type)[sets] of primitive
 * types.
 *
 * Sets have the following properties:
 *
 * - Elements are added, removed, and checked for existence in constant time
 * (O(1)).
 * - Elements are enumerated in O(n). No guarantees are made on the ordering.
 *
 * ```solidity
 * contract Example {
 *     // Add the library methods
 *     using EnumerableSet for EnumerableSet.AddressSet;
 *
 *     // Declare a set state variable
 *     EnumerableSet.AddressSet private mySet;
 * }
 * ```
 *
 * As of v3.3.0, sets of type `bytes32` (`Bytes32Set`), `address` (`AddressSet`)
 * and `uint256` (`UintSet`) are supported.
 *
 * [WARNING]
 * ====
 * Trying to delete such a structure from storage will likely result in data corruption, rendering the structure
 * unusable.
 * See https://github.com/ethereum/solidity/pull/11843[ethereum/solidity#11843] for more info.
 *
 * In order to clean an EnumerableSet, you can either remove all elements one by one or create a fresh instance using an
 * array of EnumerableSet.
 * ====
 */
library EnumerableSet {
    // To implement this library for multiple types with as little code
    // repetition as possible, we write it in terms of a generic Set type with
    // bytes32 values.
    // The Set implementation uses private functions, and user-facing
    // implementations (such as AddressSet) are just wrappers around the
    // underlying Set.
    // This means that we can only create new EnumerableSets for types that fit
    // in bytes32.

    struct Set {
        // Storage of set values
        bytes32[] _values;
        // Position of the value in the `values` array, plus 1 because index 0
        // means a value is not in the set.
        mapping(bytes32 => uint256) _indexes;
    }

    /**
     * @dev Add a value to a set. O(1).
     *
     * Returns true if the value was added to the set, that is if it was not
     * already present.
     */
    function _add(Set storage set, bytes32 value) private returns (bool) {
        if (!_contains(set, value)) {
            set._values.push(value);
            // The value is stored at length-1, but we add 1 to all indexes
            // and use 0 as a sentinel value
            set._indexes[value] = set._values.length;
            return true;
        } else {
            return false;
        }
    }

    /**
     * @dev Removes a value from a set. O(1).
     *
     * Returns true if the value was removed from the set, that is if it was
     * present.
     */
    function _remove(Set storage set, bytes32 value) private returns (bool) {
        // We read and store the value's index to prevent multiple reads from the same storage slot
        uint256 valueIndex = set._indexes[value];

        if (valueIndex != 0) {
            // Equivalent to contains(set, value)
            // To delete an element from the _values array in O(1), we swap the element to delete with the last one in
            // the array, and then remove the last element (sometimes called as 'swap and pop').
            // This modifies the order of the array, as noted in {at}.

            uint256 toDeleteIndex = valueIndex - 1;
            uint256 lastIndex = set._values.length - 1;

            if (lastIndex != toDeleteIndex) {
                bytes32 lastValue = set._values[lastIndex];

                // Move the last value to the index where the value to delete is
                set._values[toDeleteIndex] = lastValue;
                // Update the index for the moved value
                set._indexes[lastValue] = valueIndex; // Replace lastValue's index to valueIndex
            }

            // Delete the slot where the moved value was stored
            set._values.pop();

            // Delete the index for the deleted slot
            delete set._indexes[value];

            return true;
        } else {
            return false;
        }
    }

    /**
     * @dev Returns true if the value is in the set. O(1).
     */
    function _contains(Set storage set, bytes32 value) private view returns (bool) {
        return set._indexes[value] != 0;
    }

    /**
     * @dev Returns the number of values on the set. O(1).
     */
    function _length(Set storage set) private view returns (uint256) {
        return set._values.length;
    }

    /**
     * @dev Returns the value stored at position `index` in the set. O(1).
     *
     * Note that there are no guarantees on the ordering of values inside the
     * array, and it may change when more values are added or removed.
     *
     * Requirements:
     *
     * - `index` must be strictly less than {length}.
     */
    function _at(Set storage set, uint256 index) private view returns (bytes32) {
        return set._values[index];
    }

    /**
     * @dev Return the entire set in an array
     *
     * WARNING: This operation will copy the entire storage to memory, which can be quite expensive. This is designed
     * to mostly be used by view accessors that are queried without any gas fees. Developers should keep in mind that
     * this function has an unbounded cost, and using it as part of a state-changing function may render the function
     * uncallable if the set grows to a point where copying to memory consumes too much gas to fit in a block.
     */
    function _values(Set storage set) private view returns (bytes32[] memory) {
        return set._values;
    }

    // Bytes32Set

    struct Bytes32Set {
        Set _inner;
    }

    /**
     * @dev Add a value to a set. O(1).
     *
     * Returns true if the value was added to the set, that is if it was not
     * already present.
     */
    function add(Bytes32Set storage set, bytes32 value) internal returns (bool) {
        return _add(set._inner, value);
    }

    /**
     * @dev Removes a value from a set. O(1).
     *
     * Returns true if the value was removed from the set, that is if it was
     * present.
     */
    function remove(Bytes32Set storage set, bytes32 value) internal returns (bool) {
        return _remove(set._inner, value);
    }

    /**
     * @dev Returns true if the value is in the set. O(1).
     */
    function contains(Bytes32Set storage set, bytes32 value) internal view returns (bool) {
        return _contains(set._inner, value);
    }

    /**
     * @dev Returns the number of values in the set. O(1).
     */
    function length(Bytes32Set storage set) internal view returns (uint256) {
        return _length(set._inner);
    }

    /**
     * @dev Returns the value stored at position `index` in the set. O(1).
     *
     * Note that there are no guarantees on the ordering of values inside the
     * array, and it may change when more values are added or removed.
     *
     * Requirements:
     *
     * - `index` must be strictly less than {length}.
     */
    function at(Bytes32Set storage set, uint256 index) internal view returns (bytes32) {
        return _at(set._inner, index);
    }

    /**
     * @dev Return the entire set in an array
     *
     * WARNING: This operation will copy the entire storage to memory, which can be quite expensive. This is designed
     * to mostly be used by view accessors that are queried without any gas fees. Developers should keep in mind that
     * this function has an unbounded cost, and using it as part of a state-changing function may render the function
     * uncallable if the set grows to a point where copying to memory consumes too much gas to fit in a block.
     */
    function values(Bytes32Set storage set) internal view returns (bytes32[] memory) {
        bytes32[] memory store = _values(set._inner);
        bytes32[] memory result;

        /// @solidity memory-safe-assembly
        assembly {
            result := store
        }

        return result;
    }

    // AddressSet

    struct AddressSet {
        Set _inner;
    }

    /**
     * @dev Add a value to a set. O(1).
     *
     * Returns true if the value was added to the set, that is if it was not
     * already present.
     */
    function add(AddressSet storage set, address value) internal returns (bool) {
        return _add(set._inner, bytes32(uint256(uint160(value))));
    }

    /**
     * @dev Removes a value from a set. O(1).
     *
     * Returns true if the value was removed from the set, that is if it was
     * present.
     */
    function remove(AddressSet storage set, address value) internal returns (bool) {
        return _remove(set._inner, bytes32(uint256(uint160(value))));
    }

    /**
     * @dev Returns true if the value is in the set. O(1).
     */
    function contains(AddressSet storage set, address value) internal view returns (bool) {
        return _contains(set._inner, bytes32(uint256(uint160(value))));
    }

    /**
     * @dev Returns the number of values in the set. O(1).
     */
    function length(AddressSet storage set) internal view returns (uint256) {
        return _length(set._inner);
    }

    /**
     * @dev Returns the value stored at position `index` in the set. O(1).
     *
     * Note that there are no guarantees on the ordering of values inside the
     * array, and it may change when more values are added or removed.
     *
     * Requirements:
     *
     * - `index` must be strictly less than {length}.
     */
    function at(AddressSet storage set, uint256 index) internal view returns (address) {
        return address(uint160(uint256(_at(set._inner, index))));
    }

    /**
     * @dev Return the entire set in an array
     *
     * WARNING: This operation will copy the entire storage to memory, which can be quite expensive. This is designed
     * to mostly be used by view accessors that are queried without any gas fees. Developers should keep in mind that
     * this function has an unbounded cost, and using it as part of a state-changing function may render the function
     * uncallable if the set grows to a point where copying to memory consumes too much gas to fit in a block.
     */
    function values(AddressSet storage set) internal view returns (address[] memory) {
        bytes32[] memory store = _values(set._inner);
        address[] memory result;

        /// @solidity memory-safe-assembly
        assembly {
            result := store
        }

        return result;
    }

    // UintSet

    struct UintSet {
        Set _inner;
    }

    /**
     * @dev Add a value to a set. O(1).
     *
     * Returns true if the value was added to the set, that is if it was not
     * already present.
     */
    function add(UintSet storage set, uint256 value) internal returns (bool) {
        return _add(set._inner, bytes32(value));
    }

    /**
     * @dev Removes a value from a set. O(1).
     *
     * Returns true if the value was removed from the set, that is if it was
     * present.
     */
    function remove(UintSet storage set, uint256 value) internal returns (bool) {
        return _remove(set._inner, bytes32(value));
    }

    /**
     * @dev Returns true if the value is in the set. O(1).
     */
    function contains(UintSet storage set, uint256 value) internal view returns (bool) {
        return _contains(set._inner, bytes32(value));
    }

    /**
     * @dev Returns the number of values in the set. O(1).
     */
    function length(UintSet storage set) internal view returns (uint256) {
        return _length(set._inner);
    }

    /**
     * @dev Returns the value stored at position `index` in the set. O(1).
     *
     * Note that there are no guarantees on the ordering of values inside the
     * array, and it may change when more values are added or removed.
     *
     * Requirements:
     *
     * - `index` must be strictly less than {length}.
     */
    function at(UintSet storage set, uint256 index) internal view returns (uint256) {
        return uint256(_at(set._inner, index));
    }

    /**
     * @dev Return the entire set in an array
     *
     * WARNING: This operation will copy the entire storage to memory, which can be quite expensive. This is designed
     * to mostly be used by view accessors that are queried without any gas fees. Developers should keep in mind that
     * this function has an unbounded cost, and using it as part of a state-changing function may render the function
     * uncallable if the set grows to a point where copying to memory consumes too much gas to fit in a block.
     */
    function values(UintSet storage set) internal view returns (uint256[] memory) {
        bytes32[] memory store = _values(set._inner);
        uint256[] memory result;

        /// @solidity memory-safe-assembly
        assembly {
            result := store
        }

        return result;
    }
}


// --- File: @openzeppelin/contracts-upgradeable/interfaces/IERC1967Upgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (interfaces/IERC1967.sol)

pragma solidity ^0.8.0;

/**
 * @dev ERC-1967: Proxy Storage Slots. This interface contains the events defined in the ERC.
 *
 * _Available since v4.8.3._
 */
interface IERC1967Upgradeable {
    /**
     * @dev Emitted when the implementation is upgraded.
     */
    event Upgraded(address indexed implementation);

    /**
     * @dev Emitted when the admin account has changed.
     */
    event AdminChanged(address previousAdmin, address newAdmin);

    /**
     * @dev Emitted when the beacon is changed.
     */
    event BeaconUpgraded(address indexed beacon);
}


// --- File: contracts/archive/PaxosTokenV1.sol ---
// File: contracts/lib/PaxosBaseAbstract.sol

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @dev PaxosBaseAbstract
 * An abstract contract for Paxos tokens with additional internal functions.
 */
abstract contract PaxosBaseAbstract {
    function _approve(
        address owner,
        address spender,
        uint256 amount
    ) internal virtual;

    function _transfer(
        address _from,
        address _to,
        uint256 _value
    ) internal virtual;

    function isPaused() internal view virtual returns (bool);

    function isAddrFrozen(address _addr) internal view virtual returns (bool);

    /**
     * @dev Modifier to make a function callable only when the contract is not paused.
     */
    modifier whenNotPaused() {
        require(!isPaused(), "whenNotPaused");
        _;
    }
}

// File: contracts/lib/EIP712Domain.sol

pragma solidity ^0.8.17;

/**
 * @dev An Abstract contract to store the domain separator for EIP712 signature.
 * This contract is inherited by EIP3009 and EIP2612.
 */
abstract contract EIP712Domain {
    /**
     * @dev EIP712 Domain Separator
     */
    bytes32 public DOMAIN_SEPARATOR; // solhint-disable-line var-name-mixedcase
}

// File: contracts/lib/ECRecover.sol

pragma solidity ^0.8.17;

/**
 * @title A library that provides a safe ECDSA recovery function
 */
library ECRecover {
    /**
     * @dev Recover signer's address from a signed message.
     * Adapted from: https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v4.8.0/contracts/utils/cryptography/ECDSA.sol
     * Modifications: Accept v, r, and s as separate arguments
     * @param digest    Keccak-256 hash digest of the signed message
     * @param v         v of the signature
     * @param r         r of the signature
     * @param s         s of the signature
     * @return Signer address
     */
    function recover(
        bytes32 digest,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) internal pure returns (address) {
        // EIP-2 still allows signature malleability for ecrecover(). Remove this possibility and make the signature
        // unique. Appendix F in the Ethereum Yellow paper (https://ethereum.github.io/yellowpaper/paper.pdf), defines
        // the valid range for s in (281): 0 < s < secp256k1n ÷ 2 + 1, and for v in (282): v ∈ {27, 28}. Most
        // signatures from current libraries generate a unique signature with an s-value in the lower half order.
        //
        // If your library generates malleable signatures, such as s-values in the upper range, calculate a new s-value
        // with 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141 - s1 and flip v from 27 to 28 or
        // vice versa. If your library also generates signatures with 0/1 for v instead 27/28, add 27 to v to accept
        // these malleable signatures as well.
        if (
            uint256(s) >
            0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0
        ) {
            revert("ECRecover: invalid signature 's' value");
        }

        if (v != 27 && v != 28) {
            revert("ECRecover: invalid signature 'v' value");
        }

        // If the signature is valid (and not malleable), return the signer address
        address signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "ECRecover: invalid signature");

        return signer;
    }
}

// File: contracts/lib/EIP712.sol

pragma solidity ^0.8.17;


/**
 * @title EIP712
 * @notice A library that provides EIP712 helper functions
 */
library EIP712 {
    // keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)")
    bytes32 public constant EIP712_DOMAIN_TYPEHASH =
        0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f;

    /**
     * @notice Make EIP712 domain separator
     * @param name      Contract name
     * @param version   Contract version
     * @return Domain separator
     */
    function makeDomainSeparator(
        string memory name,
        string memory version
    ) internal view returns (bytes32) {
        uint256 chainId;
        // solhint-disable-next-line no-inline-assembly
        assembly {
            chainId := chainid()
        }

        return
            keccak256(
                abi.encode(
                    EIP712_DOMAIN_TYPEHASH,
                    keccak256(bytes(name)),
                    keccak256(bytes(version)),
                    bytes32(chainId),
                    address(this)
                )
            );
    }

    /**
     * @notice Recover signer's address from a EIP712 signature
     * @param domainSeparator   Domain separator
     * @param v                 v of the signature
     * @param r                 r of the signature
     * @param s                 s of the signature
     * @param typeHashAndData   Type hash concatenated with data
     * @return Signer's address
     */
    function recover(
        bytes32 domainSeparator,
        uint8 v,
        bytes32 r,
        bytes32 s,
        bytes memory typeHashAndData
    ) internal pure returns (address) {
        bytes32 digest = keccak256(
            abi.encodePacked(
                "\x19\x01",
                domainSeparator,
                keccak256(typeHashAndData)
            )
        );
        return ECRecover.recover(digest, v, r, s);
    }
}

// File: contracts/lib/EIP2612.sol

pragma solidity ^0.8.17;




abstract contract EIP2612 is PaxosBaseAbstract, EIP712Domain {
    // keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)")
    bytes32 public constant PERMIT_TYPEHASH =
        0x6e71edae12b1b97f4d1f60370fef10105fa2faae0126114a169c64845d6126c9;

    mapping(address => uint256) internal _nonces;
    // Storage gap: https://docs.openzeppelin.com/upgrades-plugins/1.x/writing-upgradeable#storage-gaps
    uint256[10] __gap_EIP2612;

    /**
     * @notice Nonces for permit
     * @param owner Token owner's address
     * @return Next nonce
     */
    function nonces(address owner) external view returns (uint256) {
        return _nonces[owner];
    }

    /**
     * @notice update allowance with a signed permit
     * @param owner     Token owner's address (Authorizer)
     * @param spender   Spender's address
     * @param value     Amount of allowance
     * @param deadline  The time at which this expires (unix time)
     * @param v         v of the signature
     * @param r         r of the signature
     * @param s         s of the signature
     */
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused {
        require(deadline > block.timestamp, "EIP2612: permit is expired");
        require(!isAddrFrozen(msg.sender), "EIP2612: address frozen");

        bytes memory data = abi.encode(
            PERMIT_TYPEHASH,
            owner,
            spender,
            value,
            _nonces[owner]++,
            deadline
        );
        require(
            EIP712.recover(DOMAIN_SEPARATOR, v, r, s, data) == owner,
            "EIP2612: invalid signature"
        );

        _approve(owner, spender, value);
    }
}

// File: contracts/lib/EIP3009.sol

pragma solidity ^0.8.17;




abstract contract EIP3009 is PaxosBaseAbstract, EIP712Domain {
    // keccak256("TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)")
    bytes32 public constant TRANSFER_WITH_AUTHORIZATION_TYPEHASH =
        0x7c7c6cdb67a18743f49ec6fa9b35f50d52ed05cbed4cc592e13b44501c1a2267;

    // keccak256("ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)")
    bytes32 public constant RECEIVE_WITH_AUTHORIZATION_TYPEHASH =
        0xd099cc98ef71107a616c4f0f941f04c322d8e254fe26b3c6668db87aae413de8;

    // keccak256("CancelAuthorization(address authorizer,bytes32 nonce)")
    bytes32 public constant CANCEL_AUTHORIZATION_TYPEHASH =
        0x158b0a9edf7a828aad02f63cd515c68ef2f50ba807396f6d12842833a1597429;

    /**
     * @dev authorizer address => nonce => state (true = used / false = unused)
     */
    mapping(address => mapping(bytes32 => bool)) internal _authorizationStates;
    // Storage gap: https://docs.openzeppelin.com/upgrades-plugins/1.x/writing-upgradeable#storage-gaps
    uint256[10] __gap_EIP3009;

    event AuthorizationUsed(address indexed authorizer, bytes32 indexed nonce);
    event AuthorizationCanceled(
        address indexed authorizer,
        bytes32 indexed nonce
    );

    string internal constant _INVALID_SIGNATURE_ERROR =
        "EIP3009: invalid signature";
    string internal constant _AUTHORIZATION_USED_ERROR =
        "EIP3009: authorization is used";

    /**
     * @notice Returns the state of an authorization
     * @dev Nonces are randomly generated 32-byte data unique to the authorizer's
     * address
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @return True if the nonce is used
     */
    function authorizationState(
        address authorizer,
        bytes32 nonce
    ) external view returns (bool) {
        return _authorizationStates[authorizer][nonce];
    }

    /**
     * @notice Execute a transfer with a signed authorization
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused {
        _transferWithAuthorization(
            TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            v,
            r,
            s
        );
    }

    function transferWithAuthorizationBatch(
        address[] memory from,
        address[] memory to,
        uint256[] memory value,
        uint256[] memory validAfter,
        uint256[] memory validBefore,
        bytes32[] memory nonce,
        uint8[] memory v,
        bytes32[] memory r,
        bytes32[] memory s
    ) external whenNotPaused {
        // Validate length of each parameter with "from" argument to make sure lengths of all input arguments are the same.
        require(
                to.length == from.length &&
                value.length == from.length &&
                validAfter.length == from.length &&
                validBefore.length == from.length &&
                nonce.length == from.length &&
                v.length == from.length &&
                r.length == from.length &&
                s.length == from.length,
            "argument's length mismatch"
        );

        for (uint16 i = 0; i < from.length; i++) {
            _transferWithAuthorization(
                TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
                from[i],
                to[i],
                value[i],
                validAfter[i],
                validBefore[i],
                nonce[i],
                v[i],
                r[i],
                s[i]
            );
        }
    }

    /**
     * @notice Receive a transfer with a signed authorization from the payer
     * @dev This has an additional check to ensure that the payee's address matches
     * the caller of this function to prevent front-running attacks. (See security
     * considerations)
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused {
        require(to == msg.sender, "EIP3009: caller must be the payee");

        _transferWithAuthorization(
            RECEIVE_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            v,
            r,
            s
        );
    }

    /**
     * @notice Attempt to cancel an authorization
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused {
        require(
            !isAddrFrozen(msg.sender) && !isAddrFrozen(authorizer),
            "EIP3009: address frozen"
        );
        require(
            !_authorizationStates[authorizer][nonce],
            _AUTHORIZATION_USED_ERROR
        );

        bytes memory data = abi.encode(
            CANCEL_AUTHORIZATION_TYPEHASH,
            authorizer,
            nonce
        );
        require(
            EIP712.recover(DOMAIN_SEPARATOR, v, r, s, data) == authorizer,
            _INVALID_SIGNATURE_ERROR
        );

        _authorizationStates[authorizer][nonce] = true;
        emit AuthorizationCanceled(authorizer, nonce);
    }

    function _transferWithAuthorization(
        bytes32 typeHash,
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) internal {
        require(
            block.timestamp > validAfter,
            "EIP3009: authorization is not yet valid"
        );
        require(
            block.timestamp < validBefore,
            "EIP3009: authorization is expired"
        );
        require(!isAddrFrozen(msg.sender), "EIP3009: address frozen");
        require(!_authorizationStates[from][nonce], _AUTHORIZATION_USED_ERROR);

        bytes memory data = abi.encode(
            typeHash,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce
        );
        require(
            EIP712.recover(DOMAIN_SEPARATOR, v, r, s, data) == from,
            _INVALID_SIGNATURE_ERROR
        );

        _authorizationStates[from][nonce] = true;
        emit AuthorizationUsed(from, nonce);

        _transfer(from, to, value);
    }
}

// File: contracts/PaxosToken.sol

pragma solidity ^0.8.17;


/**
 * @title PaxosToken
 * @dev this contract is a Pausable ERC20 token with Burn and Mint
 * controlled by a central SupplyController. By implementing PaxosToken
 * this contract also includes external methods for setting
 * a new implementation contract for the Proxy.
 * NOTE: The storage defined here will actually be held in the Proxy
 * contract and all calls to this contract should be made through
 * the proxy, including admin actions done as owner or supplyController.
 * Any call to transfer against this contract should fail
 * with insufficient funds since no tokens will be issued there.
 */
contract PaxosToken is PaxosBaseAbstract{

    /**
     * DATA
     */

    // INITIALIZATION DATA
    bool private initialized;

    // ERC20 BASIC DATA
    mapping(address => uint256) internal balances;
    uint256 internal totalSupply_;
    string public constant name = "PaxosToken USD"; // solhint-disable-line const-name-snakecase
    string public constant symbol = "PaxosToken"; // solhint-disable-line const-name-snakecase
    uint8 public constant decimals = 6; // solhint-disable-line const-name-snakecase

    // ERC20 DATA
    mapping(address => mapping(address => uint256)) internal allowed;

    // OWNER DATA PART 1
    address public owner;

    // PAUSABILITY DATA
    bool public paused;

    // ASSET PROTECTION DATA
    address public assetProtectionRole;
    mapping(address => bool) internal frozen;

    // SUPPLY CONTROL DATA
    address public supplyController;

    // OWNER DATA PART 2
    address public proposedOwner;

    // DELEGATED TRANSFER DATA - DEPRECATED
    address public betaDelegateWhitelisterDeprecated;
    mapping(address => bool) internal betaDelegateWhitelistDeprecated;
    mapping(address => uint256) internal nextSeqsDeprecated;
    // EIP191 header for EIP712 prefix
    string constant internal EIP191_HEADER_DEPRECATED = "\x19\x01";
    // Hash of the EIP712 Domain Separator Schema
    bytes32 constant internal EIP712_DOMAIN_SEPARATOR_SCHEMA_HASH_DEPRECATED = keccak256(
        "EIP712Domain(string name,address verifyingContract)"
    );
    bytes32 constant internal EIP712_DELEGATED_TRANSFER_SCHEMA_HASH_DEPRECATED = keccak256(
        "BetaDelegatedTransfer(address to,uint256 value,uint256 fee,uint256 seq,uint256 deadline)"
    );
    // Hash of the EIP712 Domain Separator data
    // solhint-disable-next-line var-name-mixedcase
    bytes32 public EIP712_DOMAIN_HASH_DEPRECATED;
    // Storage gap: https://docs.openzeppelin.com/upgrades-plugins/1.x/writing-upgradeable#storage-gaps
    uint256[25] __gap_PaxosToken;

    /**
     * EVENTS
     */

    // ERC20 BASIC EVENTS
    event Transfer(address indexed from, address indexed to, uint256 value);

    // ERC20 EVENTS
    event Approval(
        address indexed owner,
        address indexed spender,
        uint256 value
    );

    // OWNABLE EVENTS
    event OwnershipTransferProposed(
        address indexed currentOwner,
        address indexed proposedOwner
    );
    event OwnershipTransferDisregarded(
        address indexed oldProposedOwner
    );
    event OwnershipTransferred(
        address indexed oldOwner,
        address indexed newOwner
    );

    // PAUSABLE EVENTS
    event Pause();
    event Unpause();

    // ASSET PROTECTION EVENTS
    event AddressFrozen(address indexed addr);
    event AddressUnfrozen(address indexed addr);
    event FrozenAddressWiped(address indexed addr);
    event AssetProtectionRoleSet (
        address indexed oldAssetProtectionRole,
        address indexed newAssetProtectionRole
    );

    // SUPPLY CONTROL EVENTS
    event SupplyIncreased(address indexed to, uint256 value);
    event SupplyDecreased(address indexed from, uint256 value);
    event SupplyControllerSet(
        address indexed oldSupplyController,
        address indexed newSupplyController
    );

    /**
     * FUNCTIONALITY
     */

    // INITIALIZATION FUNCTIONALITY

    /**
     * @dev sets 0 initials tokens, the owner, and the supplyController.
     * this serves as the constructor for the proxy but compiles to the
     * memory model of the Implementation contract.
     */
    function initialize() public {
        require(!initialized, "MANDATORY VERIFICATION REQUIRED: The proxy has already been initialized, verify the owner and supply controller addresses.");
        owner = msg.sender;
        assetProtectionRole = address(0);
        totalSupply_ = 0;
        supplyController = msg.sender;
        initialized = true;
    }

    /**
     * The constructor is used here to ensure that the implementation
     * contract is initialized. An uncontrolled implementation
     * contract might lead to misleading state
     * for users who accidentally interact with it.
     */
    constructor() {
        initialize();
        pause();
    }

    // ERC20 BASIC FUNCTIONALITY

    /**
    * @dev Total number of tokens in existence
    */
    function totalSupply() public view returns (uint256) {
        return totalSupply_;
    }

    /**
    * @dev Transfer token to a specified address from msg.sender
    * @param _to The address to transfer to.
    * @param _value The amount to be transferred.
    * @return True if successful
    */
    function transfer(address _to, uint256 _value) public whenNotPaused returns (bool) {
        _transfer(msg.sender, _to, _value);
        return true;
    }

    /**
    * @dev Gets the balance of the specified address.
    * @param _addr The address to query the the balance of.
    * @return An uint256 representing the amount owned by the passed address.
    */
    function balanceOf(address _addr) public view returns (uint256) {
        return balances[_addr];
    }

    // ERC20 FUNCTIONALITY

    /**
     * @dev Transfer tokens from one address to another
     * @param _from address The address which you want to send tokens from
     * @param _to address The address which you want to transfer to
     * @param _value uint256 the amount of tokens to be transferred
     * @return True if successful
     */
    function transferFrom(
        address _from,
        address _to,
        uint256 _value
    )
    public
    whenNotPaused
    returns (bool)
    {
        require(!frozen[msg.sender], "sender address frozen");
        _transferFromAllowance(_from, _to, _value);
        return true;
    }

    /**
     * @dev Transfer tokens from one set of address to another in a single transaction.
     * @param _from addres[] The addresses which you want to send tokens from
     * @param _to address[] The addresses which you want to transfer to
     * @param _value uint256[] The amounts of tokens to be transferred
     * @return True if successful
     */
    function transferFromBatch(
        address[] calldata _from,
        address[] calldata _to,
        uint256[] calldata _value
    )
    public
    whenNotPaused
    returns (bool)
    {
        // Validate length of each parameter with "_from" argument to make sure lengths of all input arguments are the same.
        require(_to.length == _from.length && _value.length == _from.length , "argument's length mismatch");
        require(!frozen[msg.sender], "sender address frozen");
        for (uint16 i = 0; i < _from.length; i++) {
            _transferFromAllowance(_from[i], _to[i], _value[i]);   
        }
        return true;
    }

    /**
     * @dev Approve the passed address to spend the specified amount of tokens on behalf of msg.sender.
     * Beware that changing an allowance with this method brings the risk that someone may use both the old
     * and the new allowance by unfortunate transaction ordering. One possible solution to mitigate this
     * race condition is to first reduce the spender's allowance to 0 and set the desired value afterwards:
     * https://github.com/ethereum/EIPs/issues/20#issuecomment-263524729
     * @param _spender The address which will spend the funds.
     * @param _value The amount of tokens to be spent.
     * @return True if successful
     */
    function approve(address _spender, uint256 _value) public whenNotPaused returns (bool) {
        require(!frozen[_spender] && !frozen[msg.sender], "address frozen");
        allowed[msg.sender][_spender] = _value;
        emit Approval(msg.sender, _spender, _value);
        return true;
    }

    /**
     * @dev Increase the amount of tokens that an owner allowed to a spender.
     *
     * To increment allowed value is better to use this function to avoid 2 calls (and wait until the first transaction
     * is mined) instead of approve.
     * @param _spender The address which will spend the funds.
     * @param _addedValue The amount of tokens to increase the allowance by.
     * @return True if successful
     */
    function increaseApproval(address _spender, uint256 _addedValue) public whenNotPaused returns (bool) {
        require(!frozen[_spender] && !frozen[msg.sender], "address frozen");
        require(_addedValue != 0, "value cannot be zero");
        allowed[msg.sender][_spender] += _addedValue;
        emit Approval(msg.sender, _spender, allowed[msg.sender][_spender]);
        return true;
    }

    /**
     * @dev Decrease the amount of tokens that an owner allowed to a spender.
     *
     * To decrement allowed value is better to use this function to avoid 2 calls (and wait until the first transaction
     * is mined) instead of approve.
     * @param _spender The address which will spend the funds.
     * @param _subtractedValue The amount of tokens to decrease the allowance by.
     * @return True if successful
     */
    function decreaseApproval(address _spender, uint256 _subtractedValue) public whenNotPaused returns (bool) {
        require(!frozen[_spender] && !frozen[msg.sender], "address frozen");
        require(_subtractedValue != 0, "value cannot be zero");
        if (_subtractedValue > allowed[msg.sender][_spender]) {
            allowed[msg.sender][_spender] = 0;
        } else {
            allowed[msg.sender][_spender] -= _subtractedValue;
        }
        emit Approval(msg.sender, _spender, allowed[msg.sender][_spender]);
        return true;
    }

    /**
     * @dev Function to check the amount of tokens that an owner allowed to a spender.
     * @param _owner address The address which owns the funds.
     * @param _spender address The address which will spend the funds.
     * @return A uint256 specifying the amount of tokens still available for the spender.
     */
    function allowance(
        address _owner,
        address _spender
    )
    public
    view
    returns (uint256)
    {
        return allowed[_owner][_spender];
    }

    // OWNER FUNCTIONALITY

    /**
     * @dev Throws if called by any account other than the owner.
     */
    modifier onlyOwner() {
        require(msg.sender == owner, "onlyOwner");
        _;
    }

    /**
     * @dev Allows the current owner to begin transferring control of the contract to a proposedOwner
     * @param _proposedOwner The address to transfer ownership to.
     */
    function proposeOwner(address _proposedOwner) public onlyOwner {
        require(_proposedOwner != address(0), "cannot transfer ownership to zero address");
        require(msg.sender != _proposedOwner, "caller already is owner");
        proposedOwner = _proposedOwner;
        emit OwnershipTransferProposed(owner, proposedOwner);
    }
    /**
     * @dev Allows the current owner or proposed owner to cancel transferring control of the contract to a proposedOwner
     */
    function disregardProposeOwner() public {
        require(msg.sender == proposedOwner || msg.sender == owner, "only proposedOwner or owner");
        require(proposedOwner != address(0), "can only disregard a proposed owner that was previously set");
        address _oldProposedOwner = proposedOwner;
        proposedOwner = address(0);
        emit OwnershipTransferDisregarded(_oldProposedOwner);
    }
    /**
     * @dev Allows the proposed owner to complete transferring control of the contract to the proposedOwner.
     */
    function claimOwnership() public {
        require(msg.sender == proposedOwner, "onlyProposedOwner");
        address _oldOwner = owner;
        owner = proposedOwner;
        proposedOwner = address(0);
        emit OwnershipTransferred(_oldOwner, owner);
    }

    /**
     * @dev Reclaim all tokens at the contract address.
     * This sends the tokens that this contract add holding to the owner.
     * Note: this is not affected by freeze constraints.
     */
    function reclaimToken() external onlyOwner {
        uint256 _balance = balances[address(this)];
        balances[address(this)] = 0;
        balances[owner] += _balance;
        emit Transfer(address(this), owner, _balance);
    }

    // PAUSABILITY FUNCTIONALITY

    /**
     * @dev Check if contract is paused.
     */
    function isPaused() internal view override returns (bool) {
        return paused;
    }

    /**
     * @dev called by the owner to pause, triggers stopped state
     */
    function pause() public onlyOwner {
        require(!paused, "already paused");
        paused = true;
        emit Pause();
    }

    /**
     * @dev called by the owner to unpause, returns to normal state
     */
    function unpause() public onlyOwner {
        require(paused, "already unpaused");
        paused = false;
        emit Unpause();
    }

    // ASSET PROTECTION FUNCTIONALITY

    /**
     * @dev Sets a new asset protection role address.
     * @param _newAssetProtectionRole The new address allowed to freeze/unfreeze addresses and seize their tokens.
     */
    function setAssetProtectionRole(address _newAssetProtectionRole) public {
        require(msg.sender == assetProtectionRole || msg.sender == owner, "only assetProtectionRole or Owner");
        require(_newAssetProtectionRole != address(0), "cannot use zero address");
        require(assetProtectionRole != _newAssetProtectionRole, "new address is same as a current one");
        emit AssetProtectionRoleSet(assetProtectionRole, _newAssetProtectionRole);
        assetProtectionRole = _newAssetProtectionRole;
    }

    modifier onlyAssetProtectionRole() {
        require(msg.sender == assetProtectionRole, "onlyAssetProtectionRole");
        _;
    }

    /**
     * @dev Freezes an address balance from being transferred.
     * @param _addr The new address to freeze.
     */
    function freeze(address _addr) public onlyAssetProtectionRole {
        require(!frozen[_addr], "address already frozen");
        frozen[_addr] = true;
        emit AddressFrozen(_addr);
    }

    /**
     * @dev Unfreezes an address balance allowing transfer.
     * @param _addr The new address to unfreeze.
     */
    function unfreeze(address _addr) public onlyAssetProtectionRole {
        require(frozen[_addr], "address already unfrozen");
        frozen[_addr] = false;
        emit AddressUnfrozen(_addr);
    }

    /**
     * @dev Wipes the balance of a frozen address, and burns the tokens.
     * @param _addr The new frozen address to wipe.
     */
    function wipeFrozenAddress(address _addr) public onlyAssetProtectionRole {
        require(frozen[_addr], "address is not frozen");
        uint256 _balance = balances[_addr];
        balances[_addr] = 0;
        totalSupply_ -= _balance;
        emit FrozenAddressWiped(_addr);
        emit SupplyDecreased(_addr, _balance);
        emit Transfer(_addr, address(0), _balance);
    }

    /**
    * @dev Internal function to check whether the address is currently frozen.
    * @param _addr The address to check if frozen.
    * @return A bool representing whether the given address is frozen.
    */
    function isAddrFrozen(address _addr) internal view override returns (bool) {
        return frozen[_addr];
    }

    /**
    * @dev Gets whether the address is currently frozen.
    * @param _addr The address to check if frozen.
    * @return A bool representing whether the given address is frozen.
    */
    function isFrozen(address _addr) public view returns (bool) {
        return isAddrFrozen(_addr);
    }

    // SUPPLY CONTROL FUNCTIONALITY

    /**
     * @dev Sets a new supply controller address and transfer supplyController tokens to _newSupplyController.
     * @param _newSupplyController The address allowed to burn/mint tokens to control supply.
     */
    function setSupplyController(address _newSupplyController) public {
        require(msg.sender == supplyController || msg.sender == owner, "only SupplyController or Owner");
        require(_newSupplyController != address(0), "cannot set supply controller to zero address");
        require(supplyController != _newSupplyController, "new address is same as a current one");
        emit Transfer(supplyController, _newSupplyController, balances[supplyController]);
        balances[_newSupplyController] += balances[supplyController];
        balances[supplyController] = 0;
        emit SupplyControllerSet(supplyController, _newSupplyController);
        supplyController = _newSupplyController;
    }

    modifier onlySupplyController() {
        require(msg.sender == supplyController, "onlySupplyController");
        _;
    }

    /**
     * @dev Increases the total supply by minting the specified number of tokens to the supply controller account.
     * @param _value The number of tokens to add.
     * @return success A boolean that indicates if the operation was successful.
     */
    function increaseSupply(uint256 _value) public onlySupplyController returns (bool success) {
        totalSupply_ += _value;
        balances[supplyController] += _value;
        emit SupplyIncreased(supplyController, _value);
        emit Transfer(address(0), supplyController, _value);
        return true;
    }

    /**
     * @dev Decreases the total supply by burning the specified number of tokens from the supply controller account.
     * @param _value The number of tokens to remove.
     * @return success A boolean that indicates if the operation was successful.
     */
    function decreaseSupply(uint256 _value) public onlySupplyController returns (bool success) {
        require(_value <= balances[supplyController], "not enough supply");
        balances[supplyController] -= _value;
        totalSupply_ -= _value;
        emit SupplyDecreased(supplyController, _value);
        emit Transfer(supplyController, address(0), _value);
        return true;
    }

    /**
     * @dev Internal function to transfer balances _from => _to.
     * Internal to the contract - see transferFrom and transferFromBatch.
     * @param _from address The address which you want to send tokens from
     * @param _to address The address which you want to transfer to
     * @param _value uint256 the amount of tokens to be transferred
     */
    function _transferFromAllowance(
        address _from,
        address _to,
        uint256 _value
    )
    internal
    {
        require(_value <= allowed[_from][msg.sender], "insufficient allowance");
        _transfer(_from, _to, _value);
        allowed[_from][msg.sender] -= _value;
    }

    /**
     * @dev Set allowance for a given spender, of a given owner.
     * @param _owner address The address which owns the funds.
     * @param _spender address The address which will spend the funds.
     * @param _value uint256 The amount of tokens to increase the allowance by.
     */
    function _approve(
        address _owner,
        address _spender,
        uint256 _value
    ) internal override {
        require(_owner != address(0) && _spender != address(0), "ERC20: approve from is zero address");
        require(!frozen[_spender] && !frozen[_owner], "address frozen");

        allowed[_owner][_spender] = _value;
        emit Approval(_owner, _spender, _value);
    }

    /**
     * @dev Transfer `value` amount `_from` => `_to`.
     * Internal to the contract - see transferFromAllowance and EIP3009.sol:_transferWithAuthorization.
     * @param _from address The address which you want to send tokens from
     * @param _to address The address which you want to send tokens to
     * @param _value uint256 the amount of tokens to be transferred
     */
    function _transfer(
        address _from,
        address _to,
        uint256 _value
    ) internal override {
        require(_to != address(0) && _from != address(0), "cannot transfer to/from address zero");
        require(!frozen[_to] && !frozen[_from], "address frozen");
        require(_value <= balances[_from], "insufficient funds");

        balances[_from] -= _value;
        balances[_to] += _value;
        emit Transfer(_from, _to, _value);
    }

}

// File: contracts/PaxosTokenV1.sol

pragma solidity ^0.8.17;





/**
 * @title PaxosTokenV1
 * @dev this contract is a Pausable ERC20 token with Burn and Mint
 * controlled by a central SupplyController. By implementing PaxosTokenV1
 * this contract also includes external methods for setting
 * a new implementation contract for the Proxy.
 * NOTE: The storage defined here will actually be held in the Proxy
 * contract and all calls to this contract should be made through
 * the proxy, including admin actions done as owner or supplyController.
 * Any call to transfer against this contract should fail
 * with insufficient funds since no tokens will be issued there.
 */
contract PaxosTokenV1 is PaxosToken, EIP2612, EIP3009 {
    constructor() {
        initializeEIP712DomainSeparator();
    }

    /**
     * @dev To be called when upgrading the contract using upgradeAndCall and during initialization of contract.
     */
    function initializeEIP712DomainSeparator() public {
        DOMAIN_SEPARATOR = EIP712.makeDomainSeparator("PaxosToken", "1");
    }
}


// --- File: @openzeppelin/contracts-upgradeable/utils/StorageSlotUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/StorageSlot.sol)
// This file was procedurally generated from scripts/generate/templates/StorageSlot.js.

pragma solidity ^0.8.0;

/**
 * @dev Library for reading and writing primitive types to specific storage slots.
 *
 * Storage slots are often used to avoid storage conflict when dealing with upgradeable contracts.
 * This library helps with reading and writing to such slots without the need for inline assembly.
 *
 * The functions in this library return Slot structs that contain a `value` member that can be used to read or write.
 *
 * Example usage to set ERC1967 implementation slot:
 * ```solidity
 * contract ERC1967 {
 *     bytes32 internal constant _IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
 *
 *     function _getImplementation() internal view returns (address) {
 *         return StorageSlot.getAddressSlot(_IMPLEMENTATION_SLOT).value;
 *     }
 *
 *     function _setImplementation(address newImplementation) internal {
 *         require(Address.isContract(newImplementation), "ERC1967: new implementation is not a contract");
 *         StorageSlot.getAddressSlot(_IMPLEMENTATION_SLOT).value = newImplementation;
 *     }
 * }
 * ```
 *
 * _Available since v4.1 for `address`, `bool`, `bytes32`, `uint256`._
 * _Available since v4.9 for `string`, `bytes`._
 */
library StorageSlotUpgradeable {
    struct AddressSlot {
        address value;
    }

    struct BooleanSlot {
        bool value;
    }

    struct Bytes32Slot {
        bytes32 value;
    }

    struct Uint256Slot {
        uint256 value;
    }

    struct StringSlot {
        string value;
    }

    struct BytesSlot {
        bytes value;
    }

    /**
     * @dev Returns an `AddressSlot` with member `value` located at `slot`.
     */
    function getAddressSlot(bytes32 slot) internal pure returns (AddressSlot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `BooleanSlot` with member `value` located at `slot`.
     */
    function getBooleanSlot(bytes32 slot) internal pure returns (BooleanSlot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `Bytes32Slot` with member `value` located at `slot`.
     */
    function getBytes32Slot(bytes32 slot) internal pure returns (Bytes32Slot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `Uint256Slot` with member `value` located at `slot`.
     */
    function getUint256Slot(bytes32 slot) internal pure returns (Uint256Slot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `StringSlot` with member `value` located at `slot`.
     */
    function getStringSlot(bytes32 slot) internal pure returns (StringSlot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `StringSlot` representation of the string storage pointer `store`.
     */
    function getStringSlot(string storage store) internal pure returns (StringSlot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := store.slot
        }
    }

    /**
     * @dev Returns an `BytesSlot` with member `value` located at `slot`.
     */
    function getBytesSlot(bytes32 slot) internal pure returns (BytesSlot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := slot
        }
    }

    /**
     * @dev Returns an `BytesSlot` representation of the bytes storage pointer `store`.
     */
    function getBytesSlot(bytes storage store) internal pure returns (BytesSlot storage r) {
        /// @solidity memory-safe-assembly
        assembly {
            r.slot := store.slot
        }
    }
}


// --- File: contracts/facets/PayoutGroupFacet.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ClaimableRewardsBase } from "../ClaimableRewardsBase.sol";
import { SharesLib } from "../lib/SharesLib.sol";
import { StorageLib } from "../lib/StorageLib.sol";
import { Roles } from "../lib/Roles.sol";
import { SignatureChecker } from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

/**
 * @title PayoutGroupFacet
 * @notice Diamond facet for payout group and registration management
 * @dev Handles payout group CRUD, account registration, and related view functions
 *
 * @dev STORAGE: All storage variables inherited from ClaimableRewardsStorageV3 for shared access.
 *      Storage is shared with main contract through ClaimableRewardsStorageV3 inheritance.
 *
 * Functions:
 * - Payout group management (10 functions)
 * - Registration (6 functions)
 * - View functions (9 functions)
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract PayoutGroupFacet is ClaimableRewardsBase {
    // EIP-712 typehashes for signature-based registration
    bytes32 public constant REGISTER_REWARD_ADDRESS_TYPEHASH =
        keccak256("RegisterRewardAddress(address account,uint32 payoutGroupId,bytes32 nonce,uint256 deadline)");

    // NOTE: Events inherited from ClaimableRewardsEvents
    // NOTE: Shared errors are inherited via ClaimableRewardsBase:
    //       - From ClaimableRewardsErrors: MultiplierIndexNotFound, InactivePayoutGroup, InvalidClaimer, NotAccountClaimer
    //       - From ClaimableRewardsBase: AddressFrozen
    //       - From PaxosBaseAbstract (via ClaimableRewardsBase): InvalidSignature

    // Facet-specific errors
    error PayoutGroupAddressExists();
    error SignatureExpired();
    error PartnerSignedRegistrationsDisabled();
    error AuthorizationAlreadyUsed();
    error UnauthorizedRegistration();

    /**
     * @notice Returns the token name for EIP-712 domain
     * @return The token name
     */
    function name() public view virtual override returns (string memory) {
        return "Global Dollar";
    }

    // Modifiers
    modifier onlyPayoutGroupAdminRole() {
        if (!hasRole(Roles.PAYOUT_GROUP_ADMIN_ROLE, msg.sender)) revert InvalidClaimer();
        _;
    }

    modifier onlyPayoutGroupRegistrarRole() {
        if (!hasRole(Roles.PAYOUT_GROUP_REGISTRAR_ROLE, msg.sender)) revert InvalidClaimer();
        _;
    }

    // ============ PAYOUT GROUP MANAGEMENT FUNCTIONS ============

    /**
     * @notice Create a new payout group
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Associates claimer with multiplier.
     * @param multiplierId The multiplier ID to use for this group
     * @param claimer The claimer address for the payout group
     * @return payoutId The ID of the newly created payout group
     */
    function createPayoutGroup(uint32 multiplierId, address claimer) external onlyPayoutGroupRegistrarRole returns (uint32 payoutId) {
        return _createPayoutGroup(multiplierId, claimer, address(0), address(0));
    }

    /**
     * @notice Create a new payout group with optional manager and destination
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Use address(0) for manager/destination to skip.
     * @param multiplierId The multiplier ID to use for this group
     * @param claimer The claimer address for the payout group
     * @param manager The manager address (address(0) to skip setting manager)
     * @param destination The destination address (address(0) defaults to claimer)
     * @return payoutId The ID of the newly created payout group
     */
    function createPayoutGroupWithRoles(
        uint32 multiplierId,
        address claimer,
        address manager,
        address destination
    ) external onlyPayoutGroupRegistrarRole returns (uint32 payoutId) {
        return _createPayoutGroup(multiplierId, claimer, manager, destination);
    }

    /**
     * @dev Internal function to create a payout group with optional manager and destination
     * @param multiplierId The multiplier ID to use for this group
     * @param claimer The claimer address for the payout group
     * @param manager The manager address (address(0) to skip setting manager)
     * @param destination The destination address (address(0) defaults to claimer)
     * @return payoutId The ID of the newly created payout group
     */
    function _createPayoutGroup(
        uint32 multiplierId,
        address claimer,
        address manager,
        address destination
    ) internal returns (uint32 payoutId) {
        if (claimer == address(0)) revert InvalidClaimer();
        // Check if multiplier exists using helper
        if (!_multiplierExists(multiplierId)) revert MultiplierIndexNotFound(multiplierId);
        if (destination != address(0) && _isFrozen(destination)) revert AddressFrozen();

        // Initialize nextPayoutId if not set (diamond pattern storage access issue)
        if (nextPayoutId == 0) {
            nextPayoutId = 1;
        }
        payoutId = nextPayoutId++;

        // Set claimer mapping (note: multiple payout groups can share same claimer)
        payoutIdToClaimer[payoutId] = claimer;

        // Initialize payout group data using PayoutGroupData struct (shares model)
        uint256 currentMultiplier = _getActiveMultiplier(multiplierId); // Already at 12 decimals
        payoutData[payoutId] = PayoutGroupData({
            balance: 0,
            shares: 0,
            multiplierId: uint16(multiplierId),
            lastClaimAllTime: 0, // No claimAll has occurred yet
            lastClaimAllMultiplier: StorageLib.toUint48Multiplier(currentMultiplier) // Already 12 decimals
        });

        // Increment payout group count for this multiplier
        multiplierPayoutGroupCount[multiplierId]++;

        emit PayoutGroupCreated(payoutId, claimer, multiplierId);

        // Set optional manager
        if (manager != address(0)) {
            payoutIdToManager[payoutId] = manager;
            emit PayoutGroupManagerSet(payoutId, address(0), manager);
        }

        // Set optional destination
        if (destination != address(0)) {
            payoutIdToDestination[payoutId] = destination;
            emit PayoutGroupDestinationSet(payoutId, address(0), destination);
        }

        return payoutId;
    }

    /**
     * @notice Delete a payout group
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Requires claiming to configured destination first.
     * @param payoutGroupId The payout group ID to remove
     */
    function deletePayoutGroup(uint32 payoutGroupId) external onlyPayoutGroupRegistrarRole {
        // Idempotent: if already deleted/inactive, skip (no-op)
        if (!_isPayoutGroupActive(payoutGroupId)) {
            return;
        }

        // Force claim all pending rewards before deletion
        address destination = _getPayoutDestination(payoutGroupId);
        _executeClaimAll(payoutGroupId, destination);

        // Decrement payout group count for this multiplier
        uint32 multiplierId = payoutData[payoutGroupId].multiplierId;
        multiplierPayoutGroupCount[multiplierId]--;

        // Get claimer before deletion for event emission
        address claimer = payoutIdToClaimer[payoutGroupId];

        // Clear all mappings by setting to zero
        delete payoutIdToClaimer[payoutGroupId];
        delete payoutIdToManager[payoutGroupId];
        delete payoutIdToDestination[payoutGroupId];
        delete payoutData[payoutGroupId];

        emit PayoutGroupDeleted(payoutGroupId, claimer);
    }

    /**
     * @notice Change the multiplier for a payout group (forces claim)
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Forces claim before changing.
     * @param payoutGroupId The payout group ID
     * @param multiplierId The new multiplier ID
     */
    function adminSetPayoutGroupMultiplier(uint32 payoutGroupId, uint32 multiplierId) external onlyPayoutGroupRegistrarRole {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();
        // Check if multiplier exists using helper
        if (!_multiplierExists(multiplierId)) revert MultiplierIndexNotFound(multiplierId);

        PayoutGroupData storage payoutGroup = payoutData[payoutGroupId];
        uint32 oldMultId = payoutGroup.multiplierId;

        if (oldMultId == multiplierId) {
            return; // No change needed
        }

        // Force claim before changing multiplier
        address destination = _getPayoutDestination(payoutGroupId);
        _executeClaimAll(payoutGroupId, destination);

        // Update payout group counts for both multipliers
        multiplierPayoutGroupCount[oldMultId]--;  // Decrement old multiplier
        multiplierPayoutGroupCount[multiplierId]++;     // Increment new multiplier

        // Update payout group to new multiplier
        payoutGroup.multiplierId = uint16(multiplierId);

        // Update lastClaimAllMultiplier to the NEW multiplier's current value.
        // lastClaimAllMultiplier is the multiplier value from which token accounts accrue
        // rewards since the last claimAll. By setting it to the new multiplier's value,
        // wallets start accruing rewards immediately at the new rate.
        uint256 newMultiplierValue = _getActiveMultiplier(multiplierId);
        payoutGroup.lastClaimAllMultiplier = StorageLib.toUint48Multiplier(newMultiplierValue);

        // Recalculate group shares with new multiplier to prevent phantom rewards
        // when switching to a higher-valued multiplier
        uint256 groupBalance = uint256(payoutGroup.balance);
        payoutGroup.shares = StorageLib.toUint64Shares(SharesLib.calcShares(groupBalance, newMultiplierValue));

        address claimer = payoutIdToClaimer[payoutGroupId];
        emit PayoutGroupMultiplierUpdated(payoutGroupId, claimer, oldMultId, multiplierId);
    }

    /**
     * @notice Admin set payout group claimer
     * @dev Restricted to PAYOUT_GROUP_ADMIN_ROLE
     * @param payoutGroupId The payout group ID
     * @param newClaimer The new claimer address
     */
    function adminSetPayoutGroupClaimer(uint32 payoutGroupId, address newClaimer) external onlyPayoutGroupAdminRole {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();
        if (newClaimer == address(0)) revert InvalidClaimer();

        address oldClaimer = payoutIdToClaimer[payoutGroupId];

        // Update claimer mapping (note: multiple payout groups can share same claimer)
        payoutIdToClaimer[payoutGroupId] = newClaimer;

        emit PayoutClaimerUpdated(payoutGroupId, oldClaimer, newClaimer);
    }

    /**
     * @notice Admin set payout group manager
     * @dev Restricted to PAYOUT_GROUP_ADMIN_ROLE
     * @param payoutGroupId The payout group ID
     * @param newManager The new manager address (address(0) to remove)
     */
    function adminSetPayoutGroupManager(uint32 payoutGroupId, address newManager) external onlyPayoutGroupAdminRole {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();

        address oldManager = payoutIdToManager[payoutGroupId];
        payoutIdToManager[payoutGroupId] = newManager;

        emit PayoutGroupManagerSet(payoutGroupId, oldManager, newManager);
    }

    /**
     * @notice Admin set payout group destination
     * @dev Restricted to PAYOUT_GROUP_ADMIN_ROLE
     * @param payoutGroupId The payout group ID
     * @param newDestination The new destination address (address(0) defaults to claimer)
     */
    function adminSetPayoutGroupDestination(uint32 payoutGroupId, address newDestination) external onlyPayoutGroupAdminRole {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();
        if (newDestination != address(0) && _isFrozen(newDestination)) revert AddressFrozen();

        address oldDestination = payoutIdToDestination[payoutGroupId];
        payoutIdToDestination[payoutGroupId] = newDestination;

        emit PayoutGroupDestinationSet(payoutGroupId, oldDestination, newDestination);
    }

    /**
     * @notice Manager set payout group claimer (manager can change claimer)
     * @dev Only callable by the manager of this payout group
     * @param payoutGroupId The payout group ID
     * @param newClaimer The new claimer address
     */
    function setPayoutGroupClaimer(uint32 payoutGroupId, address newClaimer) external {
        // Verify msg.sender is the manager for this payout group
        if (payoutIdToManager[payoutGroupId] != msg.sender) revert InvalidClaimer();
        if (newClaimer == address(0)) revert InvalidClaimer();

        address oldClaimer = payoutIdToClaimer[payoutGroupId];

        // Update claimer mapping (note: multiple payout groups can share same claimer)
        payoutIdToClaimer[payoutGroupId] = newClaimer;

        emit PayoutClaimerUpdated(payoutGroupId, oldClaimer, newClaimer);
    }

    /**
     * @notice Manager set payout group manager
     * @dev Only callable by the manager of this payout group
     * @param payoutGroupId The payout group ID
     * @param newManager The new manager address (address(0) to remove)
     */
    function setPayoutGroupManager(uint32 payoutGroupId, address newManager) external {
        // Verify msg.sender is the manager for this payout group
        if (payoutIdToManager[payoutGroupId] != msg.sender) revert InvalidClaimer();

        address oldManager = payoutIdToManager[payoutGroupId];
        payoutIdToManager[payoutGroupId] = newManager;

        emit PayoutGroupManagerSet(payoutGroupId, oldManager, newManager);
    }

    /**
     * @notice Manager set payout group destination
     * @dev Only callable by the manager of this payout group
     * @param payoutGroupId The payout group ID
     * @param newDestination The new destination address (address(0) defaults to claimer)
     */
    function setPayoutGroupDestination(uint32 payoutGroupId, address newDestination) external {
        // Verify msg.sender is the manager for this payout group
        if (payoutIdToManager[payoutGroupId] != msg.sender) revert InvalidClaimer();
        if (newDestination != address(0) && _isFrozen(newDestination)) revert AddressFrozen();

        address oldDestination = payoutIdToDestination[payoutGroupId];
        payoutIdToDestination[payoutGroupId] = newDestination;

        emit PayoutGroupDestinationSet(payoutGroupId, oldDestination, newDestination);
    }

    /**
     * @notice Enable or disable partner-initiated signature-based registrations
     * @dev Restricted to PAYOUT_GROUP_ADMIN_ROLE
     * @param enabled Whether to enable partner-initiated signature-based registrations
     */
    function setPartnerSignedRegistrationsEnabled(bool enabled) external onlyPayoutGroupAdminRole {
        globalTransferSettings.partnerSignedRegistrationsEnabled = enabled;
        emit PartnerSignedRegistrationsEnabledSet(enabled);
    }

    // ============ REGISTRATION FUNCTIONS ============

    /**
     * @notice Register an account to a payout group (Paxos registrar)
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Preserves any available rewards.
     * @param payoutGroupId The payout group ID
     * @param account The account to register
     */
    function registrarRegisterRewardAddress(uint32 payoutGroupId, address account) external onlyPayoutGroupRegistrarRole {
        _internalRegisterRewardAddress(payoutGroupId, account);
    }

    /**
     * @notice Unregister an account from a payout group (Paxos registrar)
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Includes claiming to configured destination.
     * @param payoutGroupId The payout group ID
     * @param account The account to unregister
     */
    function registrarUnregisterRewardAddress(uint32 payoutGroupId, address account) external onlyPayoutGroupRegistrarRole {
        _internalUnregisterRewardAddress(payoutGroupId, account);
    }

    /**
     * @notice Register multiple accounts to a payout group (Paxos registrar batch)
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Preserves any available rewards.
     * @param payoutGroupId The payout group ID
     * @param accounts Array of accounts to register
     */
    function registrarRegisterRewardAddressBatch(uint32 payoutGroupId, address[] calldata accounts) external onlyPayoutGroupRegistrarRole {
        for (uint256 i = 0; i < accounts.length; i++) {
            _internalRegisterRewardAddress(payoutGroupId, accounts[i]);
        }
    }

    /**
     * @notice Unregister multiple accounts from a payout group (Paxos registrar batch)
     * @dev Restricted to PAYOUT_GROUP_REGISTRAR_ROLE. Includes claiming to configured destination.
     * @param payoutGroupId The payout group ID
     * @param accounts Array of accounts to unregister
     */
    function registrarUnregisterRewardAddressBatch(uint32 payoutGroupId, address[] calldata accounts) external onlyPayoutGroupRegistrarRole {
        for (uint256 i = 0; i < accounts.length; i++) {
            _internalUnregisterRewardAddress(payoutGroupId, accounts[i]);
        }
    }

    /**
     * @notice Register an account to a payout group with signature validation (bytes signature version)
     * @dev Account signs EIP-712 structured data to authorize registration. Supports both EOA and contract wallets via EIP-1271.
     * @param payoutGroupId The payout group ID to register with
     * @param account The account to register (must match signature signer)
     * @param nonce A unique random nonce for this authorization
     * @param deadline Deadline for signature validity
     * @param signature Packed signature bytes (65 bytes for EOA, variable for contract wallets)
     */
    function registerRewardAddress(
        uint32 payoutGroupId,
        address account,
        bytes32 nonce,
        uint256 deadline,
        bytes memory signature
    ) external {
        _registerRewardAddress(payoutGroupId, account, nonce, deadline, signature);
    }

    /**
     * @notice Unregister an account from a payout group (claimer or manager-initiated, no signature required)
     * @dev Claimer OR manager of payoutGroupId calls this to unregister an address. Forces claim too.
     * @param payoutGroupId The payout group ID
     * @param account The account to unregister
     */
    function unregisterRewardAddress(uint32 payoutGroupId, address account) external whenNotPaused {
        // Verify caller is the claimer OR manager for this payout group
        if (!_isClaimerOrManager(payoutGroupId)) revert NotAccountClaimer();

        _internalUnregisterRewardAddress(payoutGroupId, account);
    }

    /**
     * @notice Propose registration of an account to a payout group (for smart contracts that cannot sign)
     * @dev Callable by claimer/manager OR registrar role. Creates pending proposal that must be accepted by account.
     * @param payoutGroupId The payout group ID
     * @param account The account to propose for registration
     */
    function proposeRegisterRewardAddress(uint32 payoutGroupId, address account) external {
        // Check authorization: must be claimer/manager OR registrar
        bool isClaimerOrManager = _isClaimerOrManager(payoutGroupId);
        bool isRegistrar = hasRole(Roles.PAYOUT_GROUP_REGISTRAR_ROLE, msg.sender);

        if (!isClaimerOrManager && !isRegistrar) {
            revert UnauthorizedRegistration();
        }

        // Validate inputs
        if (account == address(0)) revert InvalidAccount();
        if (account == address(this)) revert ContractCannotBeRegistered();
        if (!_isPayoutGroupActive(payoutGroupId)) revert PayoutGroupNotFound();

        // Prevent claim source from being registered to payout groups
        if (account == adminConfig.claimSource) revert ClaimSourceCannotBeRegistered();

        // Note: If account is already registered to another active payout group,
        // _internalRegisterRewardAddress will auto-unregister when the proposal is accepted

        // Store the pending proposal
        _pendingRegistrations[account] = PendingRegistration({
            payoutGroupId: payoutGroupId,
            proposer: msg.sender
        });

        emit RegistrationProposed(account, payoutGroupId, msg.sender);
    }

    /**
     * @notice Accept a pending registration proposal
     * @dev Must be called by the account that was proposed for registration
     * @param payoutGroupId The payout group ID to register to
     */
    function acceptRegisterRewardAddress(uint32 payoutGroupId) external {
        // Load the pending proposal for this caller
        PendingRegistration memory proposal = _pendingRegistrations[msg.sender];

        // Validate proposal exists and matches
        if (proposal.proposer == address(0)) revert NoRegistrationProposal();
        if (proposal.payoutGroupId != payoutGroupId) revert PayoutGroupMismatch(proposal.payoutGroupId, payoutGroupId);

        // Delete the proposal first (checks-effects-interactions pattern)
        // Note: If account is already registered, _internalRegisterRewardAddress will auto-unregister
        delete _pendingRegistrations[msg.sender];

        // Execute the registration
        _internalRegisterRewardAddress(payoutGroupId, msg.sender);

        emit RegistrationAccepted(msg.sender, payoutGroupId);
    }

    /**
     * @notice Cancel a pending registration proposal
     * @dev Can only be called by the address that made the proposal
     * @param account The account whose proposal to cancel
     */
    function cancelRegistrationProposal(address account) external {
        PendingRegistration memory proposal = _pendingRegistrations[account];

        // Validate proposal exists
        if (proposal.proposer == address(0)) revert NoRegistrationProposal();

        // Validate caller is the proposer
        if (proposal.proposer != msg.sender) revert NotProposer();

        // Store payoutGroupId before deletion for event
        uint32 payoutGroupId = proposal.payoutGroupId;

        // Delete the proposal
        delete _pendingRegistrations[account];

        emit RegistrationProposalCancelled(account, payoutGroupId, msg.sender);
    }

    // ============ VIEW FUNCTIONS ============

    /**
     * @notice Get available rewards for an account (spec-compliant, shares model)
     * @param account The account to check
     * @return Available rewards amount
     */
    function availableRewardsOf(address account) external view returns (uint256) {
        return _availableRewardsOf(account);
    }

    /**
     * @notice Get available rewards for multiple accounts
     * @param accounts The accounts to check
     * @return rewards Array of available rewards amounts (same order as input accounts)
     */
    function availableRewardsOfBatch(address[] calldata accounts) external view returns (uint256[] memory rewards) {
        rewards = new uint256[](accounts.length);
        for (uint256 i = 0; i < accounts.length;) {
            rewards[i] = _availableRewardsOf(accounts[i]);
            unchecked { ++i; }
        }
        return rewards;
    }

    /**
     * @dev Internal function to calculate available rewards for an account
     * @param account The account to check
     * @return Available rewards amount
     */
    function _availableRewardsOf(address account) internal view returns (uint256) {
        TokenAccountData memory wallet = _getBalanceData(account);

        if (wallet.payoutGroupId == 0) {
            return 0; // No payout group
        }

        if (!_isPayoutGroupActive(wallet.payoutGroupId)) {
            return 0; // Inactive payout group
        }

        // Standard calculation for all accounts (shares model)
        // Get the multiplier for this account's payout group
        PayoutGroupData memory payoutGroup = payoutData[wallet.payoutGroupId];
        uint32 multiplierId = payoutGroup.multiplierId;
        uint256 currentMultiplier = _getActiveMultiplier(multiplierId);

        // Handle claimAll detection using timestamps (monotonically non-decreasing)
        uint256 shares = SharesLib.handleClaimAllDetection(
            uint256(wallet.balance),
            uint256(wallet.shares),
            wallet.lastUpdateTime,
            payoutGroup.lastClaimAllTime,
            uint256(payoutGroup.lastClaimAllMultiplier)
        );

        // Calculate rewards from shares using current multiplier
        // This gives rewards "up to now" by applying multiplier growth to the preserved shares
        return SharesLib.calcRewards(shares, currentMultiplier, uint256(wallet.balance));
    }

    /**
     * @notice Get payout group ID for an account
     * @param account The account to check
     * @return The payout group ID (0 if none)
     */
    function payoutGroupIdOf(address account) external view returns (uint32) {
        return _getBalanceData(account).payoutGroupId;
    }


    /**
     * @notice Get payout group available rewards by ID (spec-compliant, shares model)
     * @param payoutGroupId The payout group ID
     * @return Total available rewards for this payout group
     */
    function getPayoutGroupAvailableRewards(uint32 payoutGroupId) external view returns (uint256) {
        if (!_isPayoutGroupActive(payoutGroupId)) return 0;

        PayoutGroupData memory payoutGroup = payoutData[payoutGroupId];
        uint32 multiplierId = payoutGroup.multiplierId;

        // Calculate on-demand using shares model (same logic as _executeClaimAll)
        uint256 currentMultiplier = _getActiveMultiplier(multiplierId);
        uint256 groupBalance = uint256(payoutGroup.balance);
        uint256 groupShares = uint256(payoutGroup.shares);

        // Calculate rewards from shares
        return SharesLib.calcRewards(groupShares, currentMultiplier, groupBalance);
    }

    /**
     * @notice Get payout group multiplier ID (spec-compliant)
     * @param payoutGroupId The payout group ID
     * @return The multiplier ID for this payout group
     */
    function getPayoutGroupMultId(uint32 payoutGroupId) external view returns (uint32) {
        if (!_isPayoutGroupActive(payoutGroupId)) return 0;

        return payoutData[payoutGroupId].multiplierId;
    }

    /**
     * @notice Get payout group claimer
     * @param payoutGroupId The payout group ID
     * @return The claimer address
     */
    function getPayoutGroupClaimer(uint32 payoutGroupId) external view returns (address) {
        return payoutIdToClaimer[payoutGroupId];
    }

    /**
     * @notice Get payout group manager
     * @param payoutGroupId The payout group ID
     * @return The manager address (address(0) if not set)
     */
    function getPayoutGroupManager(uint32 payoutGroupId) external view returns (address) {
        return payoutIdToManager[payoutGroupId];
    }

    /**
     * @notice Get payout group destination
     * @param payoutGroupId The payout group ID
     * @return The destination address (defaults to claimer if not set)
     */
    function getPayoutGroupDestination(uint32 payoutGroupId) external view returns (address) {
        return _getPayoutDestination(payoutGroupId);
    }

    /**
     * @notice Get pending registration proposal for an account
     * @param account The account to check
     * @return payoutGroupId The payout group ID in the proposal (0 if no proposal)
     * @return proposer The address that proposed the registration (zero address if no proposal)
     */
    function getPendingRegistration(address account) external view returns (uint32 payoutGroupId, address proposer) {
        PendingRegistration memory proposal = _pendingRegistrations[account];
        return (proposal.payoutGroupId, proposal.proposer);
    }

    /**
     * @notice Get payout group balance by ID (spec-compliant)
     * @param payoutGroupId The payout group ID
     * @return The balance for this payout group
     */
    function getPayoutGroupBalance(uint32 payoutGroupId) external view returns (uint256) {
        if (!_isPayoutGroupActive(payoutGroupId)) return 0;
        return uint256(payoutData[payoutGroupId].balance);
    }

    /**
     * @notice Check if partner-initiated signature-based registrations are enabled
     * @return Whether partner-initiated signature-based registrations are enabled
     */
    function isPartnerSignedRegistrationsEnabled() external view returns (bool) {
        return globalTransferSettings.partnerSignedRegistrationsEnabled;
    }


    // ============ INTERNAL HELPER FUNCTIONS ============

    /**
     * @dev Internal function to handle reward address registration with bytes signature
     * @param payoutGroupId The payout group ID to register with
     * @param account The account to register (must match signature signer)
     * @param nonce A unique random nonce for this authorization
     * @param deadline Deadline for signature validity
     * @param signature Packed signature bytes
     */
    function _registerRewardAddress(
        uint32 payoutGroupId,
        address account,
        bytes32 nonce,
        uint256 deadline,
        bytes memory signature
    ) internal {
        // Check if feature is enabled
        if (!globalTransferSettings.partnerSignedRegistrationsEnabled) revert PartnerSignedRegistrationsDisabled();

        // Verify caller is the claimer OR manager for this payout group
        if (!_isClaimerOrManager(payoutGroupId)) revert NotAccountClaimer();
        if (block.timestamp > deadline) revert SignatureExpired();

        // Check nonce hasn't been used
        if (_registrationAuthState[account][nonce]) revert AuthorizationAlreadyUsed();

        // Mark nonce as used
        _registrationAuthState[account][nonce] = true;

        // Build EIP-712 digest
        bytes32 digest = keccak256(abi.encodePacked(
            EIP712_VERSION_PREFIX,
            DOMAIN_SEPARATOR(),
            keccak256(abi.encode(
                REGISTER_REWARD_ADDRESS_TYPEHASH,
                account,
                payoutGroupId,
                nonce,
                deadline
            ))
        ));

        // Verify signature matches account
        if (!SignatureChecker.isValidSignatureNow(account, digest, signature)) revert InvalidSignature();

        _internalRegisterRewardAddress(uint32(payoutGroupId), account);
    }

    /**
     * @dev Internal function to register an account to a payout group (shares model)
     */
    function _internalRegisterRewardAddress(uint32 payoutGroupId, address account) internal {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();

        // Prevent claim source from being registered to payout groups
        if (account == adminConfig.claimSource) revert ClaimSourceCannotBeRegistered();

        // Prevent frozen accounts from being registered
        if (_isFrozen(account)) revert AddressFrozen();

        // Prevent contract address from being registered to payout groups
        if (account == address(this)) revert ContractCannotBeRegistered();

        // Load account balance data
        TokenAccountData memory wallet = _getBalanceData(account);

        // Idempotent: if already registered to the SAME payout group, skip (no-op)
        if (wallet.payoutGroupId == payoutGroupId) {
            return; // Already in desired state
        }

        // Auto-unregister from current payout group if registered to a different active group
        // This allows users to switch payout groups with a single signature
        // (claims rewards to old destination before switching)
        if (wallet.payoutGroupId != 0 && _isPayoutGroupActive(wallet.payoutGroupId)) {
            _internalUnregisterRewardAddress(wallet.payoutGroupId, account);
            // Reload wallet data after unregister (shares were reset)
            wallet = _getBalanceData(account);
        }

        // Load payout group data
        PayoutGroupData storage payoutGroup = payoutData[payoutGroupId];
        uint32 multiplierId = payoutGroup.multiplierId;
        uint256 currentMultiplier = _getActiveMultiplier(multiplierId);

        // Calculate new shares based on actual balance
        uint256 newShares = SharesLib.calcShares(uint256(wallet.balance), currentMultiplier);

        // Update account with new payout group (shares model)
        uint40 currentTime = uint40(block.timestamp);
        _setBalanceData(
            account,
            uint256(wallet.balance),
            newShares,
            uint256(payoutGroupId),
            currentTime
        );

        // Update payout group balance and shares (wallet.balance is never negative)
        // Load payoutGroup to memory for optimization
        PayoutGroupData memory payoutGroupMem = payoutData[payoutGroupId];

        _updatePayoutGroupBals(payoutGroupId, payoutGroupMem, int256(uint256(wallet.balance)), int256(newShares));

        address claimer = payoutIdToClaimer[payoutGroupId];
        emit AccountRegistered(account, payoutGroupId, claimer);
    }

    /**
     * @dev Internal function to unregister an account from a payout group (shares model)
     */
    function _internalUnregisterRewardAddress(uint32 payoutGroupId, address account) internal {
        TokenAccountData memory wallet = _getBalanceData(account);

        // Idempotent: if already unregistered (payoutGroupId == 0), skip (no-op)
        if (wallet.payoutGroupId == 0) {
            return; // Already in desired state
        }

        // Verify account is registered to the correct payout group
        if (wallet.payoutGroupId != payoutGroupId) revert NotAccountClaimer();

        // Verify payout group is active (prevents unregistering from deleted groups)
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();

        // Claim any available rewards to configured destination before unregistering
        address destination = _getPayoutDestination(payoutGroupId);
        _claimIndividualRewards(account, destination);

        // Reload wallet data after claim (shares were reset)
        TokenAccountData memory updatedWallet = _getBalanceData(account);

        // Calculate deltas for hierarchical updates (removing this account)
        int256 balanceDelta = -int256(uint256(updatedWallet.balance));
        int256 sharesDelta = -int256(uint256(updatedWallet.shares));

        // Deregister - clear payout group assignment (set shares=0, payoutGroupId=0, lastUpdateTime=0)
        _setBalanceData(account, uint256(updatedWallet.balance), 0, 0, 0);

        // Get payout group data
        PayoutGroupData memory payoutGroup = payoutData[payoutGroupId];
        // Update payout group balance and shares
        _updatePayoutGroupBals(payoutGroupId, payoutGroup, balanceDelta, sharesDelta);

        address claimer = payoutIdToClaimer[payoutGroupId];
        emit AccountDeregistered(account, payoutGroupId, claimer);
    }
}


// --- File: contracts/zeppelin/UpgradeabilityProxy.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import './Proxy.sol';
import './AddressUtils.sol';

/**
 * @title UpgradeabilityProxy
 * @dev This contract implements a proxy that allows to change the
 * implementation address to which it will delegate.
 * Such a change is called an implementation upgrade.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract UpgradeabilityProxy is Proxy {
    /**
     * @dev Emitted when the implementation is upgraded.
     * @param implementation Address of the new implementation.
     */
    event Upgraded(address implementation);

    /**
     * @dev Storage slot with the address of the current implementation.
     * This is the keccak-256 hash of "org.zeppelinos.proxy.implementation", and is
     * validated in the constructor.
     */
    bytes32 private constant IMPLEMENTATION_SLOT = 0x7050c9e0f4ca769c69bd3a8ef740bc37934f8e2c036e5a723fd8ee048ed3f8c3;

    /**
     * @dev Contract constructor.
     * @param implementation Address of the initial implementation.
     */
    constructor(address implementation) {
        assert(IMPLEMENTATION_SLOT == keccak256("org.zeppelinos.proxy.implementation"));

        _setImplementation(implementation);
    }

    /**
     * @dev Returns the current implementation.
     * @return impl Address of the current implementation
     */
    function _implementation() internal view override returns (address impl) {
        bytes32 slot = IMPLEMENTATION_SLOT;
        assembly {
            impl := sload(slot)
        }
    }

    /**
     * @dev Upgrades the proxy to a new implementation.
     * @param newImplementation Address of the new implementation.
     */
    function _upgradeTo(address newImplementation) internal {
        _setImplementation(newImplementation);
        emit Upgraded(newImplementation);
    }

    /**
     * @dev Sets the implementation address of the proxy.
     * @param newImplementation Address of the new implementation.
     */
    function _setImplementation(address newImplementation) private {
        require(AddressUtils.isContract(newImplementation), "Cannot set a proxy implementation to a non-contract address");

        bytes32 slot = IMPLEMENTATION_SLOT;

        assembly {
            sstore(slot, newImplementation)
        }
    }
}


// --- File: contracts/lib/fixture/RateLimitFixture.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { RateLimit } from "../RateLimit.sol";

/**
 * @dev Wrapper around RateLimit.
 * Used for testing purposes only
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract RateLimitFixture {
    RateLimit.Storage rateLimitStorage;

    constructor(RateLimit.LimitConfig memory limitConfig) {
        rateLimitStorage.limitConfig = limitConfig;
    }

    function checkNewEvent(
        uint256 timestamp,
        uint256 amount
    ) external {
        RateLimit.checkNewEvent(timestamp, amount, rateLimitStorage);
    }

    function getRemainingAmount(uint256 timestamp) external view returns (uint256) {
        return RateLimit.getRemainingAmount(timestamp, rateLimitStorage);
    }

    function updateLimitConfig(
        RateLimit.LimitConfig memory limitConfig_
    )
        external
    {
        rateLimitStorage.limitConfig = limitConfig_;
    }

    function getLimitConfig() public view returns (RateLimit.LimitConfig memory) {
        return rateLimitStorage.limitConfig;
    }

    function remainingAmount() public view returns (uint256) {
        return rateLimitStorage.remainingAmount;
    }
}

// --- File: @openzeppelin/contracts/utils/cryptography/ECDSA.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/cryptography/ECDSA.sol)

pragma solidity ^0.8.0;

import "../Strings.sol";

/**
 * @dev Elliptic Curve Digital Signature Algorithm (ECDSA) operations.
 *
 * These functions can be used to verify that a message was signed by the holder
 * of the private keys of a given address.
 */
library ECDSA {
    enum RecoverError {
        NoError,
        InvalidSignature,
        InvalidSignatureLength,
        InvalidSignatureS,
        InvalidSignatureV // Deprecated in v4.8
    }

    function _throwError(RecoverError error) private pure {
        if (error == RecoverError.NoError) {
            return; // no error: do nothing
        } else if (error == RecoverError.InvalidSignature) {
            revert("ECDSA: invalid signature");
        } else if (error == RecoverError.InvalidSignatureLength) {
            revert("ECDSA: invalid signature length");
        } else if (error == RecoverError.InvalidSignatureS) {
            revert("ECDSA: invalid signature 's' value");
        }
    }

    /**
     * @dev Returns the address that signed a hashed message (`hash`) with
     * `signature` or error string. This address can then be used for verification purposes.
     *
     * The `ecrecover` EVM opcode allows for malleable (non-unique) signatures:
     * this function rejects them by requiring the `s` value to be in the lower
     * half order, and the `v` value to be either 27 or 28.
     *
     * IMPORTANT: `hash` _must_ be the result of a hash operation for the
     * verification to be secure: it is possible to craft signatures that
     * recover to arbitrary addresses for non-hashed data. A safe way to ensure
     * this is by receiving a hash of the original message (which may otherwise
     * be too long), and then calling {toEthSignedMessageHash} on it.
     *
     * Documentation for signature generation:
     * - with https://web3js.readthedocs.io/en/v1.3.4/web3-eth-accounts.html#sign[Web3.js]
     * - with https://docs.ethers.io/v5/api/signer/#Signer-signMessage[ethers]
     *
     * _Available since v4.3._
     */
    function tryRecover(bytes32 hash, bytes memory signature) internal pure returns (address, RecoverError) {
        if (signature.length == 65) {
            bytes32 r;
            bytes32 s;
            uint8 v;
            // ecrecover takes the signature parameters, and the only way to get them
            // currently is to use assembly.
            /// @solidity memory-safe-assembly
            assembly {
                r := mload(add(signature, 0x20))
                s := mload(add(signature, 0x40))
                v := byte(0, mload(add(signature, 0x60)))
            }
            return tryRecover(hash, v, r, s);
        } else {
            return (address(0), RecoverError.InvalidSignatureLength);
        }
    }

    /**
     * @dev Returns the address that signed a hashed message (`hash`) with
     * `signature`. This address can then be used for verification purposes.
     *
     * The `ecrecover` EVM opcode allows for malleable (non-unique) signatures:
     * this function rejects them by requiring the `s` value to be in the lower
     * half order, and the `v` value to be either 27 or 28.
     *
     * IMPORTANT: `hash` _must_ be the result of a hash operation for the
     * verification to be secure: it is possible to craft signatures that
     * recover to arbitrary addresses for non-hashed data. A safe way to ensure
     * this is by receiving a hash of the original message (which may otherwise
     * be too long), and then calling {toEthSignedMessageHash} on it.
     */
    function recover(bytes32 hash, bytes memory signature) internal pure returns (address) {
        (address recovered, RecoverError error) = tryRecover(hash, signature);
        _throwError(error);
        return recovered;
    }

    /**
     * @dev Overload of {ECDSA-tryRecover} that receives the `r` and `vs` short-signature fields separately.
     *
     * See https://eips.ethereum.org/EIPS/eip-2098[EIP-2098 short signatures]
     *
     * _Available since v4.3._
     */
    function tryRecover(bytes32 hash, bytes32 r, bytes32 vs) internal pure returns (address, RecoverError) {
        bytes32 s = vs & bytes32(0x7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff);
        uint8 v = uint8((uint256(vs) >> 255) + 27);
        return tryRecover(hash, v, r, s);
    }

    /**
     * @dev Overload of {ECDSA-recover} that receives the `r and `vs` short-signature fields separately.
     *
     * _Available since v4.2._
     */
    function recover(bytes32 hash, bytes32 r, bytes32 vs) internal pure returns (address) {
        (address recovered, RecoverError error) = tryRecover(hash, r, vs);
        _throwError(error);
        return recovered;
    }

    /**
     * @dev Overload of {ECDSA-tryRecover} that receives the `v`,
     * `r` and `s` signature fields separately.
     *
     * _Available since v4.3._
     */
    function tryRecover(bytes32 hash, uint8 v, bytes32 r, bytes32 s) internal pure returns (address, RecoverError) {
        // EIP-2 still allows signature malleability for ecrecover(). Remove this possibility and make the signature
        // unique. Appendix F in the Ethereum Yellow paper (https://ethereum.github.io/yellowpaper/paper.pdf), defines
        // the valid range for s in (301): 0 < s < secp256k1n ÷ 2 + 1, and for v in (302): v ∈ {27, 28}. Most
        // signatures from current libraries generate a unique signature with an s-value in the lower half order.
        //
        // If your library generates malleable signatures, such as s-values in the upper range, calculate a new s-value
        // with 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141 - s1 and flip v from 27 to 28 or
        // vice versa. If your library also generates signatures with 0/1 for v instead 27/28, add 27 to v to accept
        // these malleable signatures as well.
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            return (address(0), RecoverError.InvalidSignatureS);
        }

        // If the signature is valid (and not malleable), return the signer address
        address signer = ecrecover(hash, v, r, s);
        if (signer == address(0)) {
            return (address(0), RecoverError.InvalidSignature);
        }

        return (signer, RecoverError.NoError);
    }

    /**
     * @dev Overload of {ECDSA-recover} that receives the `v`,
     * `r` and `s` signature fields separately.
     */
    function recover(bytes32 hash, uint8 v, bytes32 r, bytes32 s) internal pure returns (address) {
        (address recovered, RecoverError error) = tryRecover(hash, v, r, s);
        _throwError(error);
        return recovered;
    }

    /**
     * @dev Returns an Ethereum Signed Message, created from a `hash`. This
     * produces hash corresponding to the one signed with the
     * https://eth.wiki/json-rpc/API#eth_sign[`eth_sign`]
     * JSON-RPC method as part of EIP-191.
     *
     * See {recover}.
     */
    function toEthSignedMessageHash(bytes32 hash) internal pure returns (bytes32 message) {
        // 32 is the length in bytes of hash,
        // enforced by the type signature above
        /// @solidity memory-safe-assembly
        assembly {
            mstore(0x00, "\x19Ethereum Signed Message:\n32")
            mstore(0x1c, hash)
            message := keccak256(0x00, 0x3c)
        }
    }

    /**
     * @dev Returns an Ethereum Signed Message, created from `s`. This
     * produces hash corresponding to the one signed with the
     * https://eth.wiki/json-rpc/API#eth_sign[`eth_sign`]
     * JSON-RPC method as part of EIP-191.
     *
     * See {recover}.
     */
    function toEthSignedMessageHash(bytes memory s) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n", Strings.toString(s.length), s));
    }

    /**
     * @dev Returns an Ethereum Signed Typed Data, created from a
     * `domainSeparator` and a `structHash`. This produces hash corresponding
     * to the one signed with the
     * https://eips.ethereum.org/EIPS/eip-712[`eth_signTypedData`]
     * JSON-RPC method as part of EIP-712.
     *
     * See {recover}.
     */
    function toTypedDataHash(bytes32 domainSeparator, bytes32 structHash) internal pure returns (bytes32 data) {
        /// @solidity memory-safe-assembly
        assembly {
            let ptr := mload(0x40)
            mstore(ptr, "\x19\x01")
            mstore(add(ptr, 0x02), domainSeparator)
            mstore(add(ptr, 0x22), structHash)
            data := keccak256(ptr, 0x42)
        }
    }

    /**
     * @dev Returns an Ethereum Signed Data with intended validator, created from a
     * `validator` and `data` according to the version 0 of EIP-191.
     *
     * See {recover}.
     */
    function toDataWithIntendedValidatorHash(address validator, bytes memory data) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked("\x19\x00", validator, data));
    }
}


// --- File: @openzeppelin/contracts-upgradeable/utils/ContextUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.4) (utils/Context.sol)

pragma solidity ^0.8.0;
import {Initializable} from "../proxy/utils/Initializable.sol";

/**
 * @dev Provides information about the current execution context, including the
 * sender of the transaction and its data. While these are generally available
 * via msg.sender and msg.data, they should not be accessed in such a direct
 * manner, since when dealing with meta-transactions the account sending and
 * paying for execution may not be the actual sender (as far as an application
 * is concerned).
 *
 * This contract is only required for intermediate, library-like contracts.
 */
abstract contract ContextUpgradeable is Initializable {
    function __Context_init() internal onlyInitializing {
    }

    function __Context_init_unchained() internal onlyInitializing {
    }
    function _msgSender() internal view virtual returns (address) {
        return msg.sender;
    }

    function _msgData() internal view virtual returns (bytes calldata) {
        return msg.data;
    }

    function _contextSuffixLength() internal view virtual returns (uint256) {
        return 0;
    }

    /**
     * @dev This empty reserved space is put in place to allow future versions to add new
     * variables without shifting down storage in the inheritance chain.
     * See https://docs.openzeppelin.com/contracts/4.x/upgradeable#storage_gaps
     */
    uint256[50] private __gap;
}


// --- File: @openzeppelin/contracts-upgradeable/utils/math/MathUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/math/Math.sol)

pragma solidity ^0.8.0;

/**
 * @dev Standard math utilities missing in the Solidity language.
 */
library MathUpgradeable {
    enum Rounding {
        Down, // Toward negative infinity
        Up, // Toward infinity
        Zero // Toward zero
    }

    /**
     * @dev Returns the largest of two numbers.
     */
    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    /**
     * @dev Returns the smallest of two numbers.
     */
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    /**
     * @dev Returns the average of two numbers. The result is rounded towards
     * zero.
     */
    function average(uint256 a, uint256 b) internal pure returns (uint256) {
        // (a + b) / 2 can overflow.
        return (a & b) + (a ^ b) / 2;
    }

    /**
     * @dev Returns the ceiling of the division of two numbers.
     *
     * This differs from standard division with `/` in that it rounds up instead
     * of rounding down.
     */
    function ceilDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        // (a + b - 1) / b can overflow on addition, so we distribute.
        return a == 0 ? 0 : (a - 1) / b + 1;
    }

    /**
     * @notice Calculates floor(x * y / denominator) with full precision. Throws if result overflows a uint256 or denominator == 0
     * @dev Original credit to Remco Bloemen under MIT license (https://xn--2-umb.com/21/muldiv)
     * with further edits by Uniswap Labs also under MIT license.
     */
    function mulDiv(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256 result) {
        unchecked {
            // 512-bit multiply [prod1 prod0] = x * y. Compute the product mod 2^256 and mod 2^256 - 1, then use
            // use the Chinese Remainder Theorem to reconstruct the 512 bit result. The result is stored in two 256
            // variables such that product = prod1 * 2^256 + prod0.
            uint256 prod0; // Least significant 256 bits of the product
            uint256 prod1; // Most significant 256 bits of the product
            assembly {
                let mm := mulmod(x, y, not(0))
                prod0 := mul(x, y)
                prod1 := sub(sub(mm, prod0), lt(mm, prod0))
            }

            // Handle non-overflow cases, 256 by 256 division.
            if (prod1 == 0) {
                // Solidity will revert if denominator == 0, unlike the div opcode on its own.
                // The surrounding unchecked block does not change this fact.
                // See https://docs.soliditylang.org/en/latest/control-structures.html#checked-or-unchecked-arithmetic.
                return prod0 / denominator;
            }

            // Make sure the result is less than 2^256. Also prevents denominator == 0.
            require(denominator > prod1, "Math: mulDiv overflow");

            ///////////////////////////////////////////////
            // 512 by 256 division.
            ///////////////////////////////////////////////

            // Make division exact by subtracting the remainder from [prod1 prod0].
            uint256 remainder;
            assembly {
                // Compute remainder using mulmod.
                remainder := mulmod(x, y, denominator)

                // Subtract 256 bit number from 512 bit number.
                prod1 := sub(prod1, gt(remainder, prod0))
                prod0 := sub(prod0, remainder)
            }

            // Factor powers of two out of denominator and compute largest power of two divisor of denominator. Always >= 1.
            // See https://cs.stackexchange.com/q/138556/92363.

            // Does not overflow because the denominator cannot be zero at this stage in the function.
            uint256 twos = denominator & (~denominator + 1);
            assembly {
                // Divide denominator by twos.
                denominator := div(denominator, twos)

                // Divide [prod1 prod0] by twos.
                prod0 := div(prod0, twos)

                // Flip twos such that it is 2^256 / twos. If twos is zero, then it becomes one.
                twos := add(div(sub(0, twos), twos), 1)
            }

            // Shift in bits from prod1 into prod0.
            prod0 |= prod1 * twos;

            // Invert denominator mod 2^256. Now that denominator is an odd number, it has an inverse modulo 2^256 such
            // that denominator * inv = 1 mod 2^256. Compute the inverse by starting with a seed that is correct for
            // four bits. That is, denominator * inv = 1 mod 2^4.
            uint256 inverse = (3 * denominator) ^ 2;

            // Use the Newton-Raphson iteration to improve the precision. Thanks to Hensel's lifting lemma, this also works
            // in modular arithmetic, doubling the correct bits in each step.
            inverse *= 2 - denominator * inverse; // inverse mod 2^8
            inverse *= 2 - denominator * inverse; // inverse mod 2^16
            inverse *= 2 - denominator * inverse; // inverse mod 2^32
            inverse *= 2 - denominator * inverse; // inverse mod 2^64
            inverse *= 2 - denominator * inverse; // inverse mod 2^128
            inverse *= 2 - denominator * inverse; // inverse mod 2^256

            // Because the division is now exact we can divide by multiplying with the modular inverse of denominator.
            // This will give us the correct result modulo 2^256. Since the preconditions guarantee that the outcome is
            // less than 2^256, this is the final result. We don't need to compute the high bits of the result and prod1
            // is no longer required.
            result = prod0 * inverse;
            return result;
        }
    }

    /**
     * @notice Calculates x * y / denominator with full precision, following the selected rounding direction.
     */
    function mulDiv(uint256 x, uint256 y, uint256 denominator, Rounding rounding) internal pure returns (uint256) {
        uint256 result = mulDiv(x, y, denominator);
        if (rounding == Rounding.Up && mulmod(x, y, denominator) > 0) {
            result += 1;
        }
        return result;
    }

    /**
     * @dev Returns the square root of a number. If the number is not a perfect square, the value is rounded down.
     *
     * Inspired by Henry S. Warren, Jr.'s "Hacker's Delight" (Chapter 11).
     */
    function sqrt(uint256 a) internal pure returns (uint256) {
        if (a == 0) {
            return 0;
        }

        // For our first guess, we get the biggest power of 2 which is smaller than the square root of the target.
        //
        // We know that the "msb" (most significant bit) of our target number `a` is a power of 2 such that we have
        // `msb(a) <= a < 2*msb(a)`. This value can be written `msb(a)=2**k` with `k=log2(a)`.
        //
        // This can be rewritten `2**log2(a) <= a < 2**(log2(a) + 1)`
        // → `sqrt(2**k) <= sqrt(a) < sqrt(2**(k+1))`
        // → `2**(k/2) <= sqrt(a) < 2**((k+1)/2) <= 2**(k/2 + 1)`
        //
        // Consequently, `2**(log2(a) / 2)` is a good first approximation of `sqrt(a)` with at least 1 correct bit.
        uint256 result = 1 << (log2(a) >> 1);

        // At this point `result` is an estimation with one bit of precision. We know the true value is a uint128,
        // since it is the square root of a uint256. Newton's method converges quadratically (precision doubles at
        // every iteration). We thus need at most 7 iteration to turn our partial result with one bit of precision
        // into the expected uint128 result.
        unchecked {
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            return min(result, a / result);
        }
    }

    /**
     * @notice Calculates sqrt(a), following the selected rounding direction.
     */
    function sqrt(uint256 a, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = sqrt(a);
            return result + (rounding == Rounding.Up && result * result < a ? 1 : 0);
        }
    }

    /**
     * @dev Return the log in base 2, rounded down, of a positive value.
     * Returns 0 if given 0.
     */
    function log2(uint256 value) internal pure returns (uint256) {
        uint256 result = 0;
        unchecked {
            if (value >> 128 > 0) {
                value >>= 128;
                result += 128;
            }
            if (value >> 64 > 0) {
                value >>= 64;
                result += 64;
            }
            if (value >> 32 > 0) {
                value >>= 32;
                result += 32;
            }
            if (value >> 16 > 0) {
                value >>= 16;
                result += 16;
            }
            if (value >> 8 > 0) {
                value >>= 8;
                result += 8;
            }
            if (value >> 4 > 0) {
                value >>= 4;
                result += 4;
            }
            if (value >> 2 > 0) {
                value >>= 2;
                result += 2;
            }
            if (value >> 1 > 0) {
                result += 1;
            }
        }
        return result;
    }

    /**
     * @dev Return the log in base 2, following the selected rounding direction, of a positive value.
     * Returns 0 if given 0.
     */
    function log2(uint256 value, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = log2(value);
            return result + (rounding == Rounding.Up && 1 << result < value ? 1 : 0);
        }
    }

    /**
     * @dev Return the log in base 10, rounded down, of a positive value.
     * Returns 0 if given 0.
     */
    function log10(uint256 value) internal pure returns (uint256) {
        uint256 result = 0;
        unchecked {
            if (value >= 10 ** 64) {
                value /= 10 ** 64;
                result += 64;
            }
            if (value >= 10 ** 32) {
                value /= 10 ** 32;
                result += 32;
            }
            if (value >= 10 ** 16) {
                value /= 10 ** 16;
                result += 16;
            }
            if (value >= 10 ** 8) {
                value /= 10 ** 8;
                result += 8;
            }
            if (value >= 10 ** 4) {
                value /= 10 ** 4;
                result += 4;
            }
            if (value >= 10 ** 2) {
                value /= 10 ** 2;
                result += 2;
            }
            if (value >= 10 ** 1) {
                result += 1;
            }
        }
        return result;
    }

    /**
     * @dev Return the log in base 10, following the selected rounding direction, of a positive value.
     * Returns 0 if given 0.
     */
    function log10(uint256 value, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = log10(value);
            return result + (rounding == Rounding.Up && 10 ** result < value ? 1 : 0);
        }
    }

    /**
     * @dev Return the log in base 256, rounded down, of a positive value.
     * Returns 0 if given 0.
     *
     * Adding one to the result gives the number of pairs of hex symbols needed to represent `value` as a hex string.
     */
    function log256(uint256 value) internal pure returns (uint256) {
        uint256 result = 0;
        unchecked {
            if (value >> 128 > 0) {
                value >>= 128;
                result += 16;
            }
            if (value >> 64 > 0) {
                value >>= 64;
                result += 8;
            }
            if (value >> 32 > 0) {
                value >>= 32;
                result += 4;
            }
            if (value >> 16 > 0) {
                value >>= 16;
                result += 2;
            }
            if (value >> 8 > 0) {
                result += 1;
            }
        }
        return result;
    }

    /**
     * @dev Return the log in base 256, following the selected rounding direction, of a positive value.
     * Returns 0 if given 0.
     */
    function log256(uint256 value, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = log256(value);
            return result + (rounding == Rounding.Up && 1 << (result << 3) < value ? 1 : 0);
        }
    }
}


// --- File: contracts/lib/PaxosBaseAbstract.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { Roles } from "./Roles.sol";

/**
 * @title PaxosBaseAbstract contract
 * @dev An abstract contract for Paxos tokens with additional internal functions.
 * @custom:security-contact smart-contract-security@paxos.com
 */
abstract contract PaxosBaseAbstract {
    // All base errors.
    error ZeroAddress();
    error ContractPaused();
    error AlreadyPaused();
    error AlreadyUnPaused();
    error AddressFrozen();
    error InvalidPermission();
    error AccessControlUnauthorizedAccount(address account, bytes32 role);
    error InvalidSignature();
    error ArgumentLengthMismatch();

    /**
     * @dev Modifier to make a function callable only when the contract is not paused.
     */
    modifier whenNotPaused() virtual {
        if (_isPaused()) revert ContractPaused();
        _;
    }

    /**
     * @dev Modifier to check for zero address.
     */
    modifier isNonZeroAddress(address addr) virtual {
        if (addr == address(0)) revert ZeroAddress();
        _;
    }

    /*
     * @dev Returns the name of the token.
     */
    function name() public view virtual returns (string memory) {
        return "PaxosToken USD";
    }

    /*
     * @dev Returns the symbol of the token.
     */
    function symbol() public view virtual returns (string memory) {
        return "PaxosToken";
    }

    /*
     * @dev Returns the decimal count of the token.
     */
    function decimals() public view virtual returns (uint8) {
        return 18;
    }

    /**
     * @dev Set allowance for a given spender, of a given owner.
     * @param owner address The address which owns the funds.
     * @param spender address The address which will spend the funds.
     * @param value uint256 The amount of tokens to increase the allowance by.
     */
    function _approve(address owner, address spender, uint256 value) internal virtual;

    /**
     * @dev Transfer `value` amount `from` => `to`.
     * @param from address The address which you want to send tokens from
     * @param to address The address which you want to send tokens to
     * @param value uint256 the amount of tokens to be transferred
     */
    function _transfer(address from, address to, uint256 value) internal virtual;

    /**
     * @dev Check if contract is paused.
     * @return bool True if the contract is paused, false otherwise.
     */
    function _isPaused() internal view virtual returns (bool);

    /**
     * @dev Internal function to check whether the address is currently frozen by checking
     * the sanctioned list first.
     * @param addr The address to check if frozen.
     * @return A bool representing whether the given address is frozen.
     */
    function _isAddrFrozen(address addr) internal view virtual returns (bool);
}


// --- File: contracts/lib/EIP712Domain.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @title EIP712Domain contract
 * @dev An Abstract contract to provide the domain separator for EIP712 signatures.
 * This contract is inherited by EIP3009 and EIP2612.
 * @custom:security-contact smart-contract-security@paxos.com
 */
abstract contract EIP712Domain {
    // EIP-712 version prefix used in signature verification
    bytes2 public constant EIP712_VERSION_PREFIX = hex"1901";
    
    /**
     * @dev Storage slot for deprecated domain separator (kept for storage compatibility)
     * @dev This storage variable is no longer used as domain separator is always recomputed
     */
    bytes32 private DOMAIN_SEPARATOR_DEPRECATED; // solhint-disable-line var-name-mixedcase

    /**
     * @notice EIP712 Domain Separator
     * @dev Returns domain separator, always recomputed to handle chain forks
     * @return The domain separator for EIP-712 signatures
     */
    function DOMAIN_SEPARATOR() public view virtual returns (bytes32);
}


// --- File: contracts/stablecoins/USDG.sol ---
// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import { PaxosTokenClaimableRewards } from "./../PaxosTokenClaimableRewards.sol";

/**
 * @title USDG Smart contract
 * @dev This contract is a {PaxosTokenClaimableRewards} ERC20 token with auto-compounding yield.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract USDG is PaxosTokenClaimableRewards, UUPSUpgradeable {
    /**
     * @dev Returns the name of the token.
     */
    function name() public view virtual override returns (string memory) {
        return "Global Dollar";
    }

    /**
     * @dev Returns the symbol of the token.
     */
    function symbol() public view virtual override returns (string memory) {
        return "USDG";
    }

    /**
     * @dev Returns the decimal count of the token.
     */
    function decimals() public view virtual override returns (uint8) {
        return 6;
    }

    /**
     * @dev required by the OZ UUPS module to authorize an upgrade 
     * of the contract. Restricted to DEFAULT_ADMIN_ROLE.
     */
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {} // solhint-disable-line no-empty-blocks
}

// --- File: @openzeppelin/contracts-v5/token/ERC1155/utils/ERC1155Holder.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.5.0) (token/ERC1155/utils/ERC1155Holder.sol)

pragma solidity ^0.8.20;

import {IERC165, ERC165} from "../../../utils/introspection/ERC165.sol";
import {IERC1155Receiver} from "../IERC1155Receiver.sol";

/**
 * @dev Simple implementation of `IERC1155Receiver` that will allow a contract to hold ERC-1155 tokens.
 *
 * IMPORTANT: When inheriting this contract, you must include a way to use the received tokens, otherwise they will be
 * stuck.
 *
 * @custom:stateless
 */
abstract contract ERC1155Holder is ERC165, IERC1155Receiver {
    /// @inheritdoc IERC165
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC165, IERC165) returns (bool) {
        return interfaceId == type(IERC1155Receiver).interfaceId || super.supportsInterface(interfaceId);
    }

    function onERC1155Received(
        address,
        address,
        uint256,
        uint256,
        bytes memory
    ) public virtual override returns (bytes4) {
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(
        address,
        address,
        uint256[] memory,
        uint256[] memory,
        bytes memory
    ) public virtual override returns (bytes4) {
        return this.onERC1155BatchReceived.selector;
    }
}


// --- File: contracts/lib/RateLimit.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { DoubleEndedQueue } from "@openzeppelin/contracts/utils/structs/DoubleEndedQueue.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { SafeMath } from "@openzeppelin/contracts/utils/math/SafeMath.sol";
import "hardhat/console.sol";

/**
 * @title RateLimit library
 * @dev Performs rate limiting using an elapsed time algorithm
 * @custom:security-contact smart-contract-security@paxos.com
 */
library RateLimit {
    uint256 constant SKIP_RATE_LIMIT_CHECK = 0;
    struct Storage {
        // Limit configuration
        LimitConfig limitConfig;    // 64 bytes (2 uint256s)
        // Remaining amount for the time period
        uint256 remainingAmount;    // 32 bytes
        //Timestamp of last event
        uint256 lastRefillTime;     // 32 bytes
        // Total: 128 bytes (4 slots of 32 bytes each)
    }
    struct LimitConfig {
        // Max amount for the rate limit
        uint256 limitCapacity;      // 32 bytes
        // Amount to add to limit each second up to the limitCapacity
        uint256 refillPerSecond;    // 32 bytes
        // Total: 64 bytes (2 slots of 32 bytes each)
    }

    error RateLimitExceeded();
    error OldTimestamp(uint256 timestamp, uint256 expected);

    /**
     * @dev Uses an elapsed time algorithm to determine if the new event is allowed or not.
     * High level steps:
     *   1. Calculate elapsed time since last event
     *   2. Calculate amount that can be sent at the current `timestamp`
     *   3. Check if rate limit is exceeded or not and update remaining amount
     *
     * @param timestamp Timestamp of the new event
     * @param amount Amount of the new event
     * @param limitStorage Storage data specific to the rate limit check
     */
    function checkNewEvent(uint256 timestamp, uint256 amount, Storage storage limitStorage) internal {
        //Limit time period of 0 is a special value indicating we should skip rate limit checking
        if (limitStorage.limitConfig.refillPerSecond == SKIP_RATE_LIMIT_CHECK) {
            return;
        }
        limitStorage.remainingAmount = refill(timestamp, limitStorage);
        limitStorage.lastRefillTime = timestamp;
        if (amount > limitStorage.remainingAmount) {
            revert RateLimitExceeded();
        }
        limitStorage.remainingAmount -= amount;
    }

    /**
     * @dev Gets remaining amount that can be sent in the window
     * @param timestamp Timestamp to check remaining amount for
     * @param limitStorage Storage data specific to the rate limit check
     */
    function getRemainingAmount(uint256 timestamp, Storage storage limitStorage) internal view returns (uint256) {
        // Limit time period of 0 is a special value indicating we should skip rate limit checking
        if (limitStorage.limitConfig.refillPerSecond == SKIP_RATE_LIMIT_CHECK) {
            return type(uint256).max;
        }
        return refill(timestamp, limitStorage);
    }

    /**
     * @dev Refills the amount based on the elapsed time from the previous event.
     * `timestamp` cannot be older than the `lastRefillTime`.
     * @param timestamp Timestamp of the new event
     * @param limitStorage Storage data specific to the rate limit check
     */
    function refill(uint256 timestamp, Storage storage limitStorage) private view returns (uint256) {
        if (limitStorage.lastRefillTime > timestamp) {
            revert OldTimestamp(timestamp, limitStorage.lastRefillTime);
        }
        uint256 secondsElapsed = timestamp - limitStorage.lastRefillTime;
        (bool safeMul, uint256 newTokens) = SafeMath.tryMul(secondsElapsed, limitStorage.limitConfig.refillPerSecond);
        (bool safeAdd, uint256 amount) = SafeMath.tryAdd(limitStorage.remainingAmount, newTokens);
        if (!safeMul || !safeAdd) {
            return limitStorage.limitConfig.limitCapacity;
        }
        return Math.min(limitStorage.limitConfig.limitCapacity, amount);
    }
}


// --- File: @openzeppelin/contracts/access/IAccessControl.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts v4.4.1 (access/IAccessControl.sol)

pragma solidity ^0.8.0;

/**
 * @dev External interface of AccessControl declared to support ERC165 detection.
 */
interface IAccessControl {
    /**
     * @dev Emitted when `newAdminRole` is set as ``role``'s admin role, replacing `previousAdminRole`
     *
     * `DEFAULT_ADMIN_ROLE` is the starting admin for all roles, despite
     * {RoleAdminChanged} not being emitted signaling this.
     *
     * _Available since v3.1._
     */
    event RoleAdminChanged(bytes32 indexed role, bytes32 indexed previousAdminRole, bytes32 indexed newAdminRole);

    /**
     * @dev Emitted when `account` is granted `role`.
     *
     * `sender` is the account that originated the contract call, an admin role
     * bearer except when using {AccessControl-_setupRole}.
     */
    event RoleGranted(bytes32 indexed role, address indexed account, address indexed sender);

    /**
     * @dev Emitted when `account` is revoked `role`.
     *
     * `sender` is the account that originated the contract call:
     *   - if using `revokeRole`, it is the admin role bearer
     *   - if using `renounceRole`, it is the role bearer (i.e. `account`)
     */
    event RoleRevoked(bytes32 indexed role, address indexed account, address indexed sender);

    /**
     * @dev Returns `true` if `account` has been granted `role`.
     */
    function hasRole(bytes32 role, address account) external view returns (bool);

    /**
     * @dev Returns the admin role that controls `role`. See {grantRole} and
     * {revokeRole}.
     *
     * To change a role's admin, use {AccessControl-_setRoleAdmin}.
     */
    function getRoleAdmin(bytes32 role) external view returns (bytes32);

    /**
     * @dev Grants `role` to `account`.
     *
     * If `account` had not been already granted `role`, emits a {RoleGranted}
     * event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     */
    function grantRole(bytes32 role, address account) external;

    /**
     * @dev Revokes `role` from `account`.
     *
     * If `account` had been granted `role`, emits a {RoleRevoked} event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     */
    function revokeRole(bytes32 role, address account) external;

    /**
     * @dev Revokes `role` from the calling account.
     *
     * Roles are often managed via {grantRole} and {revokeRole}: this function's
     * purpose is to provide a mechanism for accounts to lose their privileges
     * if they are compromised (such as when a trusted device is misplaced).
     *
     * If the calling account had been granted `role`, emits a {RoleRevoked}
     * event.
     *
     * Requirements:
     *
     * - the caller must be `account`.
     */
    function renounceRole(bytes32 role, address account) external;
}


// --- File: @openzeppelin/contracts-upgradeable/utils/introspection/ERC165Upgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts v4.4.1 (utils/introspection/ERC165.sol)

pragma solidity ^0.8.0;

import "./IERC165Upgradeable.sol";
import {Initializable} from "../../proxy/utils/Initializable.sol";

/**
 * @dev Implementation of the {IERC165} interface.
 *
 * Contracts that want to implement ERC165 should inherit from this contract and override {supportsInterface} to check
 * for the additional interface id that will be supported. For example:
 *
 * ```solidity
 * function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
 *     return interfaceId == type(MyInterface).interfaceId || super.supportsInterface(interfaceId);
 * }
 * ```
 *
 * Alternatively, {ERC165Storage} provides an easier to use but more expensive implementation.
 */
abstract contract ERC165Upgradeable is Initializable, IERC165Upgradeable {
    function __ERC165_init() internal onlyInitializing {
    }

    function __ERC165_init_unchained() internal onlyInitializing {
    }
    /**
     * @dev See {IERC165-supportsInterface}.
     */
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IERC165Upgradeable).interfaceId;
    }

    /**
     * @dev This empty reserved space is put in place to allow future versions to add new
     * variables without shifting down storage in the inheritance chain.
     * See https://docs.openzeppelin.com/contracts/4.x/upgradeable#storage_gaps
     */
    uint256[50] private __gap;
}


// --- File: @openzeppelin/contracts-upgradeable/proxy/ERC1967/ERC1967UpgradeUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (proxy/ERC1967/ERC1967Upgrade.sol)

pragma solidity ^0.8.2;

import "../beacon/IBeaconUpgradeable.sol";
import "../../interfaces/IERC1967Upgradeable.sol";
import "../../interfaces/draft-IERC1822Upgradeable.sol";
import "../../utils/AddressUpgradeable.sol";
import "../../utils/StorageSlotUpgradeable.sol";
import {Initializable} from "../utils/Initializable.sol";

/**
 * @dev This abstract contract provides getters and event emitting update functions for
 * https://eips.ethereum.org/EIPS/eip-1967[EIP1967] slots.
 *
 * _Available since v4.1._
 */
abstract contract ERC1967UpgradeUpgradeable is Initializable, IERC1967Upgradeable {
    // This is the keccak-256 hash of "eip1967.proxy.rollback" subtracted by 1
    bytes32 private constant _ROLLBACK_SLOT = 0x4910fdfa16fed3260ed0e7147f7cc6da11a60208b5b9406d12a635614ffd9143;

    /**
     * @dev Storage slot with the address of the current implementation.
     * This is the keccak-256 hash of "eip1967.proxy.implementation" subtracted by 1, and is
     * validated in the constructor.
     */
    bytes32 internal constant _IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    function __ERC1967Upgrade_init() internal onlyInitializing {
    }

    function __ERC1967Upgrade_init_unchained() internal onlyInitializing {
    }
    /**
     * @dev Returns the current implementation address.
     */
    function _getImplementation() internal view returns (address) {
        return StorageSlotUpgradeable.getAddressSlot(_IMPLEMENTATION_SLOT).value;
    }

    /**
     * @dev Stores a new address in the EIP1967 implementation slot.
     */
    function _setImplementation(address newImplementation) private {
        require(AddressUpgradeable.isContract(newImplementation), "ERC1967: new implementation is not a contract");
        StorageSlotUpgradeable.getAddressSlot(_IMPLEMENTATION_SLOT).value = newImplementation;
    }

    /**
     * @dev Perform implementation upgrade
     *
     * Emits an {Upgraded} event.
     */
    function _upgradeTo(address newImplementation) internal {
        _setImplementation(newImplementation);
        emit Upgraded(newImplementation);
    }

    /**
     * @dev Perform implementation upgrade with additional setup call.
     *
     * Emits an {Upgraded} event.
     */
    function _upgradeToAndCall(address newImplementation, bytes memory data, bool forceCall) internal {
        _upgradeTo(newImplementation);
        if (data.length > 0 || forceCall) {
            AddressUpgradeable.functionDelegateCall(newImplementation, data);
        }
    }

    /**
     * @dev Perform implementation upgrade with security checks for UUPS proxies, and additional setup call.
     *
     * Emits an {Upgraded} event.
     */
    function _upgradeToAndCallUUPS(address newImplementation, bytes memory data, bool forceCall) internal {
        // Upgrades from old implementations will perform a rollback test. This test requires the new
        // implementation to upgrade back to the old, non-ERC1822 compliant, implementation. Removing
        // this special case will break upgrade paths from old UUPS implementation to new ones.
        if (StorageSlotUpgradeable.getBooleanSlot(_ROLLBACK_SLOT).value) {
            _setImplementation(newImplementation);
        } else {
            try IERC1822ProxiableUpgradeable(newImplementation).proxiableUUID() returns (bytes32 slot) {
                require(slot == _IMPLEMENTATION_SLOT, "ERC1967Upgrade: unsupported proxiableUUID");
            } catch {
                revert("ERC1967Upgrade: new implementation is not UUPS");
            }
            _upgradeToAndCall(newImplementation, data, forceCall);
        }
    }

    /**
     * @dev Storage slot with the admin of the contract.
     * This is the keccak-256 hash of "eip1967.proxy.admin" subtracted by 1, and is
     * validated in the constructor.
     */
    bytes32 internal constant _ADMIN_SLOT = 0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    /**
     * @dev Returns the current admin.
     */
    function _getAdmin() internal view returns (address) {
        return StorageSlotUpgradeable.getAddressSlot(_ADMIN_SLOT).value;
    }

    /**
     * @dev Stores a new address in the EIP1967 admin slot.
     */
    function _setAdmin(address newAdmin) private {
        require(newAdmin != address(0), "ERC1967: new admin is the zero address");
        StorageSlotUpgradeable.getAddressSlot(_ADMIN_SLOT).value = newAdmin;
    }

    /**
     * @dev Changes the admin of the proxy.
     *
     * Emits an {AdminChanged} event.
     */
    function _changeAdmin(address newAdmin) internal {
        emit AdminChanged(_getAdmin(), newAdmin);
        _setAdmin(newAdmin);
    }

    /**
     * @dev The storage slot of the UpgradeableBeacon contract which defines the implementation for this proxy.
     * This is bytes32(uint256(keccak256('eip1967.proxy.beacon')) - 1)) and is validated in the constructor.
     */
    bytes32 internal constant _BEACON_SLOT = 0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50;

    /**
     * @dev Returns the current beacon.
     */
    function _getBeacon() internal view returns (address) {
        return StorageSlotUpgradeable.getAddressSlot(_BEACON_SLOT).value;
    }

    /**
     * @dev Stores a new beacon in the EIP1967 beacon slot.
     */
    function _setBeacon(address newBeacon) private {
        require(AddressUpgradeable.isContract(newBeacon), "ERC1967: new beacon is not a contract");
        require(
            AddressUpgradeable.isContract(IBeaconUpgradeable(newBeacon).implementation()),
            "ERC1967: beacon implementation is not a contract"
        );
        StorageSlotUpgradeable.getAddressSlot(_BEACON_SLOT).value = newBeacon;
    }

    /**
     * @dev Perform beacon upgrade with additional setup call. Note: This upgrades the address of the beacon, it does
     * not upgrade the implementation contained in the beacon (see {UpgradeableBeacon-_setImplementation} for that).
     *
     * Emits a {BeaconUpgraded} event.
     */
    function _upgradeBeaconToAndCall(address newBeacon, bytes memory data, bool forceCall) internal {
        _setBeacon(newBeacon);
        emit BeaconUpgraded(newBeacon);
        if (data.length > 0 || forceCall) {
            AddressUpgradeable.functionDelegateCall(IBeaconUpgradeable(newBeacon).implementation(), data);
        }
    }

    /**
     * @dev This empty reserved space is put in place to allow future versions to add new
     * variables without shifting down storage in the inheritance chain.
     * See https://docs.openzeppelin.com/contracts/4.x/upgradeable#storage_gaps
     */
    uint256[50] private __gap;
}


// --- File: hardhat/console.sol ---
// SPDX-License-Identifier: MIT
pragma solidity >=0.4.22 <0.9.0;

library console {
    address constant CONSOLE_ADDRESS =
        0x000000000000000000636F6e736F6c652e6c6f67;

    function _sendLogPayloadImplementation(bytes memory payload) internal view {
        address consoleAddress = CONSOLE_ADDRESS;
        /// @solidity memory-safe-assembly
        assembly {
            pop(
                staticcall(
                    gas(),
                    consoleAddress,
                    add(payload, 32),
                    mload(payload),
                    0,
                    0
                )
            )
        }
    }

    function _castToPure(
      function(bytes memory) internal view fnIn
    ) internal pure returns (function(bytes memory) pure fnOut) {
        assembly {
            fnOut := fnIn
        }
    }

    function _sendLogPayload(bytes memory payload) internal pure {
        _castToPure(_sendLogPayloadImplementation)(payload);
    }

    function log() internal pure {
        _sendLogPayload(abi.encodeWithSignature("log()"));
    }

    function logInt(int256 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(int256)", p0));
    }

    function logUint(uint256 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256)", p0));
    }

    function logString(string memory p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string)", p0));
    }

    function logBool(bool p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool)", p0));
    }

    function logAddress(address p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address)", p0));
    }

    function logBytes(bytes memory p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes)", p0));
    }

    function logBytes1(bytes1 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes1)", p0));
    }

    function logBytes2(bytes2 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes2)", p0));
    }

    function logBytes3(bytes3 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes3)", p0));
    }

    function logBytes4(bytes4 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes4)", p0));
    }

    function logBytes5(bytes5 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes5)", p0));
    }

    function logBytes6(bytes6 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes6)", p0));
    }

    function logBytes7(bytes7 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes7)", p0));
    }

    function logBytes8(bytes8 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes8)", p0));
    }

    function logBytes9(bytes9 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes9)", p0));
    }

    function logBytes10(bytes10 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes10)", p0));
    }

    function logBytes11(bytes11 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes11)", p0));
    }

    function logBytes12(bytes12 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes12)", p0));
    }

    function logBytes13(bytes13 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes13)", p0));
    }

    function logBytes14(bytes14 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes14)", p0));
    }

    function logBytes15(bytes15 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes15)", p0));
    }

    function logBytes16(bytes16 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes16)", p0));
    }

    function logBytes17(bytes17 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes17)", p0));
    }

    function logBytes18(bytes18 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes18)", p0));
    }

    function logBytes19(bytes19 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes19)", p0));
    }

    function logBytes20(bytes20 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes20)", p0));
    }

    function logBytes21(bytes21 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes21)", p0));
    }

    function logBytes22(bytes22 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes22)", p0));
    }

    function logBytes23(bytes23 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes23)", p0));
    }

    function logBytes24(bytes24 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes24)", p0));
    }

    function logBytes25(bytes25 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes25)", p0));
    }

    function logBytes26(bytes26 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes26)", p0));
    }

    function logBytes27(bytes27 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes27)", p0));
    }

    function logBytes28(bytes28 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes28)", p0));
    }

    function logBytes29(bytes29 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes29)", p0));
    }

    function logBytes30(bytes30 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes30)", p0));
    }

    function logBytes31(bytes31 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes31)", p0));
    }

    function logBytes32(bytes32 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bytes32)", p0));
    }

    function log(uint256 p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256)", p0));
    }

    function log(string memory p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string)", p0));
    }

    function log(bool p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool)", p0));
    }

    function log(address p0) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address)", p0));
    }

    function log(uint256 p0, uint256 p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256)", p0, p1));
    }

    function log(uint256 p0, string memory p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string)", p0, p1));
    }

    function log(uint256 p0, bool p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool)", p0, p1));
    }

    function log(uint256 p0, address p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address)", p0, p1));
    }

    function log(string memory p0, uint256 p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256)", p0, p1));
    }

    function log(string memory p0, string memory p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string)", p0, p1));
    }

    function log(string memory p0, bool p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool)", p0, p1));
    }

    function log(string memory p0, address p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address)", p0, p1));
    }

    function log(bool p0, uint256 p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256)", p0, p1));
    }

    function log(bool p0, string memory p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string)", p0, p1));
    }

    function log(bool p0, bool p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool)", p0, p1));
    }

    function log(bool p0, address p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address)", p0, p1));
    }

    function log(address p0, uint256 p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256)", p0, p1));
    }

    function log(address p0, string memory p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string)", p0, p1));
    }

    function log(address p0, bool p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool)", p0, p1));
    }

    function log(address p0, address p1) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address)", p0, p1));
    }

    function log(uint256 p0, uint256 p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,uint256)", p0, p1, p2));
    }

    function log(uint256 p0, uint256 p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,string)", p0, p1, p2));
    }

    function log(uint256 p0, uint256 p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,bool)", p0, p1, p2));
    }

    function log(uint256 p0, uint256 p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,address)", p0, p1, p2));
    }

    function log(uint256 p0, string memory p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,uint256)", p0, p1, p2));
    }

    function log(uint256 p0, string memory p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,string)", p0, p1, p2));
    }

    function log(uint256 p0, string memory p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,bool)", p0, p1, p2));
    }

    function log(uint256 p0, string memory p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,address)", p0, p1, p2));
    }

    function log(uint256 p0, bool p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,uint256)", p0, p1, p2));
    }

    function log(uint256 p0, bool p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,string)", p0, p1, p2));
    }

    function log(uint256 p0, bool p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,bool)", p0, p1, p2));
    }

    function log(uint256 p0, bool p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,address)", p0, p1, p2));
    }

    function log(uint256 p0, address p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,uint256)", p0, p1, p2));
    }

    function log(uint256 p0, address p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,string)", p0, p1, p2));
    }

    function log(uint256 p0, address p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,bool)", p0, p1, p2));
    }

    function log(uint256 p0, address p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,address)", p0, p1, p2));
    }

    function log(string memory p0, uint256 p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,uint256)", p0, p1, p2));
    }

    function log(string memory p0, uint256 p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,string)", p0, p1, p2));
    }

    function log(string memory p0, uint256 p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,bool)", p0, p1, p2));
    }

    function log(string memory p0, uint256 p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,address)", p0, p1, p2));
    }

    function log(string memory p0, string memory p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,uint256)", p0, p1, p2));
    }

    function log(string memory p0, string memory p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,string)", p0, p1, p2));
    }

    function log(string memory p0, string memory p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,bool)", p0, p1, p2));
    }

    function log(string memory p0, string memory p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,address)", p0, p1, p2));
    }

    function log(string memory p0, bool p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,uint256)", p0, p1, p2));
    }

    function log(string memory p0, bool p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,string)", p0, p1, p2));
    }

    function log(string memory p0, bool p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,bool)", p0, p1, p2));
    }

    function log(string memory p0, bool p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,address)", p0, p1, p2));
    }

    function log(string memory p0, address p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,uint256)", p0, p1, p2));
    }

    function log(string memory p0, address p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,string)", p0, p1, p2));
    }

    function log(string memory p0, address p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,bool)", p0, p1, p2));
    }

    function log(string memory p0, address p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,address)", p0, p1, p2));
    }

    function log(bool p0, uint256 p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,uint256)", p0, p1, p2));
    }

    function log(bool p0, uint256 p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,string)", p0, p1, p2));
    }

    function log(bool p0, uint256 p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,bool)", p0, p1, p2));
    }

    function log(bool p0, uint256 p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,address)", p0, p1, p2));
    }

    function log(bool p0, string memory p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,uint256)", p0, p1, p2));
    }

    function log(bool p0, string memory p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,string)", p0, p1, p2));
    }

    function log(bool p0, string memory p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,bool)", p0, p1, p2));
    }

    function log(bool p0, string memory p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,address)", p0, p1, p2));
    }

    function log(bool p0, bool p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,uint256)", p0, p1, p2));
    }

    function log(bool p0, bool p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,string)", p0, p1, p2));
    }

    function log(bool p0, bool p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,bool)", p0, p1, p2));
    }

    function log(bool p0, bool p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,address)", p0, p1, p2));
    }

    function log(bool p0, address p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,uint256)", p0, p1, p2));
    }

    function log(bool p0, address p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,string)", p0, p1, p2));
    }

    function log(bool p0, address p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,bool)", p0, p1, p2));
    }

    function log(bool p0, address p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,address)", p0, p1, p2));
    }

    function log(address p0, uint256 p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,uint256)", p0, p1, p2));
    }

    function log(address p0, uint256 p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,string)", p0, p1, p2));
    }

    function log(address p0, uint256 p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,bool)", p0, p1, p2));
    }

    function log(address p0, uint256 p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,address)", p0, p1, p2));
    }

    function log(address p0, string memory p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,uint256)", p0, p1, p2));
    }

    function log(address p0, string memory p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,string)", p0, p1, p2));
    }

    function log(address p0, string memory p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,bool)", p0, p1, p2));
    }

    function log(address p0, string memory p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,address)", p0, p1, p2));
    }

    function log(address p0, bool p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,uint256)", p0, p1, p2));
    }

    function log(address p0, bool p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,string)", p0, p1, p2));
    }

    function log(address p0, bool p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,bool)", p0, p1, p2));
    }

    function log(address p0, bool p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,address)", p0, p1, p2));
    }

    function log(address p0, address p1, uint256 p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,uint256)", p0, p1, p2));
    }

    function log(address p0, address p1, string memory p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,string)", p0, p1, p2));
    }

    function log(address p0, address p1, bool p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,bool)", p0, p1, p2));
    }

    function log(address p0, address p1, address p2) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,address)", p0, p1, p2));
    }

    function log(uint256 p0, uint256 p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,uint256,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,uint256,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,uint256,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,string,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,string,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,string,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,string,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,bool,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,bool,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,bool,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,bool,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,address,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,address,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,address,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, uint256 p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,uint256,address,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,uint256,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,uint256,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,uint256,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,string,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,string,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,string,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,string,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,bool,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,bool,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,bool,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,bool,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,address,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,address,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,address,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, string memory p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,string,address,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,uint256,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,uint256,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,uint256,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,string,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,string,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,string,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,string,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,bool,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,bool,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,bool,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,bool,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,address,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,address,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,address,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, bool p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,bool,address,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,uint256,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,uint256,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,uint256,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,string,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,string,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,string,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,string,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,bool,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,bool,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,bool,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,bool,address)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,address,uint256)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,address,string)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,address,bool)", p0, p1, p2, p3));
    }

    function log(uint256 p0, address p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(uint256,address,address,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,uint256,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,uint256,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,uint256,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,string,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,string,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,string,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,string,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,bool,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,bool,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,bool,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,bool,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,address,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,address,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,address,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, uint256 p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,uint256,address,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,uint256,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,uint256,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,uint256,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,string,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,string,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,string,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,string,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,bool,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,bool,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,bool,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,bool,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,address,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,address,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,address,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, string memory p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,string,address,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,uint256,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,uint256,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,uint256,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,string,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,string,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,string,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,string,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,bool,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,bool,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,bool,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,bool,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,address,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,address,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,address,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, bool p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,bool,address,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,uint256,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,uint256,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,uint256,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,string,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,string,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,string,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,string,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,bool,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,bool,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,bool,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,bool,address)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,address,uint256)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,address,string)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,address,bool)", p0, p1, p2, p3));
    }

    function log(string memory p0, address p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(string,address,address,address)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,uint256,string)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,uint256,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,uint256,address)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,string,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,string,string)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,string,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,string,address)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,bool,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,bool,string)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,bool,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,bool,address)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,address,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,address,string)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,address,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, uint256 p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,uint256,address,address)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,uint256,string)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,uint256,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,uint256,address)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,string,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,string,string)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,string,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,string,address)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,bool,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,bool,string)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,bool,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,bool,address)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,address,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,address,string)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,address,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, string memory p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,string,address,address)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,uint256,string)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,uint256,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,uint256,address)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,string,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,string,string)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,string,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,string,address)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,bool,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,bool,string)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,bool,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,bool,address)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,address,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,address,string)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,address,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, bool p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,bool,address,address)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,uint256,string)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,uint256,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,uint256,address)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,string,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,string,string)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,string,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,string,address)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,bool,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,bool,string)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,bool,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,bool,address)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,address,uint256)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,address,string)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,address,bool)", p0, p1, p2, p3));
    }

    function log(bool p0, address p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(bool,address,address,address)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,uint256,string)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,uint256,bool)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,uint256,address)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,string,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,string,string)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,string,bool)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,string,address)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,bool,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,bool,string)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,bool,bool)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,bool,address)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,address,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,address,string)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,address,bool)", p0, p1, p2, p3));
    }

    function log(address p0, uint256 p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,uint256,address,address)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,uint256,string)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,uint256,bool)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,uint256,address)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,string,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,string,string)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,string,bool)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,string,address)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,bool,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,bool,string)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,bool,bool)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,bool,address)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,address,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,address,string)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,address,bool)", p0, p1, p2, p3));
    }

    function log(address p0, string memory p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,string,address,address)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,uint256,string)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,uint256,bool)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,uint256,address)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,string,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,string,string)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,string,bool)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,string,address)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,bool,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,bool,string)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,bool,bool)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,bool,address)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,address,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,address,string)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,address,bool)", p0, p1, p2, p3));
    }

    function log(address p0, bool p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,bool,address,address)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, uint256 p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,uint256,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, uint256 p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,uint256,string)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, uint256 p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,uint256,bool)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, uint256 p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,uint256,address)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, string memory p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,string,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, string memory p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,string,string)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, string memory p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,string,bool)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, string memory p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,string,address)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, bool p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,bool,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, bool p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,bool,string)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, bool p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,bool,bool)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, bool p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,bool,address)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, address p2, uint256 p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,address,uint256)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, address p2, string memory p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,address,string)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, address p2, bool p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,address,bool)", p0, p1, p2, p3));
    }

    function log(address p0, address p1, address p2, address p3) internal pure {
        _sendLogPayload(abi.encodeWithSignature("log(address,address,address,address)", p0, p1, p2, p3));
    }
}


// --- File: @openzeppelin/contracts-upgradeable/interfaces/IERC5313Upgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (interfaces/IERC5313.sol)

pragma solidity ^0.8.0;

/**
 * @dev Interface for the Light Contract Ownership Standard.
 *
 * A standardized minimal interface required to identify an account that controls a contract
 *
 * _Available since v4.9._
 */
interface IERC5313Upgradeable {
    /**
     * @dev Gets the address of the owner.
     */
    function owner() external view returns (address);
}


// --- File: contracts/test/SharesLibTest.sol ---
// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { SharesLib } from "../lib/SharesLib.sol";

/**
 * @title SharesLibTest
 * @dev Test contract to measure gas costs of SharesLib functions in isolation
 * @notice Function names use `exposed_` prefix instead of `test` to avoid Foundry fuzz interpretation
 */
contract SharesLibTest {
    /**
     * @dev Test wrapper for updateSharesWithRewardPreservation
     */
    function exposed_updateSharesWithRewardPreservation(
        uint256 oldBalance,
        uint256 newBalance,
        uint256 currentShares,
        uint256 currentMultiplier
    ) external pure returns (uint256) {
        return SharesLib.updateSharesWithRewardPreservation(
            oldBalance,
            newBalance,
            currentShares,
            currentMultiplier
        );
    }

    /**
     * @dev Test wrapper for calcShares
     */
    function exposed_calcShares(uint256 balance, uint256 multiplier) external pure returns (uint256) {
        return SharesLib.calcShares(balance, multiplier);
    }

    /**
     * @dev Test wrapper for calcBalance
     */
    function exposed_calcBalance(uint256 shares, uint256 multiplier) external pure returns (uint256) {
        return SharesLib.calcBalance(shares, multiplier);
    }

    /**
     * @dev Test wrapper for calcRewards
     */
    function exposed_calcRewards(uint256 shares, uint256 multiplier, uint256 balance) external pure returns (uint256) {
        return SharesLib.calcRewards(shares, multiplier, balance);
    }

    /**
     * @dev Test wrapper for getCurrentPeriodNum
     * Uses uint256 for referenceTime and maturityPeriod to allow testing overflow cases
     */
    function exposed_getCurrentPeriodNum(
        uint40 referenceTime,
        uint32 maturityPeriod,
        uint256 currentTime
    ) external pure returns (uint32) {
        return SharesLib.getCurrentPeriodNum(referenceTime, maturityPeriod, currentTime);
    }
}


// --- File: contracts/facets/MultiplierMgmtFacet.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ClaimableRewardsBase } from "../ClaimableRewardsBase.sol";
import { MultiplierGrowthLib } from "../lib/MultiplierGrowthLib.sol";
import { SharesLib } from "../lib/SharesLib.sol";
import { StorageLib } from "../lib/StorageLib.sol";
import { Roles } from "../lib/Roles.sol";

/**
 * @title MultiplierMgmtFacet
 * @notice Diamond facet for multiplier management functionality
 * @dev Handles multiplier configuration, rate management, and multiplier-specific views
 *
 * @dev STORAGE: All storage variables inherited from ClaimableRewardsStorageV3 for shared access.
 *      Storage is shared with main contract through ClaimableRewardsStorageV3 inheritance.
 *
 * Functions:
 * - Multiplier management (8 functions)
 * - Multiplier-specific view functions (12 functions)
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract MultiplierMgmtFacet is ClaimableRewardsBase {
    // NOTE: Events inherited from ClaimableRewardsEvents
    // NOTE: Shared errors are inherited via ClaimableRewardsBase:
    //       - From ClaimableRewardsErrors: MultiplierIndexNotFound
    //       - From ClaimableRewardsBase: AddressFrozen

    // Facet-specific errors
    error MultiplierCannotBeZero();
    error InvalidRebaseRate(uint256 rate);
    error InsufficientRewardFunding(uint256 required, uint256 available);
    error ArrayLengthMismatch();
    error EmptyArrays();
    error ScheduleTimeInPast();
    error InvalidReferenceTime();
    error MultiplierInUse(uint32 multiplierId, uint32 payoutGroupCount);
    error MultiplierHasBalance(uint256 balance, uint256 shares);

    // Custom errors for access control
    error UnauthorizedMultAdminRole();
    error UnauthorizedMultRateRole();

    // Modifiers
    modifier onlyMultAdminRole() {
        if (!hasRole(Roles.MULT_ADMIN_ROLE, msg.sender)) revert UnauthorizedMultAdminRole();
        _;
    }

    modifier onlyMultRateRole() {
        if (!hasRole(Roles.MULT_RATE_ROLE, msg.sender)) revert UnauthorizedMultRateRole();
        _;
    }

    // ============ MULTIPLIER MANAGEMENT FUNCTIONS ============

    /**
     * @notice Create a new multiplier configuration
     * @dev Auto-assigns multiplier ID. Initializes with multiplier=1.0 (12 decimals) and provided APR rate (10 decimals).
     * @dev Claim source must be set separately via setClaimSource() or during initialization
     * @dev Requires rate bounds to be configured via setRateBoundsByAPR() first
     * @param apr The APR rate at 10 decimals
     * @return id The newly created multiplier ID
     */
    function createMultiplier(
        uint256 apr
    ) external onlyMultAdminRole returns (uint32 id) {
        // Validate APR against configured bounds (reverts if bounds not configured)
        _validateAPRBounds(apr);
        // Auto-assign next sequential ID (starts at 1, IDs never reused)
        id = nextMultiplierId;
        nextMultiplierId++;

        // Initialize with multiplier = 1.0 (12 decimals)
        uint256 multiplier12 = 1e12;  // 1.0 at 12 decimals

        // Add new multiplier configuration with linked list (rate already at 10 decimals - APR)
        multipliers[id] = MultiplierData({
            beforeRate: StorageLib.toUint40APR(0),  // No previous rate (just created)
            afterRate: StorageLib.toUint40APR(apr),  // Initial rate (already at 10 decimals - APR)
            switchTime: StorageLib.toUint40Timestamp(block.timestamp + 1),  // Rate becomes active next block (avoids same-block issues)
            switchTimeMultiplier: StorageLib.toUint48Multiplier(multiplier12),
            nextActiveId: firstActiveId  // Link to current head of list (0 if empty)
        });

        // Update linked list head and count
        firstActiveId = uint16(id);  // New multiplier becomes head
        activeMultiplierCount++;

        emit MultiplierCreated(id, apr, block.timestamp);
    }

    /**
     * @notice Delete a multiplier (remove from active list)
     * @dev Restricted to MULT_ADMIN_ROLE. Requires multiplier to have zero balance and shares.
     * @dev Removes multiplier from linked list by updating previous node's nextActiveId
     * @param multiplierId The multiplier ID to delete
     */
    function deleteMultiplier(uint32 multiplierId) external onlyMultAdminRole {
        if (!_multiplierExists(multiplierId)) revert MultiplierIndexNotFound(multiplierId);

        // CRITICAL SAFETY CHECK: Ensure no active payout groups reference this multiplier (O(1) check)
        // This prevents orphaning payout groups and breaking reward calculations
        uint256 payoutGroupCount = multiplierPayoutGroupCount[multiplierId];
        if (payoutGroupCount > 0) {
            revert MultiplierInUse(multiplierId, uint32(payoutGroupCount));
        }

        // Remove from linked list by finding and updating previous node
        if (firstActiveId == multiplierId) {
            // Deleting head - update firstActiveId to next
            firstActiveId = multipliers[multiplierId].nextActiveId;
        } else {
            // Find previous node in list
            uint16 prevId = firstActiveId;
            bool found = false;
            for (uint16 id = firstActiveId; id != 0; id = multipliers[id].nextActiveId) {
                if (multipliers[id].nextActiveId == multiplierId) {
                    prevId = id;
                    found = true;
                    break;
                }
            }
            if (!found) revert MultiplierIndexNotFound(multiplierId); // Should never happen if _multiplierExists passed

            // Update previous node to skip over deleted node
            multipliers[prevId].nextActiveId = multipliers[multiplierId].nextActiveId;
        }

        // Mark as deleted by zeroing switchTimeMultiplier (makes _multiplierExists return false)
        delete multipliers[multiplierId];

        // Decrement active count
        activeMultiplierCount--;

        emit MultiplierDeleted(multiplierId);
    }

    /**
     * @notice Set the global maturity period with automatic catchup
     * @dev Catches up all multipliers before changing the period
     * @param period The period in seconds (must be > 0)
     */
    function setMaturityPeriod(uint32 period) external onlyMultAdminRole {
        if (period == 0) revert InvalidRebaseRate(0);

        // First, catch up all multipliers with the current period
        // In shares model, no need to checkpoint rewards - they're implicit in shares
        uint256 currentPeriod = globalTransferSettings.maturityPeriod;
        if (currentPeriod > 0 && activeMultiplierCount > 0) {
            // Perform catchup before changing period
            for (uint16 id = firstActiveId; id != 0; id = multipliers[id].nextActiveId) {
                uint256 activeMultiplier12 = getActiveMultiplier(id); // Already at 12 decimals

                MultiplierData storage multData = multipliers[id];

                // Check if there's a future scheduled rate that we need to preserve
                if (multData.switchTime > block.timestamp && multData.afterRate > 0) {
                    // Future scheduled rate - preserve it and recalculate with new period
                    // Keep switchTime unchanged (absolute timestamp remains valid)
                    // Recalculate switchTimeMultiplier: project from current multiplier to switchTime using new period
                    uint256 newSwitchTimeMultiplier = MultiplierGrowthLib.projectMultiplier(
                        activeMultiplier12,
                        uint256(multData.beforeRate),
                        block.timestamp,
                        uint256(multData.switchTime),
                        period, // Use NEW period for projection
                        globalTransferSettings.referenceTime
                    );

                    multData.switchTimeMultiplier = StorageLib.toUint48Multiplier(newSwitchTimeMultiplier);
                    // Keep afterRate unchanged (preserve scheduled rate)
                    // switchTime remains unchanged (preserve exact activation timestamp)
                } else {
                    // No future scheduled rate - commit any activated rate and reset to current time
                    _commitActivatedRate(multData);

                    multData.switchTimeMultiplier = StorageLib.toUint48Multiplier(activeMultiplier12);
                    multData.switchTime = StorageLib.toUint40Timestamp(block.timestamp);
                    multData.afterRate = StorageLib.toUint40APR(0); // Clear any activated/old scheduled rate
                }
            }
        }

        // Update global maturity period
        globalTransferSettings.maturityPeriod = StorageLib.toUint32RewardPeriod(period);

        emit MaturityPeriodSet(0, period); // Use index 0 for global setting
    }

    /**
     * @notice Set the reference time for period calculation (realigns period boundaries)
     * @dev Catches up all multipliers and adjusts referencePeriodNum to preserve current period
     * @dev This allows aligning periods to specific times (e.g., midnight UTC) without changing current period
     * @param newReferenceTime The new reference timestamp (must be <= current time)
     */
    function setReferenceTime(uint40 newReferenceTime) external onlyMultAdminRole {
        if (newReferenceTime > block.timestamp) revert InvalidReferenceTime();

        // Catch up all multipliers to current values before changing reference
        if (globalTransferSettings.maturityPeriod > 0 && activeMultiplierCount > 0) {
            for (uint16 id = firstActiveId; id != 0; id = multipliers[id].nextActiveId) {
                uint256 activeMultiplier12 = getActiveMultiplier(id);
                MultiplierData storage multData = multipliers[id];

                // Check if there's a future scheduled rate that we need to preserve
                if (multData.switchTime > block.timestamp && multData.afterRate > 0) {
                    // Future scheduled rate - preserve it and recalculate with new reference time
                    // Keep switchTime unchanged (absolute timestamp remains valid)
                    // Recalculate switchTimeMultiplier: project from current multiplier to switchTime using new reference
                    uint256 newSwitchTimeMultiplier = MultiplierGrowthLib.projectMultiplier(
                        activeMultiplier12,
                        uint256(multData.beforeRate),
                        block.timestamp,
                        uint256(multData.switchTime),
                        globalTransferSettings.maturityPeriod,
                        newReferenceTime // Use NEW reference time for projection
                    );

                    multData.switchTimeMultiplier = StorageLib.toUint48Multiplier(newSwitchTimeMultiplier);
                    // Keep afterRate and switchTime unchanged (preserve scheduled rate)
                } else {
                    // No future scheduled rate - commit any activated rate and reset to current time
                    _commitActivatedRate(multData);

                    multData.switchTimeMultiplier = StorageLib.toUint48Multiplier(activeMultiplier12);
                    multData.switchTime = StorageLib.toUint40Timestamp(block.timestamp);
                    multData.afterRate = StorageLib.toUint40APR(0); // Clear any activated/old scheduled rate
                }
            }
        }

        // Store old value for event
        uint40 oldReferenceTime = globalTransferSettings.referenceTime;

        // Update reference time (referencePeriodNum removed)
        globalTransferSettings.referenceTime = newReferenceTime;

        emit ReferenceTimeUpdated(oldReferenceTime, newReferenceTime);
    }

    /**
     * @notice Set the global claim source address
     * @param claimSource The claim source address
     */
    function setClaimSource(address claimSource) external onlyMultAdminRole {
        _validateClaimSource(claimSource);

        address oldClaimSource = adminConfig.claimSource;
        adminConfig.claimSource = claimSource;
        emit ClaimSourceSet(oldClaimSource, claimSource);
    }



    // ============ VIEW FUNCTIONS ============

    /**
     * @notice Get all active multiplier IDs
     * @dev Traverses the linked list of active multipliers
     * @return Array of active multiplier IDs
     */
    function getAllActiveMultipliers() external view returns (uint32[] memory) {
        // Allocate array based on activeMultiplierCount
        uint32[] memory multiplierIds = new uint32[](activeMultiplierCount);

        // Traverse linked list to populate array
        uint256 index = 0;
        for (uint16 id = firstActiveId; id != 0; id = multipliers[id].nextActiveId) {
            multiplierIds[index] = id;
            index++;
        }

        return multiplierIds;
    }

    /**
     * @notice Get the current active multiplier for a given ID
     * @dev This function now handles scheduled rate changes automatically
     * @param multiplierId The multiplier ID
     * @return The current multiplier value (12 decimals)
     */
    function getActiveMultiplier(uint32 multiplierId) public view returns (uint256) {
        // Delegate to internal implementation which handles scheduled rate changes
        return _getActiveMultiplier(multiplierId);
    }


    /**
     * @notice Get maturity period
     * @return Maturity period in seconds
     */
    function getMaturityPeriod() external view returns (uint32) {
        return uint32(globalTransferSettings.maturityPeriod);
    }

    /**
     * @notice Get reference time for period calculation
     * @return The reference timestamp
     */
    function getReferenceTime() external view returns (uint40) {
        return globalTransferSettings.referenceTime;
    }


    /**
     * @notice Get current period number
     * @return The current period number
     */
    function getCurrentPeriodNum() external view returns (uint32) {
        return SharesLib.getCurrentPeriodNum(
            globalTransferSettings.referenceTime,
            globalTransferSettings.maturityPeriod,
            block.timestamp
        );
    }

    /**
     * @notice Get global reward source address
     * @return The reward source address
     */
    function getClaimSource() external view returns (address) {
        return adminConfig.claimSource;
    }

    /**
     * @notice Get global minimum APR bound
     * @return The minimum APR as a fractional rate with 10 decimals (e.g., 0.04 × 10^10 = 400000000 for 4% APR)
     */
    function getMinAPR() external view returns (uint256) {
        return uint256(adminConfig.minRate);
    }

    /**
     * @notice Get global maximum APR bound
     * @return The maximum APR as a fractional rate with 10 decimals (e.g., 0.04 × 10^10 = 400000000 for 4% APR)
     */
    function getMaxAPR() external view returns (uint256) {
        return uint256(adminConfig.maxRate);
    }

    /**
     * @notice Get next scheduled APR for a multiplier
     * @param multiplierId The multiplier ID
     * @return The next APR as a fractional rate with 10 decimals (e.g., 0.04 × 10^10 = 400000000 for 4% APR, 0 if none scheduled)
     */
    function getNextAPR(uint32 multiplierId) external view returns (uint256) {
        if (!_multiplierExists(multiplierId)) revert MultiplierIndexNotFound(multiplierId);

        MultiplierData storage multData = multipliers[multiplierId];

        // Only return afterRate if switchTime is in the future (scheduled rate)
        // If switchTime <= now, it's a past rate change, not a future scheduled rate
        if (multData.switchTime <= block.timestamp) return 0;

        return uint256(multData.afterRate); // APR stored at 10 decimal precision
    }

    /**
     * @notice Get next scheduled APY for a multiplier
     * @dev Converts the scheduled next APR to APY using current period setting
     * @dev Returns 0 if no rate is scheduled
     * @param multiplierId The multiplier ID
     * @return The next APY as a fractional rate with 10 decimals (e.g., 0.04081 × 10^10 = 408100000 for 4.081% APY, 0 if none scheduled)
     */
    function getNextAPY(uint32 multiplierId) external view returns (uint256) {
        if (!_multiplierExists(multiplierId)) revert MultiplierIndexNotFound(multiplierId);

        MultiplierData storage multData = multipliers[multiplierId];

        // Only return afterRate if switchTime is in the future (scheduled rate)
        // If switchTime <= now, it's a past rate change, not a future scheduled rate
        if (multData.switchTime <= block.timestamp) return 0;

        uint256 nextAPR = uint256(multData.afterRate);
        if (nextAPR == 0) return 0; // No scheduled rate

        uint32 period = globalTransferSettings.maturityPeriod;
        if (period == 0) {
            revert StorageLib.InvalidPeriodLength();
        }

        return _calculateAPYFromAPR(nextAPR, period);
    }

    /**
     * @notice Get switch time for a multiplier (when rate change occurs)
     * @dev Returns the stored timestamp directly (no conversion needed)
     * @dev Works for both APR and APY queries (they activate at the same time)
     * @param multiplierId The multiplier ID
     * @return The timestamp when rate switch occurs (0 if none scheduled)
     */
    function getSwitchTime(uint32 multiplierId) external view returns (uint256) {
        if (!_multiplierExists(multiplierId)) revert MultiplierIndexNotFound(multiplierId);

        MultiplierData storage multData = multipliers[multiplierId];

        // Check if there's actually a scheduled rate (afterRate must be non-zero)
        if (multData.afterRate == 0) return 0;  // No scheduled rate

        uint40 switchTime = multData.switchTime;

        // Only return switchTime if it's in the future (pending rate change)
        if (uint256(switchTime) <= block.timestamp) return 0;  // Rate change already occurred

        return uint256(switchTime);
    }



    // ============ APR-BASED RATE FUNCTIONS ============

    /**
     * @notice Set multiplier rate using APR (Annual Percentage Rate)
     * @dev APR is preserved when period changes (APY changes slightly)
     * @dev APR is stored as a fractional rate with 10 decimals
     * @dev We add 1 to block.timestamp to avoid transaction ordering issues within a block.
     *      Without this, transfer transactions in the same block as setMultiplierRateByAPR
     *      could have different rates depending on their position in the block, leading to
     *      inconsistent behavior. By scheduling the rate change for the next second, all
     *      transactions in the current block use the same rate.
     * @param multiplierId The multiplier ID to update
     * @param apr The APR as a fractional rate with 10 decimals (e.g., 0.04 × 10^10 = 400000000 for 4% APR)
     */
    function setMultiplierRateByAPR(uint32 multiplierId, uint256 apr) external onlyMultAdminRole {
        // IMPORTANT: APR is stored as a fraction at 10 decimals
        // Example: 5% APR = 0.05 × 10^10 = 500,000,000
        // This is the ANNUAL rate - conversion to per-period rate happens in MultiplierGrowthLib
        _scheduleRateChange(multiplierId, apr, uint32(block.timestamp + 1));
    }

    /**
     * @notice Schedule a rate change to occur at a specific time using APR
     * @dev Restricted to MULT_RATE_ROLE (hot wallet). atTime must be a future time.
     * @dev Stores timestamp directly - immune to both period and reference time changes
     *
     * BOUNDARY SEMANTICS:
     * @dev The atTime parameter specifies when the new rate starts being applied.
     * @dev The new rate applies to the period boundary containing or following atTime
     * @dev - All compounding BEFORE that period boundary uses the OLD rate
     * @dev - All compounding FROM that period boundary onward uses the NEW rate
     *
     * @param multiplierId The multiplier ID
     * @param apr The new APR to schedule as a fractional rate with 10 decimals (e.g., 0.04 × 10^10 = 400000000 for 4% APR)
     * @param atTime The timestamp when the rate should become active (must be future time)
     */
    function scheduleNextMultRateByAPR(uint32 multiplierId, uint256 apr, uint32 atTime) external onlyMultRateRole {
        _scheduleRateChange(multiplierId, apr, atTime);
    }

    /**
     * @notice Get the current APR for a multiplier
     * @param multiplierId The multiplier ID
     * @return The APR as a fractional rate with 10 decimals (e.g., 0.04 × 10^10 = 400000000 for 4% APR)
     */
    function getCurrentAPR(uint32 multiplierId) external view returns (uint256) {
        if (!_multiplierExists(multiplierId)) {
            revert MultiplierIndexNotFound(multiplierId);
        }

        MultiplierData storage multData = multipliers[multiplierId];
        return _getCurrentEffectiveRate(multData);
    }

    /**
     * @notice Get the current APY for a multiplier
     * @dev Convenience function that combines getCurrentAPR() with calculateAPYFromAPR()
     * @dev Uses the current global reward period setting for compounding calculation
     * @param multiplierId The multiplier ID
     * @return The APY as a fractional rate with 10 decimals (e.g., 0.04081 × 10^10 = 408100000 for 4.081% APY)
     */
    function getCurrentAPY(uint32 multiplierId) external view returns (uint256) {
        if (!_multiplierExists(multiplierId)) {
            revert MultiplierIndexNotFound(multiplierId);
        }

        MultiplierData storage multData = multipliers[multiplierId];

        // Get current APR (considering activated rate changes)
        uint256 apr = _getCurrentEffectiveRate(multData);

        uint32 period = globalTransferSettings.maturityPeriod;
        if (period == 0) {
            revert StorageLib.InvalidPeriodLength();
        }

        return _calculateAPYFromAPR(apr, period);
    }

    /**
     * @notice Set rate bounds using APR
     * @param minAPR Minimum APR as a fractional rate with 10 decimals (e.g., 0.01 × 10^10 = 100000000 for 1% APR)
     * @param maxAPR Maximum APR as a fractional rate with 10 decimals (e.g., 0.10 × 10^10 = 1000000000 for 10% APR)
     * @dev Use type(uint40).max for maxAPR to allow effectively unlimited APR
     * @dev Setting both to 0 means only 0% APR is allowed (no rewards)
     */
    function setRateBoundsByAPR(uint256 minAPR, uint256 maxAPR) external onlyMultAdminRole {
        _validateRateBounds(minAPR, maxAPR);

        // Store APR bounds as fraction at 10 decimals
        adminConfig.minRate = StorageLib.toUint40APR(minAPR);
        adminConfig.maxRate = StorageLib.toUint40APR(maxAPR);
    }

    /**
     * @notice Calculate APY from APR given current period
     * @dev IMPORTANT: APY calculation uses the CURRENT global reward period setting.
     * @dev If the period changes between now and when a scheduled rate activates,
     * @dev the actual APY earned will differ from this calculation.
     * @dev APY formula: (1 + r/n)^n - 1, where r = APR and n = periods per year
     * @param apr The APR as a fractional rate with 10 decimals (e.g., 0.04 × 10^10 = 400000000 for 4% APR)
     * @return The APY as a fractional rate with 10 decimals (e.g., 0.04081 × 10^10 = 408100000 for 4.081% APY)
     */
    function calculateAPYFromAPR(uint256 apr) external view returns (uint256) {
        uint32 period = globalTransferSettings.maturityPeriod;
        if (period == 0) {
            revert StorageLib.InvalidPeriodLength();
        }

        return _calculateAPYFromAPR(apr, period);
    }

    // ============ INTERNAL HELPER FUNCTIONS ============
    // NOTE: _multiplierExists() is inherited from ClaimableRewardsBase

    /**
     * @dev Internal helper to schedule a rate change at a specific time
     * @param multiplierId The multiplier ID
     * @param apr The new APR to schedule as a fractional rate with 10 decimals
     * @param atTime The timestamp when the rate should become active
     */
    function _scheduleRateChange(uint32 multiplierId, uint256 apr, uint32 atTime) internal {
        if (!_multiplierExists(multiplierId)) revert MultiplierIndexNotFound(multiplierId);
        if (atTime <= block.timestamp) revert ScheduleTimeInPast();

        _validateAPRBounds(apr);
        
        // Schedule the rate change (store timestamp directly for period change resilience)
        MultiplierData storage multData = multipliers[multiplierId];

        // Commit any currently scheduled rate to beforeRate if it has activated
        // This ensures beforeRate always reflects the current effective rate
        _commitActivatedRate(multData);

        // Get the current effective rate for projection
        uint256 currentRate = uint256(multData.beforeRate);

        // Calculate what the multiplier WILL BE at the future switchTime
        // This is critical: switchTimeMultiplier must represent "the multiplier at switchTime"
        uint256 currentMultiplier = _getActiveMultiplier(multiplierId);
        uint256 multiplierAtSwitchTime = MultiplierGrowthLib.projectMultiplier(
            currentMultiplier,
            currentRate,
            block.timestamp,
            atTime,  // Project forward to switchTime
            globalTransferSettings.maturityPeriod,
            globalTransferSettings.referenceTime
        );

        multData.afterRate = StorageLib.toUint40APR(apr);
        multData.switchTime = StorageLib.toUint40Timestamp(atTime);
        multData.switchTimeMultiplier = StorageLib.toUint48Multiplier(multiplierAtSwitchTime);

        emit MultiplierRateScheduled(multiplierId, apr, atTime);
    }

    /**
     * @dev Internal helper to validate APR against global rate bounds
     * @param apr The APR to validate (10 decimals)
     */
    function _validateAPRBounds(uint256 apr) internal view {
        if (apr < adminConfig.minRate) {
            revert InvalidRebaseRate(apr);
        }
        if (apr > adminConfig.maxRate) {
            revert InvalidRebaseRate(apr);
        }
    }

    /**
     * @dev Internal helper to calculate APY from APR
     * @param apr The APR as a fractional rate with 10 decimals
     * @param period The reward period in seconds
     * @return The APY as a fractional rate with 10 decimals
     */
    function _calculateAPYFromAPR(uint256 apr, uint32 period) internal pure returns (uint256) {
        // Calculate per-period rate: scale to 18 decimals BEFORE division to avoid precision loss
        uint256 periodsPerYear = SharesLib.SECONDS_PER_YEAR / period;
        uint256 perPeriodRate = (apr * SharesLib.SCALE_10_TO_18) / periodsPerYear;

        // Calculate APY: (1 + perPeriodRate)^periodsPerYear - 1
        // Base is at 18 decimals (1e18 + perPeriodRate)
        uint256 base = 1e18 + perPeriodRate;
        uint256 finalValue = MultiplierGrowthLib.power(base, periodsPerYear);

        // Result is (1 + APY) at 18 decimals, convert back to 10 decimals and subtract 1 to get APY
        uint256 apyAt10Decimals = finalValue / SharesLib.SCALE_10_TO_18;
        return apyAt10Decimals > SharesLib.RATE_BASE ?
            apyAt10Decimals - SharesLib.RATE_BASE : 0;
    }

    /**
     * @dev Commits an activated scheduled rate to beforeRate if switchTime has passed
     * @param multData The multiplier data to update
     */
    function _commitActivatedRate(MultiplierData storage multData) internal {
        if (multData.switchTime <= block.timestamp && multData.afterRate > 0) {
            multData.beforeRate = multData.afterRate;
        }
    }
}


// --- File: @openzeppelin/contracts/utils/math/SafeCast.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.8.0) (utils/math/SafeCast.sol)
// This file was procedurally generated from scripts/generate/templates/SafeCast.js.

pragma solidity ^0.8.0;

/**
 * @dev Wrappers over Solidity's uintXX/intXX casting operators with added overflow
 * checks.
 *
 * Downcasting from uint256/int256 in Solidity does not revert on overflow. This can
 * easily result in undesired exploitation or bugs, since developers usually
 * assume that overflows raise errors. `SafeCast` restores this intuition by
 * reverting the transaction when such an operation overflows.
 *
 * Using this library instead of the unchecked operations eliminates an entire
 * class of bugs, so it's recommended to use it always.
 *
 * Can be combined with {SafeMath} and {SignedSafeMath} to extend it to smaller types, by performing
 * all math on `uint256` and `int256` and then downcasting.
 */
library SafeCast {
    /**
     * @dev Returns the downcasted uint248 from uint256, reverting on
     * overflow (when the input is greater than largest uint248).
     *
     * Counterpart to Solidity's `uint248` operator.
     *
     * Requirements:
     *
     * - input must fit into 248 bits
     *
     * _Available since v4.7._
     */
    function toUint248(uint256 value) internal pure returns (uint248) {
        require(value <= type(uint248).max, "SafeCast: value doesn't fit in 248 bits");
        return uint248(value);
    }

    /**
     * @dev Returns the downcasted uint240 from uint256, reverting on
     * overflow (when the input is greater than largest uint240).
     *
     * Counterpart to Solidity's `uint240` operator.
     *
     * Requirements:
     *
     * - input must fit into 240 bits
     *
     * _Available since v4.7._
     */
    function toUint240(uint256 value) internal pure returns (uint240) {
        require(value <= type(uint240).max, "SafeCast: value doesn't fit in 240 bits");
        return uint240(value);
    }

    /**
     * @dev Returns the downcasted uint232 from uint256, reverting on
     * overflow (when the input is greater than largest uint232).
     *
     * Counterpart to Solidity's `uint232` operator.
     *
     * Requirements:
     *
     * - input must fit into 232 bits
     *
     * _Available since v4.7._
     */
    function toUint232(uint256 value) internal pure returns (uint232) {
        require(value <= type(uint232).max, "SafeCast: value doesn't fit in 232 bits");
        return uint232(value);
    }

    /**
     * @dev Returns the downcasted uint224 from uint256, reverting on
     * overflow (when the input is greater than largest uint224).
     *
     * Counterpart to Solidity's `uint224` operator.
     *
     * Requirements:
     *
     * - input must fit into 224 bits
     *
     * _Available since v4.2._
     */
    function toUint224(uint256 value) internal pure returns (uint224) {
        require(value <= type(uint224).max, "SafeCast: value doesn't fit in 224 bits");
        return uint224(value);
    }

    /**
     * @dev Returns the downcasted uint216 from uint256, reverting on
     * overflow (when the input is greater than largest uint216).
     *
     * Counterpart to Solidity's `uint216` operator.
     *
     * Requirements:
     *
     * - input must fit into 216 bits
     *
     * _Available since v4.7._
     */
    function toUint216(uint256 value) internal pure returns (uint216) {
        require(value <= type(uint216).max, "SafeCast: value doesn't fit in 216 bits");
        return uint216(value);
    }

    /**
     * @dev Returns the downcasted uint208 from uint256, reverting on
     * overflow (when the input is greater than largest uint208).
     *
     * Counterpart to Solidity's `uint208` operator.
     *
     * Requirements:
     *
     * - input must fit into 208 bits
     *
     * _Available since v4.7._
     */
    function toUint208(uint256 value) internal pure returns (uint208) {
        require(value <= type(uint208).max, "SafeCast: value doesn't fit in 208 bits");
        return uint208(value);
    }

    /**
     * @dev Returns the downcasted uint200 from uint256, reverting on
     * overflow (when the input is greater than largest uint200).
     *
     * Counterpart to Solidity's `uint200` operator.
     *
     * Requirements:
     *
     * - input must fit into 200 bits
     *
     * _Available since v4.7._
     */
    function toUint200(uint256 value) internal pure returns (uint200) {
        require(value <= type(uint200).max, "SafeCast: value doesn't fit in 200 bits");
        return uint200(value);
    }

    /**
     * @dev Returns the downcasted uint192 from uint256, reverting on
     * overflow (when the input is greater than largest uint192).
     *
     * Counterpart to Solidity's `uint192` operator.
     *
     * Requirements:
     *
     * - input must fit into 192 bits
     *
     * _Available since v4.7._
     */
    function toUint192(uint256 value) internal pure returns (uint192) {
        require(value <= type(uint192).max, "SafeCast: value doesn't fit in 192 bits");
        return uint192(value);
    }

    /**
     * @dev Returns the downcasted uint184 from uint256, reverting on
     * overflow (when the input is greater than largest uint184).
     *
     * Counterpart to Solidity's `uint184` operator.
     *
     * Requirements:
     *
     * - input must fit into 184 bits
     *
     * _Available since v4.7._
     */
    function toUint184(uint256 value) internal pure returns (uint184) {
        require(value <= type(uint184).max, "SafeCast: value doesn't fit in 184 bits");
        return uint184(value);
    }

    /**
     * @dev Returns the downcasted uint176 from uint256, reverting on
     * overflow (when the input is greater than largest uint176).
     *
     * Counterpart to Solidity's `uint176` operator.
     *
     * Requirements:
     *
     * - input must fit into 176 bits
     *
     * _Available since v4.7._
     */
    function toUint176(uint256 value) internal pure returns (uint176) {
        require(value <= type(uint176).max, "SafeCast: value doesn't fit in 176 bits");
        return uint176(value);
    }

    /**
     * @dev Returns the downcasted uint168 from uint256, reverting on
     * overflow (when the input is greater than largest uint168).
     *
     * Counterpart to Solidity's `uint168` operator.
     *
     * Requirements:
     *
     * - input must fit into 168 bits
     *
     * _Available since v4.7._
     */
    function toUint168(uint256 value) internal pure returns (uint168) {
        require(value <= type(uint168).max, "SafeCast: value doesn't fit in 168 bits");
        return uint168(value);
    }

    /**
     * @dev Returns the downcasted uint160 from uint256, reverting on
     * overflow (when the input is greater than largest uint160).
     *
     * Counterpart to Solidity's `uint160` operator.
     *
     * Requirements:
     *
     * - input must fit into 160 bits
     *
     * _Available since v4.7._
     */
    function toUint160(uint256 value) internal pure returns (uint160) {
        require(value <= type(uint160).max, "SafeCast: value doesn't fit in 160 bits");
        return uint160(value);
    }

    /**
     * @dev Returns the downcasted uint152 from uint256, reverting on
     * overflow (when the input is greater than largest uint152).
     *
     * Counterpart to Solidity's `uint152` operator.
     *
     * Requirements:
     *
     * - input must fit into 152 bits
     *
     * _Available since v4.7._
     */
    function toUint152(uint256 value) internal pure returns (uint152) {
        require(value <= type(uint152).max, "SafeCast: value doesn't fit in 152 bits");
        return uint152(value);
    }

    /**
     * @dev Returns the downcasted uint144 from uint256, reverting on
     * overflow (when the input is greater than largest uint144).
     *
     * Counterpart to Solidity's `uint144` operator.
     *
     * Requirements:
     *
     * - input must fit into 144 bits
     *
     * _Available since v4.7._
     */
    function toUint144(uint256 value) internal pure returns (uint144) {
        require(value <= type(uint144).max, "SafeCast: value doesn't fit in 144 bits");
        return uint144(value);
    }

    /**
     * @dev Returns the downcasted uint136 from uint256, reverting on
     * overflow (when the input is greater than largest uint136).
     *
     * Counterpart to Solidity's `uint136` operator.
     *
     * Requirements:
     *
     * - input must fit into 136 bits
     *
     * _Available since v4.7._
     */
    function toUint136(uint256 value) internal pure returns (uint136) {
        require(value <= type(uint136).max, "SafeCast: value doesn't fit in 136 bits");
        return uint136(value);
    }

    /**
     * @dev Returns the downcasted uint128 from uint256, reverting on
     * overflow (when the input is greater than largest uint128).
     *
     * Counterpart to Solidity's `uint128` operator.
     *
     * Requirements:
     *
     * - input must fit into 128 bits
     *
     * _Available since v2.5._
     */
    function toUint128(uint256 value) internal pure returns (uint128) {
        require(value <= type(uint128).max, "SafeCast: value doesn't fit in 128 bits");
        return uint128(value);
    }

    /**
     * @dev Returns the downcasted uint120 from uint256, reverting on
     * overflow (when the input is greater than largest uint120).
     *
     * Counterpart to Solidity's `uint120` operator.
     *
     * Requirements:
     *
     * - input must fit into 120 bits
     *
     * _Available since v4.7._
     */
    function toUint120(uint256 value) internal pure returns (uint120) {
        require(value <= type(uint120).max, "SafeCast: value doesn't fit in 120 bits");
        return uint120(value);
    }

    /**
     * @dev Returns the downcasted uint112 from uint256, reverting on
     * overflow (when the input is greater than largest uint112).
     *
     * Counterpart to Solidity's `uint112` operator.
     *
     * Requirements:
     *
     * - input must fit into 112 bits
     *
     * _Available since v4.7._
     */
    function toUint112(uint256 value) internal pure returns (uint112) {
        require(value <= type(uint112).max, "SafeCast: value doesn't fit in 112 bits");
        return uint112(value);
    }

    /**
     * @dev Returns the downcasted uint104 from uint256, reverting on
     * overflow (when the input is greater than largest uint104).
     *
     * Counterpart to Solidity's `uint104` operator.
     *
     * Requirements:
     *
     * - input must fit into 104 bits
     *
     * _Available since v4.7._
     */
    function toUint104(uint256 value) internal pure returns (uint104) {
        require(value <= type(uint104).max, "SafeCast: value doesn't fit in 104 bits");
        return uint104(value);
    }

    /**
     * @dev Returns the downcasted uint96 from uint256, reverting on
     * overflow (when the input is greater than largest uint96).
     *
     * Counterpart to Solidity's `uint96` operator.
     *
     * Requirements:
     *
     * - input must fit into 96 bits
     *
     * _Available since v4.2._
     */
    function toUint96(uint256 value) internal pure returns (uint96) {
        require(value <= type(uint96).max, "SafeCast: value doesn't fit in 96 bits");
        return uint96(value);
    }

    /**
     * @dev Returns the downcasted uint88 from uint256, reverting on
     * overflow (when the input is greater than largest uint88).
     *
     * Counterpart to Solidity's `uint88` operator.
     *
     * Requirements:
     *
     * - input must fit into 88 bits
     *
     * _Available since v4.7._
     */
    function toUint88(uint256 value) internal pure returns (uint88) {
        require(value <= type(uint88).max, "SafeCast: value doesn't fit in 88 bits");
        return uint88(value);
    }

    /**
     * @dev Returns the downcasted uint80 from uint256, reverting on
     * overflow (when the input is greater than largest uint80).
     *
     * Counterpart to Solidity's `uint80` operator.
     *
     * Requirements:
     *
     * - input must fit into 80 bits
     *
     * _Available since v4.7._
     */
    function toUint80(uint256 value) internal pure returns (uint80) {
        require(value <= type(uint80).max, "SafeCast: value doesn't fit in 80 bits");
        return uint80(value);
    }

    /**
     * @dev Returns the downcasted uint72 from uint256, reverting on
     * overflow (when the input is greater than largest uint72).
     *
     * Counterpart to Solidity's `uint72` operator.
     *
     * Requirements:
     *
     * - input must fit into 72 bits
     *
     * _Available since v4.7._
     */
    function toUint72(uint256 value) internal pure returns (uint72) {
        require(value <= type(uint72).max, "SafeCast: value doesn't fit in 72 bits");
        return uint72(value);
    }

    /**
     * @dev Returns the downcasted uint64 from uint256, reverting on
     * overflow (when the input is greater than largest uint64).
     *
     * Counterpart to Solidity's `uint64` operator.
     *
     * Requirements:
     *
     * - input must fit into 64 bits
     *
     * _Available since v2.5._
     */
    function toUint64(uint256 value) internal pure returns (uint64) {
        require(value <= type(uint64).max, "SafeCast: value doesn't fit in 64 bits");
        return uint64(value);
    }

    /**
     * @dev Returns the downcasted uint56 from uint256, reverting on
     * overflow (when the input is greater than largest uint56).
     *
     * Counterpart to Solidity's `uint56` operator.
     *
     * Requirements:
     *
     * - input must fit into 56 bits
     *
     * _Available since v4.7._
     */
    function toUint56(uint256 value) internal pure returns (uint56) {
        require(value <= type(uint56).max, "SafeCast: value doesn't fit in 56 bits");
        return uint56(value);
    }

    /**
     * @dev Returns the downcasted uint48 from uint256, reverting on
     * overflow (when the input is greater than largest uint48).
     *
     * Counterpart to Solidity's `uint48` operator.
     *
     * Requirements:
     *
     * - input must fit into 48 bits
     *
     * _Available since v4.7._
     */
    function toUint48(uint256 value) internal pure returns (uint48) {
        require(value <= type(uint48).max, "SafeCast: value doesn't fit in 48 bits");
        return uint48(value);
    }

    /**
     * @dev Returns the downcasted uint40 from uint256, reverting on
     * overflow (when the input is greater than largest uint40).
     *
     * Counterpart to Solidity's `uint40` operator.
     *
     * Requirements:
     *
     * - input must fit into 40 bits
     *
     * _Available since v4.7._
     */
    function toUint40(uint256 value) internal pure returns (uint40) {
        require(value <= type(uint40).max, "SafeCast: value doesn't fit in 40 bits");
        return uint40(value);
    }

    /**
     * @dev Returns the downcasted uint32 from uint256, reverting on
     * overflow (when the input is greater than largest uint32).
     *
     * Counterpart to Solidity's `uint32` operator.
     *
     * Requirements:
     *
     * - input must fit into 32 bits
     *
     * _Available since v2.5._
     */
    function toUint32(uint256 value) internal pure returns (uint32) {
        require(value <= type(uint32).max, "SafeCast: value doesn't fit in 32 bits");
        return uint32(value);
    }

    /**
     * @dev Returns the downcasted uint24 from uint256, reverting on
     * overflow (when the input is greater than largest uint24).
     *
     * Counterpart to Solidity's `uint24` operator.
     *
     * Requirements:
     *
     * - input must fit into 24 bits
     *
     * _Available since v4.7._
     */
    function toUint24(uint256 value) internal pure returns (uint24) {
        require(value <= type(uint24).max, "SafeCast: value doesn't fit in 24 bits");
        return uint24(value);
    }

    /**
     * @dev Returns the downcasted uint16 from uint256, reverting on
     * overflow (when the input is greater than largest uint16).
     *
     * Counterpart to Solidity's `uint16` operator.
     *
     * Requirements:
     *
     * - input must fit into 16 bits
     *
     * _Available since v2.5._
     */
    function toUint16(uint256 value) internal pure returns (uint16) {
        require(value <= type(uint16).max, "SafeCast: value doesn't fit in 16 bits");
        return uint16(value);
    }

    /**
     * @dev Returns the downcasted uint8 from uint256, reverting on
     * overflow (when the input is greater than largest uint8).
     *
     * Counterpart to Solidity's `uint8` operator.
     *
     * Requirements:
     *
     * - input must fit into 8 bits
     *
     * _Available since v2.5._
     */
    function toUint8(uint256 value) internal pure returns (uint8) {
        require(value <= type(uint8).max, "SafeCast: value doesn't fit in 8 bits");
        return uint8(value);
    }

    /**
     * @dev Converts a signed int256 into an unsigned uint256.
     *
     * Requirements:
     *
     * - input must be greater than or equal to 0.
     *
     * _Available since v3.0._
     */
    function toUint256(int256 value) internal pure returns (uint256) {
        require(value >= 0, "SafeCast: value must be positive");
        return uint256(value);
    }

    /**
     * @dev Returns the downcasted int248 from int256, reverting on
     * overflow (when the input is less than smallest int248 or
     * greater than largest int248).
     *
     * Counterpart to Solidity's `int248` operator.
     *
     * Requirements:
     *
     * - input must fit into 248 bits
     *
     * _Available since v4.7._
     */
    function toInt248(int256 value) internal pure returns (int248 downcasted) {
        downcasted = int248(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 248 bits");
    }

    /**
     * @dev Returns the downcasted int240 from int256, reverting on
     * overflow (when the input is less than smallest int240 or
     * greater than largest int240).
     *
     * Counterpart to Solidity's `int240` operator.
     *
     * Requirements:
     *
     * - input must fit into 240 bits
     *
     * _Available since v4.7._
     */
    function toInt240(int256 value) internal pure returns (int240 downcasted) {
        downcasted = int240(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 240 bits");
    }

    /**
     * @dev Returns the downcasted int232 from int256, reverting on
     * overflow (when the input is less than smallest int232 or
     * greater than largest int232).
     *
     * Counterpart to Solidity's `int232` operator.
     *
     * Requirements:
     *
     * - input must fit into 232 bits
     *
     * _Available since v4.7._
     */
    function toInt232(int256 value) internal pure returns (int232 downcasted) {
        downcasted = int232(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 232 bits");
    }

    /**
     * @dev Returns the downcasted int224 from int256, reverting on
     * overflow (when the input is less than smallest int224 or
     * greater than largest int224).
     *
     * Counterpart to Solidity's `int224` operator.
     *
     * Requirements:
     *
     * - input must fit into 224 bits
     *
     * _Available since v4.7._
     */
    function toInt224(int256 value) internal pure returns (int224 downcasted) {
        downcasted = int224(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 224 bits");
    }

    /**
     * @dev Returns the downcasted int216 from int256, reverting on
     * overflow (when the input is less than smallest int216 or
     * greater than largest int216).
     *
     * Counterpart to Solidity's `int216` operator.
     *
     * Requirements:
     *
     * - input must fit into 216 bits
     *
     * _Available since v4.7._
     */
    function toInt216(int256 value) internal pure returns (int216 downcasted) {
        downcasted = int216(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 216 bits");
    }

    /**
     * @dev Returns the downcasted int208 from int256, reverting on
     * overflow (when the input is less than smallest int208 or
     * greater than largest int208).
     *
     * Counterpart to Solidity's `int208` operator.
     *
     * Requirements:
     *
     * - input must fit into 208 bits
     *
     * _Available since v4.7._
     */
    function toInt208(int256 value) internal pure returns (int208 downcasted) {
        downcasted = int208(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 208 bits");
    }

    /**
     * @dev Returns the downcasted int200 from int256, reverting on
     * overflow (when the input is less than smallest int200 or
     * greater than largest int200).
     *
     * Counterpart to Solidity's `int200` operator.
     *
     * Requirements:
     *
     * - input must fit into 200 bits
     *
     * _Available since v4.7._
     */
    function toInt200(int256 value) internal pure returns (int200 downcasted) {
        downcasted = int200(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 200 bits");
    }

    /**
     * @dev Returns the downcasted int192 from int256, reverting on
     * overflow (when the input is less than smallest int192 or
     * greater than largest int192).
     *
     * Counterpart to Solidity's `int192` operator.
     *
     * Requirements:
     *
     * - input must fit into 192 bits
     *
     * _Available since v4.7._
     */
    function toInt192(int256 value) internal pure returns (int192 downcasted) {
        downcasted = int192(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 192 bits");
    }

    /**
     * @dev Returns the downcasted int184 from int256, reverting on
     * overflow (when the input is less than smallest int184 or
     * greater than largest int184).
     *
     * Counterpart to Solidity's `int184` operator.
     *
     * Requirements:
     *
     * - input must fit into 184 bits
     *
     * _Available since v4.7._
     */
    function toInt184(int256 value) internal pure returns (int184 downcasted) {
        downcasted = int184(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 184 bits");
    }

    /**
     * @dev Returns the downcasted int176 from int256, reverting on
     * overflow (when the input is less than smallest int176 or
     * greater than largest int176).
     *
     * Counterpart to Solidity's `int176` operator.
     *
     * Requirements:
     *
     * - input must fit into 176 bits
     *
     * _Available since v4.7._
     */
    function toInt176(int256 value) internal pure returns (int176 downcasted) {
        downcasted = int176(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 176 bits");
    }

    /**
     * @dev Returns the downcasted int168 from int256, reverting on
     * overflow (when the input is less than smallest int168 or
     * greater than largest int168).
     *
     * Counterpart to Solidity's `int168` operator.
     *
     * Requirements:
     *
     * - input must fit into 168 bits
     *
     * _Available since v4.7._
     */
    function toInt168(int256 value) internal pure returns (int168 downcasted) {
        downcasted = int168(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 168 bits");
    }

    /**
     * @dev Returns the downcasted int160 from int256, reverting on
     * overflow (when the input is less than smallest int160 or
     * greater than largest int160).
     *
     * Counterpart to Solidity's `int160` operator.
     *
     * Requirements:
     *
     * - input must fit into 160 bits
     *
     * _Available since v4.7._
     */
    function toInt160(int256 value) internal pure returns (int160 downcasted) {
        downcasted = int160(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 160 bits");
    }

    /**
     * @dev Returns the downcasted int152 from int256, reverting on
     * overflow (when the input is less than smallest int152 or
     * greater than largest int152).
     *
     * Counterpart to Solidity's `int152` operator.
     *
     * Requirements:
     *
     * - input must fit into 152 bits
     *
     * _Available since v4.7._
     */
    function toInt152(int256 value) internal pure returns (int152 downcasted) {
        downcasted = int152(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 152 bits");
    }

    /**
     * @dev Returns the downcasted int144 from int256, reverting on
     * overflow (when the input is less than smallest int144 or
     * greater than largest int144).
     *
     * Counterpart to Solidity's `int144` operator.
     *
     * Requirements:
     *
     * - input must fit into 144 bits
     *
     * _Available since v4.7._
     */
    function toInt144(int256 value) internal pure returns (int144 downcasted) {
        downcasted = int144(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 144 bits");
    }

    /**
     * @dev Returns the downcasted int136 from int256, reverting on
     * overflow (when the input is less than smallest int136 or
     * greater than largest int136).
     *
     * Counterpart to Solidity's `int136` operator.
     *
     * Requirements:
     *
     * - input must fit into 136 bits
     *
     * _Available since v4.7._
     */
    function toInt136(int256 value) internal pure returns (int136 downcasted) {
        downcasted = int136(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 136 bits");
    }

    /**
     * @dev Returns the downcasted int128 from int256, reverting on
     * overflow (when the input is less than smallest int128 or
     * greater than largest int128).
     *
     * Counterpart to Solidity's `int128` operator.
     *
     * Requirements:
     *
     * - input must fit into 128 bits
     *
     * _Available since v3.1._
     */
    function toInt128(int256 value) internal pure returns (int128 downcasted) {
        downcasted = int128(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 128 bits");
    }

    /**
     * @dev Returns the downcasted int120 from int256, reverting on
     * overflow (when the input is less than smallest int120 or
     * greater than largest int120).
     *
     * Counterpart to Solidity's `int120` operator.
     *
     * Requirements:
     *
     * - input must fit into 120 bits
     *
     * _Available since v4.7._
     */
    function toInt120(int256 value) internal pure returns (int120 downcasted) {
        downcasted = int120(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 120 bits");
    }

    /**
     * @dev Returns the downcasted int112 from int256, reverting on
     * overflow (when the input is less than smallest int112 or
     * greater than largest int112).
     *
     * Counterpart to Solidity's `int112` operator.
     *
     * Requirements:
     *
     * - input must fit into 112 bits
     *
     * _Available since v4.7._
     */
    function toInt112(int256 value) internal pure returns (int112 downcasted) {
        downcasted = int112(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 112 bits");
    }

    /**
     * @dev Returns the downcasted int104 from int256, reverting on
     * overflow (when the input is less than smallest int104 or
     * greater than largest int104).
     *
     * Counterpart to Solidity's `int104` operator.
     *
     * Requirements:
     *
     * - input must fit into 104 bits
     *
     * _Available since v4.7._
     */
    function toInt104(int256 value) internal pure returns (int104 downcasted) {
        downcasted = int104(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 104 bits");
    }

    /**
     * @dev Returns the downcasted int96 from int256, reverting on
     * overflow (when the input is less than smallest int96 or
     * greater than largest int96).
     *
     * Counterpart to Solidity's `int96` operator.
     *
     * Requirements:
     *
     * - input must fit into 96 bits
     *
     * _Available since v4.7._
     */
    function toInt96(int256 value) internal pure returns (int96 downcasted) {
        downcasted = int96(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 96 bits");
    }

    /**
     * @dev Returns the downcasted int88 from int256, reverting on
     * overflow (when the input is less than smallest int88 or
     * greater than largest int88).
     *
     * Counterpart to Solidity's `int88` operator.
     *
     * Requirements:
     *
     * - input must fit into 88 bits
     *
     * _Available since v4.7._
     */
    function toInt88(int256 value) internal pure returns (int88 downcasted) {
        downcasted = int88(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 88 bits");
    }

    /**
     * @dev Returns the downcasted int80 from int256, reverting on
     * overflow (when the input is less than smallest int80 or
     * greater than largest int80).
     *
     * Counterpart to Solidity's `int80` operator.
     *
     * Requirements:
     *
     * - input must fit into 80 bits
     *
     * _Available since v4.7._
     */
    function toInt80(int256 value) internal pure returns (int80 downcasted) {
        downcasted = int80(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 80 bits");
    }

    /**
     * @dev Returns the downcasted int72 from int256, reverting on
     * overflow (when the input is less than smallest int72 or
     * greater than largest int72).
     *
     * Counterpart to Solidity's `int72` operator.
     *
     * Requirements:
     *
     * - input must fit into 72 bits
     *
     * _Available since v4.7._
     */
    function toInt72(int256 value) internal pure returns (int72 downcasted) {
        downcasted = int72(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 72 bits");
    }

    /**
     * @dev Returns the downcasted int64 from int256, reverting on
     * overflow (when the input is less than smallest int64 or
     * greater than largest int64).
     *
     * Counterpart to Solidity's `int64` operator.
     *
     * Requirements:
     *
     * - input must fit into 64 bits
     *
     * _Available since v3.1._
     */
    function toInt64(int256 value) internal pure returns (int64 downcasted) {
        downcasted = int64(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 64 bits");
    }

    /**
     * @dev Returns the downcasted int56 from int256, reverting on
     * overflow (when the input is less than smallest int56 or
     * greater than largest int56).
     *
     * Counterpart to Solidity's `int56` operator.
     *
     * Requirements:
     *
     * - input must fit into 56 bits
     *
     * _Available since v4.7._
     */
    function toInt56(int256 value) internal pure returns (int56 downcasted) {
        downcasted = int56(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 56 bits");
    }

    /**
     * @dev Returns the downcasted int48 from int256, reverting on
     * overflow (when the input is less than smallest int48 or
     * greater than largest int48).
     *
     * Counterpart to Solidity's `int48` operator.
     *
     * Requirements:
     *
     * - input must fit into 48 bits
     *
     * _Available since v4.7._
     */
    function toInt48(int256 value) internal pure returns (int48 downcasted) {
        downcasted = int48(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 48 bits");
    }

    /**
     * @dev Returns the downcasted int40 from int256, reverting on
     * overflow (when the input is less than smallest int40 or
     * greater than largest int40).
     *
     * Counterpart to Solidity's `int40` operator.
     *
     * Requirements:
     *
     * - input must fit into 40 bits
     *
     * _Available since v4.7._
     */
    function toInt40(int256 value) internal pure returns (int40 downcasted) {
        downcasted = int40(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 40 bits");
    }

    /**
     * @dev Returns the downcasted int32 from int256, reverting on
     * overflow (when the input is less than smallest int32 or
     * greater than largest int32).
     *
     * Counterpart to Solidity's `int32` operator.
     *
     * Requirements:
     *
     * - input must fit into 32 bits
     *
     * _Available since v3.1._
     */
    function toInt32(int256 value) internal pure returns (int32 downcasted) {
        downcasted = int32(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 32 bits");
    }

    /**
     * @dev Returns the downcasted int24 from int256, reverting on
     * overflow (when the input is less than smallest int24 or
     * greater than largest int24).
     *
     * Counterpart to Solidity's `int24` operator.
     *
     * Requirements:
     *
     * - input must fit into 24 bits
     *
     * _Available since v4.7._
     */
    function toInt24(int256 value) internal pure returns (int24 downcasted) {
        downcasted = int24(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 24 bits");
    }

    /**
     * @dev Returns the downcasted int16 from int256, reverting on
     * overflow (when the input is less than smallest int16 or
     * greater than largest int16).
     *
     * Counterpart to Solidity's `int16` operator.
     *
     * Requirements:
     *
     * - input must fit into 16 bits
     *
     * _Available since v3.1._
     */
    function toInt16(int256 value) internal pure returns (int16 downcasted) {
        downcasted = int16(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 16 bits");
    }

    /**
     * @dev Returns the downcasted int8 from int256, reverting on
     * overflow (when the input is less than smallest int8 or
     * greater than largest int8).
     *
     * Counterpart to Solidity's `int8` operator.
     *
     * Requirements:
     *
     * - input must fit into 8 bits
     *
     * _Available since v3.1._
     */
    function toInt8(int256 value) internal pure returns (int8 downcasted) {
        downcasted = int8(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 8 bits");
    }

    /**
     * @dev Converts an unsigned uint256 into a signed int256.
     *
     * Requirements:
     *
     * - input must be less than or equal to maxInt256.
     *
     * _Available since v3.0._
     */
    function toInt256(uint256 value) internal pure returns (int256) {
        // Note: Unsafe cast below is okay because `type(int256).max` is guaranteed to be positive
        require(value <= uint256(type(int256).max), "SafeCast: value doesn't fit in an int256");
        return int256(value);
    }
}


// --- File: @openzeppelin/contracts-upgradeable/access/IAccessControlDefaultAdminRulesUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (access/IAccessControlDefaultAdminRules.sol)

pragma solidity ^0.8.0;

import "./IAccessControlUpgradeable.sol";

/**
 * @dev External interface of AccessControlDefaultAdminRules declared to support ERC165 detection.
 *
 * _Available since v4.9._
 */
interface IAccessControlDefaultAdminRulesUpgradeable is IAccessControlUpgradeable {
    /**
     * @dev Emitted when a {defaultAdmin} transfer is started, setting `newAdmin` as the next
     * address to become the {defaultAdmin} by calling {acceptDefaultAdminTransfer} only after `acceptSchedule`
     * passes.
     */
    event DefaultAdminTransferScheduled(address indexed newAdmin, uint48 acceptSchedule);

    /**
     * @dev Emitted when a {pendingDefaultAdmin} is reset if it was never accepted, regardless of its schedule.
     */
    event DefaultAdminTransferCanceled();

    /**
     * @dev Emitted when a {defaultAdminDelay} change is started, setting `newDelay` as the next
     * delay to be applied between default admin transfer after `effectSchedule` has passed.
     */
    event DefaultAdminDelayChangeScheduled(uint48 newDelay, uint48 effectSchedule);

    /**
     * @dev Emitted when a {pendingDefaultAdminDelay} is reset if its schedule didn't pass.
     */
    event DefaultAdminDelayChangeCanceled();

    /**
     * @dev Returns the address of the current `DEFAULT_ADMIN_ROLE` holder.
     */
    function defaultAdmin() external view returns (address);

    /**
     * @dev Returns a tuple of a `newAdmin` and an accept schedule.
     *
     * After the `schedule` passes, the `newAdmin` will be able to accept the {defaultAdmin} role
     * by calling {acceptDefaultAdminTransfer}, completing the role transfer.
     *
     * A zero value only in `acceptSchedule` indicates no pending admin transfer.
     *
     * NOTE: A zero address `newAdmin` means that {defaultAdmin} is being renounced.
     */
    function pendingDefaultAdmin() external view returns (address newAdmin, uint48 acceptSchedule);

    /**
     * @dev Returns the delay required to schedule the acceptance of a {defaultAdmin} transfer started.
     *
     * This delay will be added to the current timestamp when calling {beginDefaultAdminTransfer} to set
     * the acceptance schedule.
     *
     * NOTE: If a delay change has been scheduled, it will take effect as soon as the schedule passes, making this
     * function returns the new delay. See {changeDefaultAdminDelay}.
     */
    function defaultAdminDelay() external view returns (uint48);

    /**
     * @dev Returns a tuple of `newDelay` and an effect schedule.
     *
     * After the `schedule` passes, the `newDelay` will get into effect immediately for every
     * new {defaultAdmin} transfer started with {beginDefaultAdminTransfer}.
     *
     * A zero value only in `effectSchedule` indicates no pending delay change.
     *
     * NOTE: A zero value only for `newDelay` means that the next {defaultAdminDelay}
     * will be zero after the effect schedule.
     */
    function pendingDefaultAdminDelay() external view returns (uint48 newDelay, uint48 effectSchedule);

    /**
     * @dev Starts a {defaultAdmin} transfer by setting a {pendingDefaultAdmin} scheduled for acceptance
     * after the current timestamp plus a {defaultAdminDelay}.
     *
     * Requirements:
     *
     * - Only can be called by the current {defaultAdmin}.
     *
     * Emits a DefaultAdminRoleChangeStarted event.
     */
    function beginDefaultAdminTransfer(address newAdmin) external;

    /**
     * @dev Cancels a {defaultAdmin} transfer previously started with {beginDefaultAdminTransfer}.
     *
     * A {pendingDefaultAdmin} not yet accepted can also be cancelled with this function.
     *
     * Requirements:
     *
     * - Only can be called by the current {defaultAdmin}.
     *
     * May emit a DefaultAdminTransferCanceled event.
     */
    function cancelDefaultAdminTransfer() external;

    /**
     * @dev Completes a {defaultAdmin} transfer previously started with {beginDefaultAdminTransfer}.
     *
     * After calling the function:
     *
     * - `DEFAULT_ADMIN_ROLE` should be granted to the caller.
     * - `DEFAULT_ADMIN_ROLE` should be revoked from the previous holder.
     * - {pendingDefaultAdmin} should be reset to zero values.
     *
     * Requirements:
     *
     * - Only can be called by the {pendingDefaultAdmin}'s `newAdmin`.
     * - The {pendingDefaultAdmin}'s `acceptSchedule` should've passed.
     */
    function acceptDefaultAdminTransfer() external;

    /**
     * @dev Initiates a {defaultAdminDelay} update by setting a {pendingDefaultAdminDelay} scheduled for getting
     * into effect after the current timestamp plus a {defaultAdminDelay}.
     *
     * This function guarantees that any call to {beginDefaultAdminTransfer} done between the timestamp this
     * method is called and the {pendingDefaultAdminDelay} effect schedule will use the current {defaultAdminDelay}
     * set before calling.
     *
     * The {pendingDefaultAdminDelay}'s effect schedule is defined in a way that waiting until the schedule and then
     * calling {beginDefaultAdminTransfer} with the new delay will take at least the same as another {defaultAdmin}
     * complete transfer (including acceptance).
     *
     * The schedule is designed for two scenarios:
     *
     * - When the delay is changed for a larger one the schedule is `block.timestamp + newDelay` capped by
     * {defaultAdminDelayIncreaseWait}.
     * - When the delay is changed for a shorter one, the schedule is `block.timestamp + (current delay - new delay)`.
     *
     * A {pendingDefaultAdminDelay} that never got into effect will be canceled in favor of a new scheduled change.
     *
     * Requirements:
     *
     * - Only can be called by the current {defaultAdmin}.
     *
     * Emits a DefaultAdminDelayChangeScheduled event and may emit a DefaultAdminDelayChangeCanceled event.
     */
    function changeDefaultAdminDelay(uint48 newDelay) external;

    /**
     * @dev Cancels a scheduled {defaultAdminDelay} change.
     *
     * Requirements:
     *
     * - Only can be called by the current {defaultAdmin}.
     *
     * May emit a DefaultAdminDelayChangeCanceled event.
     */
    function rollbackDefaultAdminDelay() external;

    /**
     * @dev Maximum time in seconds for an increase to {defaultAdminDelay} (that is scheduled using {changeDefaultAdminDelay})
     * to take effect. Default to 5 days.
     *
     * When the {defaultAdminDelay} is scheduled to be increased, it goes into effect after the new delay has passed with
     * the purpose of giving enough time for reverting any accidental change (i.e. using milliseconds instead of seconds)
     * that may lock the contract. However, to avoid excessive schedules, the wait is capped by this function and it can
     * be overrode for a custom {defaultAdminDelay} increase scheduling.
     *
     * IMPORTANT: Make sure to add a reasonable amount of time while overriding this value, otherwise,
     * there's a risk of setting a high new delay that goes into effect almost immediately without the
     * possibility of human intervention in the case of an input error (eg. set milliseconds instead of seconds).
     */
    function defaultAdminDelayIncreaseWait() external view returns (uint48);
}


// --- File: contracts/test/TimelockImport.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts-v5/governance/TimelockController.sol";


// --- File: @openzeppelin/contracts-v5/utils/LowLevelCall.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.5.0) (utils/LowLevelCall.sol)

pragma solidity ^0.8.20;

/**
 * @dev Library of low level call functions that implement different calling strategies to deal with the return data.
 *
 * WARNING: Using this library requires an advanced understanding of Solidity and how the EVM works. It is recommended
 * to use the {Address} library instead.
 */
library LowLevelCall {
    /// @dev Performs a Solidity function call using a low level `call` and ignoring the return data.
    function callNoReturn(address target, bytes memory data) internal returns (bool success) {
        return callNoReturn(target, 0, data);
    }

    /// @dev Same as {callNoReturn}, but allows to specify the value to be sent in the call.
    function callNoReturn(address target, uint256 value, bytes memory data) internal returns (bool success) {
        assembly ("memory-safe") {
            success := call(gas(), target, value, add(data, 0x20), mload(data), 0x00, 0x00)
        }
    }

    /// @dev Performs a Solidity function call using a low level `call` and returns the first 64 bytes of the result
    /// in the scratch space of memory. Useful for functions that return a tuple of single-word values.
    ///
    /// WARNING: Do not assume that the results are zero if `success` is false. Memory can be already allocated
    /// and this function doesn't zero it out.
    function callReturn64Bytes(
        address target,
        bytes memory data
    ) internal returns (bool success, bytes32 result1, bytes32 result2) {
        return callReturn64Bytes(target, 0, data);
    }

    /// @dev Same as {callReturnBytes32Pair}, but allows to specify the value to be sent in the call.
    function callReturn64Bytes(
        address target,
        uint256 value,
        bytes memory data
    ) internal returns (bool success, bytes32 result1, bytes32 result2) {
        assembly ("memory-safe") {
            success := call(gas(), target, value, add(data, 0x20), mload(data), 0x00, 0x40)
            result1 := mload(0x00)
            result2 := mload(0x20)
        }
    }

    /// @dev Performs a Solidity function call using a low level `staticcall` and ignoring the return data.
    function staticcallNoReturn(address target, bytes memory data) internal view returns (bool success) {
        assembly ("memory-safe") {
            success := staticcall(gas(), target, add(data, 0x20), mload(data), 0x00, 0x00)
        }
    }

    /// @dev Performs a Solidity function call using a low level `staticcall` and returns the first 64 bytes of the result
    /// in the scratch space of memory. Useful for functions that return a tuple of single-word values.
    ///
    /// WARNING: Do not assume that the results are zero if `success` is false. Memory can be already allocated
    /// and this function doesn't zero it out.
    function staticcallReturn64Bytes(
        address target,
        bytes memory data
    ) internal view returns (bool success, bytes32 result1, bytes32 result2) {
        assembly ("memory-safe") {
            success := staticcall(gas(), target, add(data, 0x20), mload(data), 0x00, 0x40)
            result1 := mload(0x00)
            result2 := mload(0x20)
        }
    }

    /// @dev Performs a Solidity function call using a low level `delegatecall` and ignoring the return data.
    function delegatecallNoReturn(address target, bytes memory data) internal returns (bool success) {
        assembly ("memory-safe") {
            success := delegatecall(gas(), target, add(data, 0x20), mload(data), 0x00, 0x00)
        }
    }

    /// @dev Performs a Solidity function call using a low level `delegatecall` and returns the first 64 bytes of the result
    /// in the scratch space of memory. Useful for functions that return a tuple of single-word values.
    ///
    /// WARNING: Do not assume that the results are zero if `success` is false. Memory can be already allocated
    /// and this function doesn't zero it out.
    function delegatecallReturn64Bytes(
        address target,
        bytes memory data
    ) internal returns (bool success, bytes32 result1, bytes32 result2) {
        assembly ("memory-safe") {
            success := delegatecall(gas(), target, add(data, 0x20), mload(data), 0x00, 0x40)
            result1 := mload(0x00)
            result2 := mload(0x20)
        }
    }

    /// @dev Returns the size of the return data buffer.
    function returnDataSize() internal pure returns (uint256 size) {
        assembly ("memory-safe") {
            size := returndatasize()
        }
    }

    /// @dev Returns a buffer containing the return data from the last call.
    function returnData() internal pure returns (bytes memory result) {
        assembly ("memory-safe") {
            result := mload(0x40)
            mstore(result, returndatasize())
            returndatacopy(add(result, 0x20), 0x00, returndatasize())
            mstore(0x40, add(result, add(0x20, returndatasize())))
        }
    }

    /// @dev Revert with the return data from the last call.
    function bubbleRevert() internal pure {
        assembly ("memory-safe") {
            let fmp := mload(0x40)
            returndatacopy(fmp, 0x00, returndatasize())
            revert(fmp, returndatasize())
        }
    }

    function bubbleRevert(bytes memory returndata) internal pure {
        assembly ("memory-safe") {
            revert(add(returndata, 0x20), mload(returndata))
        }
    }
}


// --- File: contracts/facets/TokenAdminFacet.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ClaimableRewardsBase } from "../ClaimableRewardsBase.sol";
import { SupplyControl } from "../SupplyControl.sol";
import { Roles } from "../lib/Roles.sol";
import { SharesLib } from "../lib/SharesLib.sol";
import { StorageLib } from "../lib/StorageLib.sol";

/**
 * @title TokenAdminFacet
 * @notice Diamond facet for administrative functions
 * @dev Handles pause/freeze/supply control configuration functions
 *
 * @dev STORAGE: Inherits from ClaimableRewardsBase which provides shared storage access.
 *      Storage is shared with main contract via delegatecall.
 *
 * DIAMOND PATTERN STORAGE ALIGNMENT:
 * ==================================
 * Main contract has AccessControl (201 slots) between BaseStorageV3 and V3 storage.
 * This facet uses FacetStorageWithGap which provides the matching gap.
 *
 * Main:  BaseStorageV3 (0-50) → AccessControl (51-251) → V3 (252+)
 * Facet: BaseStorageV3 (0-50) → Gap (51-251) → aligned for delegatecall
 *
 * Functions:
 * - Pause/Unpause (2 functions)
 * - Supply Control Configuration (1 function)
 * - Asset Protection: freeze/unfreeze (4 functions)
 *
 * NOTE: Supply modification functions (mint/burn/wipe) remain in main contract
 *       due to tight integration with reward calculation logic.
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract TokenAdminFacet is ClaimableRewardsBase {
    // NOTE: onlyRole modifier inherited from AccessControlUpgradeable - no external call needed
    // NOTE: isNonZeroAddress modifier inherited from PaxosBaseAbstract via ClaimableRewardsBase

    // Errors
    // NOTE: AddressFrozen, ZeroAddress, AlreadyPaused, AlreadyUnPaused inherited from PaxosBaseAbstract via ClaimableRewardsBase

    // PAUSE/UNPAUSE

    /**
     * @notice Pause the contract
     * @dev Called by PAUSE_ROLE to pause, triggers stopped state
     */
    function pause() public onlyRole(Roles.PAUSE_ROLE) {
        if (globalTransferSettings.paused) revert AlreadyPaused();
        globalTransferSettings.paused = true;
        emit Pause();
    }

    /**
     * @notice Unpause the contract
     * @dev Called by PAUSE_ROLE to unpause, returns to normal state
     */
    function unpause() public onlyRole(Roles.PAUSE_ROLE) {
        if (!globalTransferSettings.paused) revert AlreadyUnPaused();
        globalTransferSettings.paused = false;
        emit Unpause();
    }

    // SUPPLY CONTROL CONFIGURATION

    /**
     * @notice Update the supply control contract which controls minting and burning for this token
     * @dev Called by DEFAULT_ADMIN_ROLE to set supply control contract address
     * @param supplyControlAddress Supply control contract address
     */
    function setSupplyControl(
        address supplyControlAddress
    ) external onlyRole(DEFAULT_ADMIN_ROLE) isNonZeroAddress(supplyControlAddress) {
        supplyControl = SupplyControl(supplyControlAddress);
        emit SupplyControlSet(supplyControlAddress);
    }

    // ASSET PROTECTION - FREEZE/UNFREEZE

    /**
     * @dev Freezes an address balance from being transferred
     * @param addr The address to freeze
     */
    function freeze(address addr) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        _freeze(addr);
    }

    /**
     * @dev Freezes multiple addresses' balances from being transferred
     * @param addresses The addresses to freeze
     */
    function freezeBatch(address[] calldata addresses) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        for (uint256 i = 0; i < addresses.length; ) {
            _freeze(addresses[i]);
            unchecked {
                ++i;
            }
        }
    }

    /**
     * @dev Unfreezes an address balance allowing transfer
     * @param addr The address to unfreeze
     */
    function unfreeze(address addr) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        _unfreeze(addr);
    }

    /**
     * @dev Unfreezes multiple addresses' balances allowing transfer
     * @param addresses The addresses to unfreeze
     */
    function unfreezeBatch(address[] calldata addresses) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        for (uint256 i = 0; i < addresses.length; ) {
            _unfreeze(addresses[i]);
            unchecked {
                ++i;
            }
        }
    }

    // INTERNAL HELPERS

    /**
     * @dev Private function to freeze an address balance
     * @dev Freezes any accrued rewards and removes rewards from the payout group (stored for potential restoration on unfreeze)
     * @param addr The address to freeze
     */
    function _freeze(address addr) private {
        TokenAccountData memory wallet = _getBalanceData(addr);

        if (_isPayoutGroupActive(wallet.payoutGroupId)) {
            // Only process rewards and payout group updates if address has a balance
            // Zero balance means zero shares and zero rewards - nothing to store or update
            if (wallet.balance > 0) {
                PayoutGroupData memory payoutGroup = payoutData[wallet.payoutGroupId];
                uint256 currentMultiplier = _getActiveMultiplier(payoutGroup.multiplierId);

                // Get actual shares after claimAll detection
                uint256 actualShares = SharesLib.handleClaimAllDetection(
                    uint256(wallet.balance),
                    uint256(wallet.shares),
                    wallet.lastUpdateTime,
                    payoutGroup.lastClaimAllTime,
                    uint256(payoutGroup.lastClaimAllMultiplier)
                );

                // Calculate frozen rewards (token amount)
                uint256 rewards = SharesLib.calcRewards(actualShares, currentMultiplier, uint256(wallet.balance));

                // Store frozen data (rewards + payout group for restoration on unfreeze)
                frozenData[addr] = FrozenData({
                    rewards: uint64(rewards),
                    payoutGroupId: wallet.payoutGroupId
                });

                // Always emit when storing frozen data (even if rewards == 0)
                // This provides audit trail of which payout group the address was removed from
                emit RewardsFrozen(addr, wallet.payoutGroupId, rewards);

                // Remove completely from payout group (subtract both balance AND shares)
                int256 balanceDelta = -int256(uint256(wallet.balance));
                int256 sharesDelta = -int256(actualShares);
                _updatePayoutGroupBals(wallet.payoutGroupId, payoutGroup, balanceDelta, sharesDelta);
            }

            // Always clear wallet from payout group (keep balance, zero shares, zero payoutGroupId)
            _setBalanceData(addr, wallet.balance, 0, 0, 0);
        }

        _setFrozen(addr, true);
        emit FreezeAddress(addr);
    }

    /**
     * @dev Private function to unfreeze an address balance
     * @dev Restores to original payout group with frozen rewards if payout group still active
     * @param addr The address to unfreeze
     */
    function _unfreeze(address addr) private {
        // Get stored frozen data
        FrozenData memory frozen = frozenData[addr];

        // Check if original payout group is still active
        if (_isPayoutGroupActive(frozen.payoutGroupId)) {
            TokenAccountData memory wallet = _getBalanceData(addr);
            PayoutGroupData memory payoutGroup = payoutData[frozen.payoutGroupId];
            uint256 currentMultiplier = _getActiveMultiplier(payoutGroup.multiplierId);

            // Calculate new shares including restored rewards
            uint256 newShares = SharesLib.calcShares(uint256(wallet.balance) + frozen.rewards, currentMultiplier);

            // Add balance and shares back to payout group
            int256 balanceDelta = int256(uint256(wallet.balance));
            int256 sharesDelta = int256(newShares);
            _updatePayoutGroupBals(frozen.payoutGroupId, payoutGroup, balanceDelta, sharesDelta);

            // Restore wallet to payout group with new shares
            _setBalanceData(
                addr,
                wallet.balance,
                StorageLib.toUint64Shares(newShares),
                frozen.payoutGroupId,
                uint40(block.timestamp)
            );
        } else if (frozen.payoutGroupId > 0 && frozen.rewards > 0) {
            // Payout group was deleted - rewards are lost
            emit FrozenRewardsLost(addr, frozen.payoutGroupId, frozen.rewards);
        }

        // Clear frozen data (no-op if already zeros)
        delete frozenData[addr];

        _setFrozen(addr, false);
        emit UnfreezeAddress(addr);
    }

    // ADDITIONAL ADMIN FUNCTIONS (Moved from main contract for size reduction)

    /**
     * @notice Reclaim all tokens at the contract address
     * @dev Transfers the tokens this contract holds, to the owner of smart contract.
     * Note: This is not affected by freeze constraints.
     * Uses _transfer to ensure payout group and multiplier balances are updated correctly.
     */
    function reclaimToken() external onlyRole(DEFAULT_ADMIN_ROLE) {
        uint256 _balance = _getBalance(address(this));

        // Get owner directly - inherited from AccessControlDefaultAdminRulesUpgradeable
        address owner = owner();

        // Use _transfer to properly update payout groups and multipliers
        // _transfer handles zero balance gracefully (early exit)
        _transfer(address(this), owner, _balance);
    }

    /**
     * @notice Wipe the token balance of a frozen address
     * @dev Wipes the balance of a frozen address, and burns the tokens
     * @param addr The frozen address to wipe
     */
    function wipeFrozenAddress(address addr) external onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        if (!_isFrozen(addr)) revert AddressNotFrozen();

        // Account was already removed from payout group at freeze time
        // Just need to clear balance and frozen data
        uint256 balance = _getBalance(addr);

        _setBalanceData(addr, 0, 0, 0, 0);
        delete frozenData[addr];

        totalSupply_ -= balance;

        emit FrozenAddressWiped(addr);
        emit SupplyDecreased(addr, balance);
        emit Transfer(addr, address(0), balance);
    }

    // VIEW FUNCTIONS (Moved from main contract for size reduction)

    /**
     * @notice Return the freeze status of an address.
     * @dev Check if whether the address is currently frozen.
     * @param addr The address to check if frozen.
     * @return A bool representing whether the given address is frozen.
     */
    function isFrozen(address addr) external view returns (bool) {
        return _isFrozen(addr);
    }

    /**
     * @notice Return the pause status of the contract.
     * @dev Check whether the contract is currently paused.
     * @return A bool representing whether the contract is paused.
     */
    function paused() external view returns (bool) {
        return globalTransferSettings.paused;
    }

    /**
     * @notice Get frozen rewards data for a frozen address.
     * @dev Returns the rewards and payout group ID stored when the address was frozen.
     *      Returns (0, 0) if the address was never frozen or has no frozen data.
     * @param addr The address to query frozen data for.
     * @return rewards The frozen reward amount (base units).
     * @return payoutGroupId The original payout group ID for restoration on unfreeze.
     */
    function getFrozenData(address addr) external view returns (uint256 rewards, uint32 payoutGroupId) {
        FrozenData memory frozen = frozenData[addr];
        return (frozen.rewards, frozen.payoutGroupId);
    }

    // Additional errors for new functions
    error AddressNotFrozen();
}


// --- File: @openzeppelin/contracts-upgradeable/utils/math/SafeCastUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.8.0) (utils/math/SafeCast.sol)
// This file was procedurally generated from scripts/generate/templates/SafeCast.js.

pragma solidity ^0.8.0;

/**
 * @dev Wrappers over Solidity's uintXX/intXX casting operators with added overflow
 * checks.
 *
 * Downcasting from uint256/int256 in Solidity does not revert on overflow. This can
 * easily result in undesired exploitation or bugs, since developers usually
 * assume that overflows raise errors. `SafeCast` restores this intuition by
 * reverting the transaction when such an operation overflows.
 *
 * Using this library instead of the unchecked operations eliminates an entire
 * class of bugs, so it's recommended to use it always.
 *
 * Can be combined with {SafeMath} and {SignedSafeMath} to extend it to smaller types, by performing
 * all math on `uint256` and `int256` and then downcasting.
 */
library SafeCastUpgradeable {
    /**
     * @dev Returns the downcasted uint248 from uint256, reverting on
     * overflow (when the input is greater than largest uint248).
     *
     * Counterpart to Solidity's `uint248` operator.
     *
     * Requirements:
     *
     * - input must fit into 248 bits
     *
     * _Available since v4.7._
     */
    function toUint248(uint256 value) internal pure returns (uint248) {
        require(value <= type(uint248).max, "SafeCast: value doesn't fit in 248 bits");
        return uint248(value);
    }

    /**
     * @dev Returns the downcasted uint240 from uint256, reverting on
     * overflow (when the input is greater than largest uint240).
     *
     * Counterpart to Solidity's `uint240` operator.
     *
     * Requirements:
     *
     * - input must fit into 240 bits
     *
     * _Available since v4.7._
     */
    function toUint240(uint256 value) internal pure returns (uint240) {
        require(value <= type(uint240).max, "SafeCast: value doesn't fit in 240 bits");
        return uint240(value);
    }

    /**
     * @dev Returns the downcasted uint232 from uint256, reverting on
     * overflow (when the input is greater than largest uint232).
     *
     * Counterpart to Solidity's `uint232` operator.
     *
     * Requirements:
     *
     * - input must fit into 232 bits
     *
     * _Available since v4.7._
     */
    function toUint232(uint256 value) internal pure returns (uint232) {
        require(value <= type(uint232).max, "SafeCast: value doesn't fit in 232 bits");
        return uint232(value);
    }

    /**
     * @dev Returns the downcasted uint224 from uint256, reverting on
     * overflow (when the input is greater than largest uint224).
     *
     * Counterpart to Solidity's `uint224` operator.
     *
     * Requirements:
     *
     * - input must fit into 224 bits
     *
     * _Available since v4.2._
     */
    function toUint224(uint256 value) internal pure returns (uint224) {
        require(value <= type(uint224).max, "SafeCast: value doesn't fit in 224 bits");
        return uint224(value);
    }

    /**
     * @dev Returns the downcasted uint216 from uint256, reverting on
     * overflow (when the input is greater than largest uint216).
     *
     * Counterpart to Solidity's `uint216` operator.
     *
     * Requirements:
     *
     * - input must fit into 216 bits
     *
     * _Available since v4.7._
     */
    function toUint216(uint256 value) internal pure returns (uint216) {
        require(value <= type(uint216).max, "SafeCast: value doesn't fit in 216 bits");
        return uint216(value);
    }

    /**
     * @dev Returns the downcasted uint208 from uint256, reverting on
     * overflow (when the input is greater than largest uint208).
     *
     * Counterpart to Solidity's `uint208` operator.
     *
     * Requirements:
     *
     * - input must fit into 208 bits
     *
     * _Available since v4.7._
     */
    function toUint208(uint256 value) internal pure returns (uint208) {
        require(value <= type(uint208).max, "SafeCast: value doesn't fit in 208 bits");
        return uint208(value);
    }

    /**
     * @dev Returns the downcasted uint200 from uint256, reverting on
     * overflow (when the input is greater than largest uint200).
     *
     * Counterpart to Solidity's `uint200` operator.
     *
     * Requirements:
     *
     * - input must fit into 200 bits
     *
     * _Available since v4.7._
     */
    function toUint200(uint256 value) internal pure returns (uint200) {
        require(value <= type(uint200).max, "SafeCast: value doesn't fit in 200 bits");
        return uint200(value);
    }

    /**
     * @dev Returns the downcasted uint192 from uint256, reverting on
     * overflow (when the input is greater than largest uint192).
     *
     * Counterpart to Solidity's `uint192` operator.
     *
     * Requirements:
     *
     * - input must fit into 192 bits
     *
     * _Available since v4.7._
     */
    function toUint192(uint256 value) internal pure returns (uint192) {
        require(value <= type(uint192).max, "SafeCast: value doesn't fit in 192 bits");
        return uint192(value);
    }

    /**
     * @dev Returns the downcasted uint184 from uint256, reverting on
     * overflow (when the input is greater than largest uint184).
     *
     * Counterpart to Solidity's `uint184` operator.
     *
     * Requirements:
     *
     * - input must fit into 184 bits
     *
     * _Available since v4.7._
     */
    function toUint184(uint256 value) internal pure returns (uint184) {
        require(value <= type(uint184).max, "SafeCast: value doesn't fit in 184 bits");
        return uint184(value);
    }

    /**
     * @dev Returns the downcasted uint176 from uint256, reverting on
     * overflow (when the input is greater than largest uint176).
     *
     * Counterpart to Solidity's `uint176` operator.
     *
     * Requirements:
     *
     * - input must fit into 176 bits
     *
     * _Available since v4.7._
     */
    function toUint176(uint256 value) internal pure returns (uint176) {
        require(value <= type(uint176).max, "SafeCast: value doesn't fit in 176 bits");
        return uint176(value);
    }

    /**
     * @dev Returns the downcasted uint168 from uint256, reverting on
     * overflow (when the input is greater than largest uint168).
     *
     * Counterpart to Solidity's `uint168` operator.
     *
     * Requirements:
     *
     * - input must fit into 168 bits
     *
     * _Available since v4.7._
     */
    function toUint168(uint256 value) internal pure returns (uint168) {
        require(value <= type(uint168).max, "SafeCast: value doesn't fit in 168 bits");
        return uint168(value);
    }

    /**
     * @dev Returns the downcasted uint160 from uint256, reverting on
     * overflow (when the input is greater than largest uint160).
     *
     * Counterpart to Solidity's `uint160` operator.
     *
     * Requirements:
     *
     * - input must fit into 160 bits
     *
     * _Available since v4.7._
     */
    function toUint160(uint256 value) internal pure returns (uint160) {
        require(value <= type(uint160).max, "SafeCast: value doesn't fit in 160 bits");
        return uint160(value);
    }

    /**
     * @dev Returns the downcasted uint152 from uint256, reverting on
     * overflow (when the input is greater than largest uint152).
     *
     * Counterpart to Solidity's `uint152` operator.
     *
     * Requirements:
     *
     * - input must fit into 152 bits
     *
     * _Available since v4.7._
     */
    function toUint152(uint256 value) internal pure returns (uint152) {
        require(value <= type(uint152).max, "SafeCast: value doesn't fit in 152 bits");
        return uint152(value);
    }

    /**
     * @dev Returns the downcasted uint144 from uint256, reverting on
     * overflow (when the input is greater than largest uint144).
     *
     * Counterpart to Solidity's `uint144` operator.
     *
     * Requirements:
     *
     * - input must fit into 144 bits
     *
     * _Available since v4.7._
     */
    function toUint144(uint256 value) internal pure returns (uint144) {
        require(value <= type(uint144).max, "SafeCast: value doesn't fit in 144 bits");
        return uint144(value);
    }

    /**
     * @dev Returns the downcasted uint136 from uint256, reverting on
     * overflow (when the input is greater than largest uint136).
     *
     * Counterpart to Solidity's `uint136` operator.
     *
     * Requirements:
     *
     * - input must fit into 136 bits
     *
     * _Available since v4.7._
     */
    function toUint136(uint256 value) internal pure returns (uint136) {
        require(value <= type(uint136).max, "SafeCast: value doesn't fit in 136 bits");
        return uint136(value);
    }

    /**
     * @dev Returns the downcasted uint128 from uint256, reverting on
     * overflow (when the input is greater than largest uint128).
     *
     * Counterpart to Solidity's `uint128` operator.
     *
     * Requirements:
     *
     * - input must fit into 128 bits
     *
     * _Available since v2.5._
     */
    function toUint128(uint256 value) internal pure returns (uint128) {
        require(value <= type(uint128).max, "SafeCast: value doesn't fit in 128 bits");
        return uint128(value);
    }

    /**
     * @dev Returns the downcasted uint120 from uint256, reverting on
     * overflow (when the input is greater than largest uint120).
     *
     * Counterpart to Solidity's `uint120` operator.
     *
     * Requirements:
     *
     * - input must fit into 120 bits
     *
     * _Available since v4.7._
     */
    function toUint120(uint256 value) internal pure returns (uint120) {
        require(value <= type(uint120).max, "SafeCast: value doesn't fit in 120 bits");
        return uint120(value);
    }

    /**
     * @dev Returns the downcasted uint112 from uint256, reverting on
     * overflow (when the input is greater than largest uint112).
     *
     * Counterpart to Solidity's `uint112` operator.
     *
     * Requirements:
     *
     * - input must fit into 112 bits
     *
     * _Available since v4.7._
     */
    function toUint112(uint256 value) internal pure returns (uint112) {
        require(value <= type(uint112).max, "SafeCast: value doesn't fit in 112 bits");
        return uint112(value);
    }

    /**
     * @dev Returns the downcasted uint104 from uint256, reverting on
     * overflow (when the input is greater than largest uint104).
     *
     * Counterpart to Solidity's `uint104` operator.
     *
     * Requirements:
     *
     * - input must fit into 104 bits
     *
     * _Available since v4.7._
     */
    function toUint104(uint256 value) internal pure returns (uint104) {
        require(value <= type(uint104).max, "SafeCast: value doesn't fit in 104 bits");
        return uint104(value);
    }

    /**
     * @dev Returns the downcasted uint96 from uint256, reverting on
     * overflow (when the input is greater than largest uint96).
     *
     * Counterpart to Solidity's `uint96` operator.
     *
     * Requirements:
     *
     * - input must fit into 96 bits
     *
     * _Available since v4.2._
     */
    function toUint96(uint256 value) internal pure returns (uint96) {
        require(value <= type(uint96).max, "SafeCast: value doesn't fit in 96 bits");
        return uint96(value);
    }

    /**
     * @dev Returns the downcasted uint88 from uint256, reverting on
     * overflow (when the input is greater than largest uint88).
     *
     * Counterpart to Solidity's `uint88` operator.
     *
     * Requirements:
     *
     * - input must fit into 88 bits
     *
     * _Available since v4.7._
     */
    function toUint88(uint256 value) internal pure returns (uint88) {
        require(value <= type(uint88).max, "SafeCast: value doesn't fit in 88 bits");
        return uint88(value);
    }

    /**
     * @dev Returns the downcasted uint80 from uint256, reverting on
     * overflow (when the input is greater than largest uint80).
     *
     * Counterpart to Solidity's `uint80` operator.
     *
     * Requirements:
     *
     * - input must fit into 80 bits
     *
     * _Available since v4.7._
     */
    function toUint80(uint256 value) internal pure returns (uint80) {
        require(value <= type(uint80).max, "SafeCast: value doesn't fit in 80 bits");
        return uint80(value);
    }

    /**
     * @dev Returns the downcasted uint72 from uint256, reverting on
     * overflow (when the input is greater than largest uint72).
     *
     * Counterpart to Solidity's `uint72` operator.
     *
     * Requirements:
     *
     * - input must fit into 72 bits
     *
     * _Available since v4.7._
     */
    function toUint72(uint256 value) internal pure returns (uint72) {
        require(value <= type(uint72).max, "SafeCast: value doesn't fit in 72 bits");
        return uint72(value);
    }

    /**
     * @dev Returns the downcasted uint64 from uint256, reverting on
     * overflow (when the input is greater than largest uint64).
     *
     * Counterpart to Solidity's `uint64` operator.
     *
     * Requirements:
     *
     * - input must fit into 64 bits
     *
     * _Available since v2.5._
     */
    function toUint64(uint256 value) internal pure returns (uint64) {
        require(value <= type(uint64).max, "SafeCast: value doesn't fit in 64 bits");
        return uint64(value);
    }

    /**
     * @dev Returns the downcasted uint56 from uint256, reverting on
     * overflow (when the input is greater than largest uint56).
     *
     * Counterpart to Solidity's `uint56` operator.
     *
     * Requirements:
     *
     * - input must fit into 56 bits
     *
     * _Available since v4.7._
     */
    function toUint56(uint256 value) internal pure returns (uint56) {
        require(value <= type(uint56).max, "SafeCast: value doesn't fit in 56 bits");
        return uint56(value);
    }

    /**
     * @dev Returns the downcasted uint48 from uint256, reverting on
     * overflow (when the input is greater than largest uint48).
     *
     * Counterpart to Solidity's `uint48` operator.
     *
     * Requirements:
     *
     * - input must fit into 48 bits
     *
     * _Available since v4.7._
     */
    function toUint48(uint256 value) internal pure returns (uint48) {
        require(value <= type(uint48).max, "SafeCast: value doesn't fit in 48 bits");
        return uint48(value);
    }

    /**
     * @dev Returns the downcasted uint40 from uint256, reverting on
     * overflow (when the input is greater than largest uint40).
     *
     * Counterpart to Solidity's `uint40` operator.
     *
     * Requirements:
     *
     * - input must fit into 40 bits
     *
     * _Available since v4.7._
     */
    function toUint40(uint256 value) internal pure returns (uint40) {
        require(value <= type(uint40).max, "SafeCast: value doesn't fit in 40 bits");
        return uint40(value);
    }

    /**
     * @dev Returns the downcasted uint32 from uint256, reverting on
     * overflow (when the input is greater than largest uint32).
     *
     * Counterpart to Solidity's `uint32` operator.
     *
     * Requirements:
     *
     * - input must fit into 32 bits
     *
     * _Available since v2.5._
     */
    function toUint32(uint256 value) internal pure returns (uint32) {
        require(value <= type(uint32).max, "SafeCast: value doesn't fit in 32 bits");
        return uint32(value);
    }

    /**
     * @dev Returns the downcasted uint24 from uint256, reverting on
     * overflow (when the input is greater than largest uint24).
     *
     * Counterpart to Solidity's `uint24` operator.
     *
     * Requirements:
     *
     * - input must fit into 24 bits
     *
     * _Available since v4.7._
     */
    function toUint24(uint256 value) internal pure returns (uint24) {
        require(value <= type(uint24).max, "SafeCast: value doesn't fit in 24 bits");
        return uint24(value);
    }

    /**
     * @dev Returns the downcasted uint16 from uint256, reverting on
     * overflow (when the input is greater than largest uint16).
     *
     * Counterpart to Solidity's `uint16` operator.
     *
     * Requirements:
     *
     * - input must fit into 16 bits
     *
     * _Available since v2.5._
     */
    function toUint16(uint256 value) internal pure returns (uint16) {
        require(value <= type(uint16).max, "SafeCast: value doesn't fit in 16 bits");
        return uint16(value);
    }

    /**
     * @dev Returns the downcasted uint8 from uint256, reverting on
     * overflow (when the input is greater than largest uint8).
     *
     * Counterpart to Solidity's `uint8` operator.
     *
     * Requirements:
     *
     * - input must fit into 8 bits
     *
     * _Available since v2.5._
     */
    function toUint8(uint256 value) internal pure returns (uint8) {
        require(value <= type(uint8).max, "SafeCast: value doesn't fit in 8 bits");
        return uint8(value);
    }

    /**
     * @dev Converts a signed int256 into an unsigned uint256.
     *
     * Requirements:
     *
     * - input must be greater than or equal to 0.
     *
     * _Available since v3.0._
     */
    function toUint256(int256 value) internal pure returns (uint256) {
        require(value >= 0, "SafeCast: value must be positive");
        return uint256(value);
    }

    /**
     * @dev Returns the downcasted int248 from int256, reverting on
     * overflow (when the input is less than smallest int248 or
     * greater than largest int248).
     *
     * Counterpart to Solidity's `int248` operator.
     *
     * Requirements:
     *
     * - input must fit into 248 bits
     *
     * _Available since v4.7._
     */
    function toInt248(int256 value) internal pure returns (int248 downcasted) {
        downcasted = int248(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 248 bits");
    }

    /**
     * @dev Returns the downcasted int240 from int256, reverting on
     * overflow (when the input is less than smallest int240 or
     * greater than largest int240).
     *
     * Counterpart to Solidity's `int240` operator.
     *
     * Requirements:
     *
     * - input must fit into 240 bits
     *
     * _Available since v4.7._
     */
    function toInt240(int256 value) internal pure returns (int240 downcasted) {
        downcasted = int240(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 240 bits");
    }

    /**
     * @dev Returns the downcasted int232 from int256, reverting on
     * overflow (when the input is less than smallest int232 or
     * greater than largest int232).
     *
     * Counterpart to Solidity's `int232` operator.
     *
     * Requirements:
     *
     * - input must fit into 232 bits
     *
     * _Available since v4.7._
     */
    function toInt232(int256 value) internal pure returns (int232 downcasted) {
        downcasted = int232(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 232 bits");
    }

    /**
     * @dev Returns the downcasted int224 from int256, reverting on
     * overflow (when the input is less than smallest int224 or
     * greater than largest int224).
     *
     * Counterpart to Solidity's `int224` operator.
     *
     * Requirements:
     *
     * - input must fit into 224 bits
     *
     * _Available since v4.7._
     */
    function toInt224(int256 value) internal pure returns (int224 downcasted) {
        downcasted = int224(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 224 bits");
    }

    /**
     * @dev Returns the downcasted int216 from int256, reverting on
     * overflow (when the input is less than smallest int216 or
     * greater than largest int216).
     *
     * Counterpart to Solidity's `int216` operator.
     *
     * Requirements:
     *
     * - input must fit into 216 bits
     *
     * _Available since v4.7._
     */
    function toInt216(int256 value) internal pure returns (int216 downcasted) {
        downcasted = int216(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 216 bits");
    }

    /**
     * @dev Returns the downcasted int208 from int256, reverting on
     * overflow (when the input is less than smallest int208 or
     * greater than largest int208).
     *
     * Counterpart to Solidity's `int208` operator.
     *
     * Requirements:
     *
     * - input must fit into 208 bits
     *
     * _Available since v4.7._
     */
    function toInt208(int256 value) internal pure returns (int208 downcasted) {
        downcasted = int208(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 208 bits");
    }

    /**
     * @dev Returns the downcasted int200 from int256, reverting on
     * overflow (when the input is less than smallest int200 or
     * greater than largest int200).
     *
     * Counterpart to Solidity's `int200` operator.
     *
     * Requirements:
     *
     * - input must fit into 200 bits
     *
     * _Available since v4.7._
     */
    function toInt200(int256 value) internal pure returns (int200 downcasted) {
        downcasted = int200(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 200 bits");
    }

    /**
     * @dev Returns the downcasted int192 from int256, reverting on
     * overflow (when the input is less than smallest int192 or
     * greater than largest int192).
     *
     * Counterpart to Solidity's `int192` operator.
     *
     * Requirements:
     *
     * - input must fit into 192 bits
     *
     * _Available since v4.7._
     */
    function toInt192(int256 value) internal pure returns (int192 downcasted) {
        downcasted = int192(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 192 bits");
    }

    /**
     * @dev Returns the downcasted int184 from int256, reverting on
     * overflow (when the input is less than smallest int184 or
     * greater than largest int184).
     *
     * Counterpart to Solidity's `int184` operator.
     *
     * Requirements:
     *
     * - input must fit into 184 bits
     *
     * _Available since v4.7._
     */
    function toInt184(int256 value) internal pure returns (int184 downcasted) {
        downcasted = int184(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 184 bits");
    }

    /**
     * @dev Returns the downcasted int176 from int256, reverting on
     * overflow (when the input is less than smallest int176 or
     * greater than largest int176).
     *
     * Counterpart to Solidity's `int176` operator.
     *
     * Requirements:
     *
     * - input must fit into 176 bits
     *
     * _Available since v4.7._
     */
    function toInt176(int256 value) internal pure returns (int176 downcasted) {
        downcasted = int176(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 176 bits");
    }

    /**
     * @dev Returns the downcasted int168 from int256, reverting on
     * overflow (when the input is less than smallest int168 or
     * greater than largest int168).
     *
     * Counterpart to Solidity's `int168` operator.
     *
     * Requirements:
     *
     * - input must fit into 168 bits
     *
     * _Available since v4.7._
     */
    function toInt168(int256 value) internal pure returns (int168 downcasted) {
        downcasted = int168(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 168 bits");
    }

    /**
     * @dev Returns the downcasted int160 from int256, reverting on
     * overflow (when the input is less than smallest int160 or
     * greater than largest int160).
     *
     * Counterpart to Solidity's `int160` operator.
     *
     * Requirements:
     *
     * - input must fit into 160 bits
     *
     * _Available since v4.7._
     */
    function toInt160(int256 value) internal pure returns (int160 downcasted) {
        downcasted = int160(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 160 bits");
    }

    /**
     * @dev Returns the downcasted int152 from int256, reverting on
     * overflow (when the input is less than smallest int152 or
     * greater than largest int152).
     *
     * Counterpart to Solidity's `int152` operator.
     *
     * Requirements:
     *
     * - input must fit into 152 bits
     *
     * _Available since v4.7._
     */
    function toInt152(int256 value) internal pure returns (int152 downcasted) {
        downcasted = int152(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 152 bits");
    }

    /**
     * @dev Returns the downcasted int144 from int256, reverting on
     * overflow (when the input is less than smallest int144 or
     * greater than largest int144).
     *
     * Counterpart to Solidity's `int144` operator.
     *
     * Requirements:
     *
     * - input must fit into 144 bits
     *
     * _Available since v4.7._
     */
    function toInt144(int256 value) internal pure returns (int144 downcasted) {
        downcasted = int144(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 144 bits");
    }

    /**
     * @dev Returns the downcasted int136 from int256, reverting on
     * overflow (when the input is less than smallest int136 or
     * greater than largest int136).
     *
     * Counterpart to Solidity's `int136` operator.
     *
     * Requirements:
     *
     * - input must fit into 136 bits
     *
     * _Available since v4.7._
     */
    function toInt136(int256 value) internal pure returns (int136 downcasted) {
        downcasted = int136(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 136 bits");
    }

    /**
     * @dev Returns the downcasted int128 from int256, reverting on
     * overflow (when the input is less than smallest int128 or
     * greater than largest int128).
     *
     * Counterpart to Solidity's `int128` operator.
     *
     * Requirements:
     *
     * - input must fit into 128 bits
     *
     * _Available since v3.1._
     */
    function toInt128(int256 value) internal pure returns (int128 downcasted) {
        downcasted = int128(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 128 bits");
    }

    /**
     * @dev Returns the downcasted int120 from int256, reverting on
     * overflow (when the input is less than smallest int120 or
     * greater than largest int120).
     *
     * Counterpart to Solidity's `int120` operator.
     *
     * Requirements:
     *
     * - input must fit into 120 bits
     *
     * _Available since v4.7._
     */
    function toInt120(int256 value) internal pure returns (int120 downcasted) {
        downcasted = int120(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 120 bits");
    }

    /**
     * @dev Returns the downcasted int112 from int256, reverting on
     * overflow (when the input is less than smallest int112 or
     * greater than largest int112).
     *
     * Counterpart to Solidity's `int112` operator.
     *
     * Requirements:
     *
     * - input must fit into 112 bits
     *
     * _Available since v4.7._
     */
    function toInt112(int256 value) internal pure returns (int112 downcasted) {
        downcasted = int112(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 112 bits");
    }

    /**
     * @dev Returns the downcasted int104 from int256, reverting on
     * overflow (when the input is less than smallest int104 or
     * greater than largest int104).
     *
     * Counterpart to Solidity's `int104` operator.
     *
     * Requirements:
     *
     * - input must fit into 104 bits
     *
     * _Available since v4.7._
     */
    function toInt104(int256 value) internal pure returns (int104 downcasted) {
        downcasted = int104(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 104 bits");
    }

    /**
     * @dev Returns the downcasted int96 from int256, reverting on
     * overflow (when the input is less than smallest int96 or
     * greater than largest int96).
     *
     * Counterpart to Solidity's `int96` operator.
     *
     * Requirements:
     *
     * - input must fit into 96 bits
     *
     * _Available since v4.7._
     */
    function toInt96(int256 value) internal pure returns (int96 downcasted) {
        downcasted = int96(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 96 bits");
    }

    /**
     * @dev Returns the downcasted int88 from int256, reverting on
     * overflow (when the input is less than smallest int88 or
     * greater than largest int88).
     *
     * Counterpart to Solidity's `int88` operator.
     *
     * Requirements:
     *
     * - input must fit into 88 bits
     *
     * _Available since v4.7._
     */
    function toInt88(int256 value) internal pure returns (int88 downcasted) {
        downcasted = int88(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 88 bits");
    }

    /**
     * @dev Returns the downcasted int80 from int256, reverting on
     * overflow (when the input is less than smallest int80 or
     * greater than largest int80).
     *
     * Counterpart to Solidity's `int80` operator.
     *
     * Requirements:
     *
     * - input must fit into 80 bits
     *
     * _Available since v4.7._
     */
    function toInt80(int256 value) internal pure returns (int80 downcasted) {
        downcasted = int80(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 80 bits");
    }

    /**
     * @dev Returns the downcasted int72 from int256, reverting on
     * overflow (when the input is less than smallest int72 or
     * greater than largest int72).
     *
     * Counterpart to Solidity's `int72` operator.
     *
     * Requirements:
     *
     * - input must fit into 72 bits
     *
     * _Available since v4.7._
     */
    function toInt72(int256 value) internal pure returns (int72 downcasted) {
        downcasted = int72(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 72 bits");
    }

    /**
     * @dev Returns the downcasted int64 from int256, reverting on
     * overflow (when the input is less than smallest int64 or
     * greater than largest int64).
     *
     * Counterpart to Solidity's `int64` operator.
     *
     * Requirements:
     *
     * - input must fit into 64 bits
     *
     * _Available since v3.1._
     */
    function toInt64(int256 value) internal pure returns (int64 downcasted) {
        downcasted = int64(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 64 bits");
    }

    /**
     * @dev Returns the downcasted int56 from int256, reverting on
     * overflow (when the input is less than smallest int56 or
     * greater than largest int56).
     *
     * Counterpart to Solidity's `int56` operator.
     *
     * Requirements:
     *
     * - input must fit into 56 bits
     *
     * _Available since v4.7._
     */
    function toInt56(int256 value) internal pure returns (int56 downcasted) {
        downcasted = int56(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 56 bits");
    }

    /**
     * @dev Returns the downcasted int48 from int256, reverting on
     * overflow (when the input is less than smallest int48 or
     * greater than largest int48).
     *
     * Counterpart to Solidity's `int48` operator.
     *
     * Requirements:
     *
     * - input must fit into 48 bits
     *
     * _Available since v4.7._
     */
    function toInt48(int256 value) internal pure returns (int48 downcasted) {
        downcasted = int48(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 48 bits");
    }

    /**
     * @dev Returns the downcasted int40 from int256, reverting on
     * overflow (when the input is less than smallest int40 or
     * greater than largest int40).
     *
     * Counterpart to Solidity's `int40` operator.
     *
     * Requirements:
     *
     * - input must fit into 40 bits
     *
     * _Available since v4.7._
     */
    function toInt40(int256 value) internal pure returns (int40 downcasted) {
        downcasted = int40(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 40 bits");
    }

    /**
     * @dev Returns the downcasted int32 from int256, reverting on
     * overflow (when the input is less than smallest int32 or
     * greater than largest int32).
     *
     * Counterpart to Solidity's `int32` operator.
     *
     * Requirements:
     *
     * - input must fit into 32 bits
     *
     * _Available since v3.1._
     */
    function toInt32(int256 value) internal pure returns (int32 downcasted) {
        downcasted = int32(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 32 bits");
    }

    /**
     * @dev Returns the downcasted int24 from int256, reverting on
     * overflow (when the input is less than smallest int24 or
     * greater than largest int24).
     *
     * Counterpart to Solidity's `int24` operator.
     *
     * Requirements:
     *
     * - input must fit into 24 bits
     *
     * _Available since v4.7._
     */
    function toInt24(int256 value) internal pure returns (int24 downcasted) {
        downcasted = int24(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 24 bits");
    }

    /**
     * @dev Returns the downcasted int16 from int256, reverting on
     * overflow (when the input is less than smallest int16 or
     * greater than largest int16).
     *
     * Counterpart to Solidity's `int16` operator.
     *
     * Requirements:
     *
     * - input must fit into 16 bits
     *
     * _Available since v3.1._
     */
    function toInt16(int256 value) internal pure returns (int16 downcasted) {
        downcasted = int16(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 16 bits");
    }

    /**
     * @dev Returns the downcasted int8 from int256, reverting on
     * overflow (when the input is less than smallest int8 or
     * greater than largest int8).
     *
     * Counterpart to Solidity's `int8` operator.
     *
     * Requirements:
     *
     * - input must fit into 8 bits
     *
     * _Available since v3.1._
     */
    function toInt8(int256 value) internal pure returns (int8 downcasted) {
        downcasted = int8(value);
        require(downcasted == value, "SafeCast: value doesn't fit in 8 bits");
    }

    /**
     * @dev Converts an unsigned uint256 into a signed int256.
     *
     * Requirements:
     *
     * - input must be less than or equal to maxInt256.
     *
     * _Available since v3.0._
     */
    function toInt256(uint256 value) internal pure returns (int256) {
        // Note: Unsafe cast below is okay because `type(int256).max` is guaranteed to be positive
        require(value <= uint256(type(int256).max), "SafeCast: value doesn't fit in an int256");
        return int256(value);
    }
}


// --- File: @openzeppelin/contracts-upgradeable/access/IAccessControlUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts v4.4.1 (access/IAccessControl.sol)

pragma solidity ^0.8.0;

/**
 * @dev External interface of AccessControl declared to support ERC165 detection.
 */
interface IAccessControlUpgradeable {
    /**
     * @dev Emitted when `newAdminRole` is set as ``role``'s admin role, replacing `previousAdminRole`
     *
     * `DEFAULT_ADMIN_ROLE` is the starting admin for all roles, despite
     * {RoleAdminChanged} not being emitted signaling this.
     *
     * _Available since v3.1._
     */
    event RoleAdminChanged(bytes32 indexed role, bytes32 indexed previousAdminRole, bytes32 indexed newAdminRole);

    /**
     * @dev Emitted when `account` is granted `role`.
     *
     * `sender` is the account that originated the contract call, an admin role
     * bearer except when using {AccessControl-_setupRole}.
     */
    event RoleGranted(bytes32 indexed role, address indexed account, address indexed sender);

    /**
     * @dev Emitted when `account` is revoked `role`.
     *
     * `sender` is the account that originated the contract call:
     *   - if using `revokeRole`, it is the admin role bearer
     *   - if using `renounceRole`, it is the role bearer (i.e. `account`)
     */
    event RoleRevoked(bytes32 indexed role, address indexed account, address indexed sender);

    /**
     * @dev Returns `true` if `account` has been granted `role`.
     */
    function hasRole(bytes32 role, address account) external view returns (bool);

    /**
     * @dev Returns the admin role that controls `role`. See {grantRole} and
     * {revokeRole}.
     *
     * To change a role's admin, use {AccessControl-_setRoleAdmin}.
     */
    function getRoleAdmin(bytes32 role) external view returns (bytes32);

    /**
     * @dev Grants `role` to `account`.
     *
     * If `account` had not been already granted `role`, emits a {RoleGranted}
     * event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     */
    function grantRole(bytes32 role, address account) external;

    /**
     * @dev Revokes `role` from `account`.
     *
     * If `account` had been granted `role`, emits a {RoleRevoked} event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     */
    function revokeRole(bytes32 role, address account) external;

    /**
     * @dev Revokes `role` from the calling account.
     *
     * Roles are often managed via {grantRole} and {revokeRole}: this function's
     * purpose is to provide a mechanism for accounts to lose their privileges
     * if they are compromised (such as when a trusted device is misplaced).
     *
     * If the calling account had been granted `role`, emits a {RoleRevoked}
     * event.
     *
     * Requirements:
     *
     * - the caller must be `account`.
     */
    function renounceRole(bytes32 role, address account) external;
}


// --- File: contracts/SupplyControl.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { AccessControlDefaultAdminRulesUpgradeable } from "@openzeppelin/contracts-upgradeable/access/AccessControlDefaultAdminRulesUpgradeable.sol";
import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import { IAccessControl } from "@openzeppelin/contracts/access/IAccessControl.sol";
import { EnumerableSet } from "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import { DoubleEndedQueue } from "@openzeppelin/contracts/utils/structs/DoubleEndedQueue.sol";
import { PaxosBaseAbstract } from "./lib/PaxosBaseAbstract.sol";
import { RateLimit } from "./lib/RateLimit.sol";

/**
 * @title SupplyControl
 * @dev control the token supply. The `SUPPLY_CONTROLLER_MANAGER_ROLE` role is responsible for managing
 * addresses with the `SUPPLY_CONTROLLER_ROLE`, referred to as supplyControllers. Only supplyControllers can
 * mint and burn tokens. SupplyControllers can optionally have rate limits to limit how many tokens can be
 * minted over a given time frame.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract SupplyControl is AccessControlDefaultAdminRulesUpgradeable, UUPSUpgradeable {
    using EnumerableSet for EnumerableSet.AddressSet;
    // Access control roles
    // keccak256("SUPPLY_CONTROLLER_MANAGER_ROLE")
    // Can add, update, and remove `SupplyController`s
    bytes32 public constant SUPPLY_CONTROLLER_MANAGER_ROLE =
        0x5d3e9f1ecbcdad7b0da30e7d29c9eddaef83a4502dafe3d2dd85cfdb12e4af10;
    // keccak256("SUPPLY_CONTROLLER_ROLE")
    // Can mint/burn tokens
    bytes32 public constant SUPPLY_CONTROLLER_ROLE = 0x9c00d6f280439b1dfa4da90321e0a3f3c2e87280f4d07fea9fa43ff2cf02df2b;
    // keccak256("TOKEN_CONTRACT_ROLE")
    // Tracks the token contract to protect functions which impact rate limits
    bytes32 public constant TOKEN_CONTRACT_ROLE = 0xd32fd1ee5f4f111da6f27444787e5200ec57a8849509c00ef2998467052b32a3;

    // SUPPLY CONTROL DATA
    mapping(address => SupplyController) internal supplyControllerMap;

    //Used to get all supply controllers
    EnumerableSet.AddressSet internal supplyControllerSet;

    uint256[35] private __gap_SC; // solhint-disable-line var-name-mixedcase

    /**
     * @dev Struct defines a supply controller. Different supply controllers can have different rules.
     * @param rateLimit Contract which handles rate limit logic
     * @param mintAddressWhitelist Addresses the {SupplyController} can mint to
     * @param allowAnyMintAndBurnAddress If true, allows the supply controller to mint to and burn from any address
     */
    struct SupplyController {
        RateLimit.Storage rateLimitStorage;           // 96 bytes (3 uint256s)
        EnumerableSet.AddressSet mintAddressWhitelist; // 32 bytes (mapping storage pointer)
        bool allowAnyMintAndBurnAddress;              // 1 byte
        // Total: 129 bytes across multiple 32-byte slots
    }

    /**
     * @dev Struct defines the configuration needed when creating a new supply controller.
     * @param newSupplyController Address of the new supply controller
     * @param limitConfig Limit configuration
     * @param mintAddressWhitelist Addresses the supply controller can mint to
     * @param allowAnyMintAndBurnAddress If true, allows the supply controller to mint to and burn from any address
     */
    struct SupplyControllerInitialization {
        address newSupplyController;      // 20 bytes
        RateLimit.LimitConfig limitConfig; // 64 bytes (2 uint256s)
        address[] mintAddressWhitelist;   // dynamic array (32 bytes + length + data)
        bool allowAnyMintAndBurnAddress;  // 1 byte
        // Total: 117+ bytes across multiple 32-byte slots (dynamic due to array)
    }

    /**
     * @dev Emitted when {addSupplyController} is called.
     * @param newSupplyController Address of the new supply controller
     * @param limitCapacity Max amount for the rate limit. Checked in `_checkCurrentPeriodAmount`
     * @param refillPerSecond Amount to add to limit each second up to the `limitCapacity`
     * @param mintAddressWhitelist Addresses the supply controller can mint to
     * @param allowAnyMintAndBurnAddress If true, allows the supply controller to mint to and burn from any address
     */
    event SupplyControllerAdded(
        address indexed newSupplyController,
        uint256 limitCapacity,
        uint256 refillPerSecond,
        address[] mintAddressWhitelist,
        bool allowAnyMintAndBurnAddress
    );

    /**
     * @dev Emitted when {removeSupplyController} is called.
     * @param oldSupplyController The old supply controller address
     */
    event SupplyControllerRemoved(address indexed oldSupplyController);

    /**
     * @dev Emitted when limit configuration is updated for `supplyController`.
     * Occurs when {updateLimitConfig} is called.
     * @param supplyController Supply controller address
     * @param newLimitConfig New limit configuration
     * @param oldLimitConfig Old limit configuration
     */
    event LimitConfigUpdated(
        address indexed supplyController,
        RateLimit.LimitConfig newLimitConfig,
        RateLimit.LimitConfig oldLimitConfig
    );

    /**
     * @dev Emitted when `allowAnyMintAndBurnAddress` is updated for `supplyController`.
     * Occurs when {updateAllowAnyMintAndBurnAddress} is called.
     * @param supplyController Supply controller address
     * @param newAllowAnyMintAndBurnAddress New allow config
     * @param oldAllowAnyMintAndBurnAddress Old allow config
     */
    event AllowAnyMintAndBurnAddressUpdated(
        address indexed supplyController,
        bool newAllowAnyMintAndBurnAddress,
        bool oldAllowAnyMintAndBurnAddress
    );

    /**
     * @dev Emitted when `mintAddress` is added to `mintAddressWhitelist` in `supplyController`.
     * Occurs when {addMintAddressToWhitelist} is called
     * @param supplyController Supply controller address
     * @param mintAddress New address which can be minted to
     */
    event MintAddressAddedToWhitelist(address indexed supplyController, address indexed mintAddress);

    /**
     * @dev Emitted when `mintAddress` is removed from `mintAddressWhitelist` in `supplyController`.
     * Occurs when {removeMintAddressFromWhitelist} is called
     * @param supplyController Supply controller address
     * @param mintAddress Address which can no longer be minted to
     */
    event MintAddressRemovedFromWhitelist(address indexed supplyController, address indexed mintAddress);

    error AccountMissingSupplyControllerRole(address account);
    error AccountAlreadyHasSupplyControllerRole(address account);
    error CannotMintToAddress(address supplyController, address mintToAddress);
    error CannotBurnFromAddress(address supplyController, address burnFromAddress);
    error CannotAddDuplicateAddress(address addressToAdd);
    error CannotRemoveNonExistantAddress(address addressToRemove);
    error ZeroAddress();

    /**
     * @dev Modifier which checks that the specified `supplyController` address has the SUPPLY_CONTROLLER_ROLE
     * @param supplyController Supply controller address
     */
    modifier onlySupplyController(address supplyController) {
        if (!hasRole(SUPPLY_CONTROLLER_ROLE, supplyController)) {
            revert AccountMissingSupplyControllerRole(supplyController);
        }
        _;
    }

    /**
     * @dev Modifier which checks that the specified `supplyController` address does not have the SUPPLY_CONTROLLER_ROLE
     * @param supplyController Supply controller address
     */
    modifier notSupplyController(address supplyController) {
        if (hasRole(SUPPLY_CONTROLLER_ROLE, supplyController)) {
            revert AccountAlreadyHasSupplyControllerRole(supplyController);
        }
        _;
    }

    /**
     * @dev Modifier to check for zero address.
     */
    modifier isNonZeroAddress(address addr) {
        if (addr == address(0)) {
            revert ZeroAddress();
        }
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @dev Initializer for SupplyControl.
     * Proper order of setting up the contracts:
     *  1. Deploy/reinitialize PaxosToken
     *  2. Deploy SupplyControl with `SupplyControllerInitialization` config
     *  3. Set SupplyControl address in PaxosToken via `setSupplyControl`
     * @param initialOwner Initial owner address
     * @param supplyControllerManager SupplyControllerManager address
     * @param tokenAddress Token contract address
     * @param scInitializationConfig Configuration to initialize a list of supply controllers
     */
    function initialize(
        address initialOwner,
        address supplyControllerManager,
        address tokenAddress,
        SupplyControllerInitialization[] calldata scInitializationConfig
    ) external initializer isNonZeroAddress(supplyControllerManager) isNonZeroAddress(tokenAddress) {
        __AccessControlDefaultAdminRules_init(3 hours, initialOwner);
        __UUPSUpgradeable_init();
        _grantRole(SUPPLY_CONTROLLER_MANAGER_ROLE, supplyControllerManager);
        _grantRole(TOKEN_CONTRACT_ROLE, tokenAddress);
        for (uint256 i = 0; i < scInitializationConfig.length; ) {
            _addSupplyController(scInitializationConfig[i]);
            unchecked {
                i++;
            }
        }
    }

    /**
     * @dev Adds a new supply controller which can be used to control the supply of a token.
     * Can be called externally by the `SUPPLY_CONTROLLER_MANAGER_ROLE`.
     * @param newSupplyController Address of the new supply controller
     * @param limitCapacity Max amount for the rate limit.
     * @param refillPerSecond Amount to add to limit each second up to the `limitCapacity`
     * @param mintAddressWhitelist Addresses the supply controller can mint to
     * @param allowAnyMintAndBurnAddress If true, allows the supply controller to mint to and burn from any address
     */
    function addSupplyController(
        address newSupplyController,
        uint256 limitCapacity,
        uint256 refillPerSecond,
        address[] memory mintAddressWhitelist,
        bool allowAnyMintAndBurnAddress
    ) external onlyRole(SUPPLY_CONTROLLER_MANAGER_ROLE) {
        RateLimit.LimitConfig memory limitConfig = RateLimit.LimitConfig(limitCapacity, refillPerSecond);
        SupplyControllerInitialization memory scInitializationConfig = SupplyControllerInitialization(
            newSupplyController,
            limitConfig,
            mintAddressWhitelist,
            allowAnyMintAndBurnAddress
        );
        _addSupplyController(scInitializationConfig);
    }

    /**
     * @dev Removes `oldSupplyController`
     * @param oldSupplyController The old supply controller address
     */
    function removeSupplyController(
        address oldSupplyController
    ) external onlyRole(SUPPLY_CONTROLLER_MANAGER_ROLE) onlySupplyController(oldSupplyController) {
        _revokeRole(SUPPLY_CONTROLLER_ROLE, oldSupplyController);
        SupplyController storage supplyController = supplyControllerMap[oldSupplyController];
        _removeAddressSet(supplyController.mintAddressWhitelist);
        EnumerableSet.remove(supplyControllerSet, oldSupplyController);
        delete supplyControllerMap[oldSupplyController];
        emit SupplyControllerRemoved(oldSupplyController);
    }

    /**
     * Update limit configuration
     * @param supplyController_ Supply controller address.
     * @param limitCapacity Max amount for the rate limit
     * @param refillPerSecond Amount to add to limit each second up to the `limitCapacity`
     */
    function updateLimitConfig(
        address supplyController_,
        uint256 limitCapacity,
        uint256 refillPerSecond
    ) external onlyRole(SUPPLY_CONTROLLER_MANAGER_ROLE) onlySupplyController(supplyController_) {
        RateLimit.LimitConfig memory limitConfig = RateLimit.LimitConfig(limitCapacity, refillPerSecond);
        SupplyController storage supplyController = supplyControllerMap[supplyController_];
        RateLimit.LimitConfig memory oldLimitConfig = supplyController.rateLimitStorage.limitConfig;
        supplyController.rateLimitStorage.limitConfig = limitConfig;
        emit LimitConfigUpdated(supplyController_, limitConfig, oldLimitConfig);
    }

    function updateAllowAnyMintAndBurnAddress(
        address supplyController_,
        bool allowAnyMintAndBurnAddress
    ) external onlyRole(SUPPLY_CONTROLLER_MANAGER_ROLE) onlySupplyController(supplyController_) {
        SupplyController storage supplyController = supplyControllerMap[supplyController_];
        bool oldAllowValue = supplyController.allowAnyMintAndBurnAddress;
        supplyController.allowAnyMintAndBurnAddress = allowAnyMintAndBurnAddress;
        emit AllowAnyMintAndBurnAddressUpdated(supplyController_, allowAnyMintAndBurnAddress, oldAllowValue);
    }

    /**
     * @dev Adds `mintAddress` to `mintAddressWhitelist` in `supplyController`.
     * @param supplyController_ Supply controller address
     * @param mintAddress Address which can be minted to
     */
    function addMintAddressToWhitelist(
        address supplyController_,
        address mintAddress
    ) external onlyRole(SUPPLY_CONTROLLER_MANAGER_ROLE) onlySupplyController(supplyController_) {
        SupplyController storage supplyController = supplyControllerMap[supplyController_];
        if (EnumerableSet.contains(supplyController.mintAddressWhitelist, mintAddress)) {
            revert CannotAddDuplicateAddress(mintAddress);
        }
        EnumerableSet.add(supplyController.mintAddressWhitelist, mintAddress);
        emit MintAddressAddedToWhitelist(supplyController_, mintAddress);
    }

    /**
     * @dev Removes `mintAddress` from `mintAddressWhitelist` in `supplyController`.
     * @param supplyController_ Supply controller address
     * @param mintAddress Address which can no longer be minted to
     */
    function removeMintAddressFromWhitelist(
        address supplyController_,
        address mintAddress
    ) external onlyRole(SUPPLY_CONTROLLER_MANAGER_ROLE) onlySupplyController(supplyController_) {
        SupplyController storage supplyController = supplyControllerMap[supplyController_];
        if (!EnumerableSet.contains(supplyController.mintAddressWhitelist, mintAddress)) {
            revert CannotRemoveNonExistantAddress(mintAddress);
        }

        EnumerableSet.remove(supplyController.mintAddressWhitelist, mintAddress);
        emit MintAddressRemovedFromWhitelist(supplyController_, mintAddress);
    }

    /**
     * @dev Gets supply controller configuration
     * @param supplyController_ Supply controller address
     */
    function getSupplyControllerConfig(
        address supplyController_
    )
        external
        view
        onlySupplyController(supplyController_)
        returns (
            RateLimit.LimitConfig memory limitConfig,
            address[] memory mintAddressWhitelist,
            bool allowAnyMintAndBurnAddress
        )
    {
        SupplyController storage supplyController = supplyControllerMap[supplyController_];
        RateLimit.LimitConfig memory limitConfig_ = supplyController.rateLimitStorage.limitConfig;
        address[] memory mintAddressWhitelist_ = EnumerableSet.values(
            supplyControllerMap[supplyController_].mintAddressWhitelist
        );
        return (limitConfig_, mintAddressWhitelist_, supplyController.allowAnyMintAndBurnAddress);
    }

    /**
     * @dev Gets all supply controller addresses
     */
    function getAllSupplyControllerAddresses() external view returns (address[] memory) {
        return EnumerableSet.values(supplyControllerSet);
    }

    /**
     * @dev Get remaining amount which can be minted at `timestamp`
     * @param supplyController_ Supply controller address
     * @param timestamp Time to check remaining amount for
     */
    function getRemainingMintAmount(
        address supplyController_,
        uint256 timestamp
    ) external view onlySupplyController(supplyController_) returns (uint256) {
        SupplyController storage supplyController = supplyControllerMap[supplyController_];
        RateLimit.Storage storage limitStorage = supplyController.rateLimitStorage;
        return RateLimit.getRemainingAmount(timestamp, limitStorage);
    }

    /**
     * @dev Function which checks that `mintToAddress` is in the whitelisted map for msg.sender
     * and the amount does not exceed the rate limit
     * @param mintToAddress Mint to address
     * @param amount Amount to check
     * @param sender Supply controller address
     */
    function canMintToAddress(
        address mintToAddress,
        uint256 amount,
        address sender
    ) external onlySupplyController(sender) onlyRole(TOKEN_CONTRACT_ROLE) {
        SupplyController storage supplyController = supplyControllerMap[sender];
        if (
            !supplyController.allowAnyMintAndBurnAddress &&
            !EnumerableSet.contains(supplyController.mintAddressWhitelist, mintToAddress)
        ) {
            revert CannotMintToAddress(sender, mintToAddress);
        }
        RateLimit.Storage storage limitStorage = supplyController.rateLimitStorage;
        RateLimit.checkNewEvent(block.timestamp, amount, limitStorage);
    }

    /**
     * @dev Function which checks that `burnFromAddress` is the 'sender' or that the 'sender' is allowed to burn
     * from any address.
     * Also checks that the `sender` is a supply controller since only a supply controller can burn tokens.
     * @param burnFromAddress Burn from address
     * @param sender Supply controller address
     */
    function canBurnFromAddress(address burnFromAddress, address sender) external view onlySupplyController(sender) {
        SupplyController storage supplyController = supplyControllerMap[sender];
        if (!supplyController.allowAnyMintAndBurnAddress && sender != burnFromAddress) {
            revert CannotBurnFromAddress(sender, burnFromAddress);
        }
    }

    /**
     * @dev Adds a new supply controller which can be used to control the supply of a token.
     * Can only be called internally.
     * @param scInitializationConfig Configuration to setup a new supply controller
     */
    function _addSupplyController(
        SupplyControllerInitialization memory scInitializationConfig
    )
        internal
        notSupplyController(scInitializationConfig.newSupplyController)
        isNonZeroAddress(scInitializationConfig.newSupplyController)
    {
        SupplyController storage supplyController = supplyControllerMap[scInitializationConfig.newSupplyController];
        supplyController.rateLimitStorage.limitConfig = scInitializationConfig.limitConfig;
        supplyController.allowAnyMintAndBurnAddress = scInitializationConfig.allowAnyMintAndBurnAddress;
        _addressArrayToSet(scInitializationConfig.mintAddressWhitelist, supplyController.mintAddressWhitelist);
        _grantRole(SUPPLY_CONTROLLER_ROLE, scInitializationConfig.newSupplyController);
        EnumerableSet.add(supplyControllerSet, scInitializationConfig.newSupplyController);
        emit SupplyControllerAdded(
            scInitializationConfig.newSupplyController,
            scInitializationConfig.limitConfig.limitCapacity,
            scInitializationConfig.limitConfig.refillPerSecond,
            scInitializationConfig.mintAddressWhitelist,
            scInitializationConfig.allowAnyMintAndBurnAddress
        );
    }

    /**
     * @dev required by the OZ UUPS module to authorize an upgrade
     * of the contract. Restricted to DEFAULT_ADMIN_ROLE.
     */
    function _authorizeUpgrade(address) internal override onlyRole(DEFAULT_ADMIN_ROLE) {} // solhint-disable-line no-empty-blocks

    /**
     * @dev Helper function for setting `mintAddressWhitelist`
     * @param addressArray Array containing mint addresses
     * @param addressSet Set which addresses should be added to
     */
    function _addressArrayToSet(address[] memory addressArray, EnumerableSet.AddressSet storage addressSet) private {
        for (uint256 i = 0; i < addressArray.length; ) {
            EnumerableSet.add(addressSet, addressArray[i]);
            unchecked {
                i++;
            }
        }
    }

    /**
     * @dev Helper function for removing all addresses from `mintAddressWhitelist`
     * Removes elements in reverse order to reduce array reordering and improve gas efficiency
     * @param addressSet Set of addresses
     */
    function _removeAddressSet(EnumerableSet.AddressSet storage addressSet) private {
        uint256 length = EnumerableSet.length(addressSet);
        for (uint256 i = length; i > 0; ) {
            unchecked {
                i--;
            }
            EnumerableSet.remove(addressSet, EnumerableSet.at(addressSet, i));
        }
    }
}


// --- File: contracts/ClaimableRewardsBase.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { BaseStorageV3 } from "./BaseStorageV3.sol";
import { PaxosBaseAbstract } from "./lib/PaxosBaseAbstract.sol";
import { AccessControlDefaultAdminRulesUpgradeable } from "@openzeppelin/contracts-upgradeable/access/AccessControlDefaultAdminRulesUpgradeable.sol";
import { ClaimableRewardsStorageV3 } from "./ClaimableRewardsStorageV3.sol";
import { ClaimableRewardsEvents } from "./ClaimableRewardsEvents.sol";
import { TokenAdminEvents } from "./TokenAdminEvents.sol";
import { SharesLib } from "./lib/SharesLib.sol";
import { MultiplierGrowthLib } from "./lib/MultiplierGrowthLib.sol";
import { StorageLib } from "./lib/StorageLib.sol";
import { Roles } from "./lib/Roles.sol";
import { EIP712 } from "./lib/EIP712.sol";

/**
 * @title ClaimableRewardsBase
 * @dev Base contract with shared business logic for all claimable rewards facets in diamond pattern
 *
 * ARCHITECTURE:
 * ============
 * This contract provides complex business logic for claimable rewards functionality:
 * - Claim reward functions (_claimIndividualRewards, _executeClaimAll, _claimRewards)
 * - Hierarchical balance update functions (_updatePayoutGroupBals)
 * - Period timing functions (_getCurrentPeriodNum, _getCurrentCheckpointNum, etc.)
 * - Multiplier projection functions (_getActiveMultiplier)
 *
 * STORAGE/LOGIC SEPARATION:
 * =========================
 * - BaseStorageV3: Storage declarations + accessor functions for BaseStorageV3 storage
 * - ClaimableRewardsStorageV3: Storage declarations + accessor functions for ClaimableRewardsStorageV3 storage
 * - StorageLib: Pure utility functions for type conversions (library)
 * - ClaimableRewardsBase (this): Complex business logic only
 *
 * This separation ensures:
 * 1. Storage accessor functions are close to their storage declarations (maintainability)
 * 2. Both main contract and facets can access the same storage accessors
 * 3. Complex business logic is centralized in base contract (testability)
 * 4. Diamond pattern facets have consistent storage layout via delegatecall
 *
 * DIAMOND PATTERN STORAGE ALIGNMENT:
 * ==================================
 * This contract inherits storage in the same order as the main contract to ensure
 * storage layout compatibility when facets are called via delegatecall:
 *
 * Storage Layout (shared between main contract and facets):
 * - BaseStorageV3 (slots 0-50): Core token storage with packed structs
 * - AccessControlDefaultAdminRulesUpgradeable (slots 51-251): Role management
 * - ClaimableRewardsStorageV3 (slots 252+): V3 claimable rewards storage
 *
 * Main contract:  BaseStorageV3 → AccessControl → ClaimableRewardsStorageV3
 * Facet (this):   BaseStorageV3 → AccessControl → ClaimableRewardsStorageV3 ✓ ALIGNED
 *
 * IMPORTANT: By inheriting AccessControl here, facets can call hasRole() internally
 * without external calls. All role state is shared through delegatecall context.
 *
 * IMPORTANT: V3 uses packed storage (balanceData, tokenAccountFlags) from BaseStorageV3,
 * while V2 BaseStorage variables (balances, frozen) remain for compatibility but are not used in V3.
 */
contract ClaimableRewardsBase is PaxosBaseAbstract, BaseStorageV3, AccessControlDefaultAdminRulesUpgradeable, ClaimableRewardsStorageV3, ClaimableRewardsEvents, TokenAdminEvents {
    // NOTE: Most errors are inherited from ClaimableRewardsErrors via ClaimableRewardsStorageV3
    // This includes: ClaimSourceNotSet, InsufficientClaimSourceBalance, etc.

    // Custom errors for ClaimableRewardsBase
    error InsufficientFunds();

    // EIP-712 version prefix used in signature verification
    bytes2 public constant EIP712_VERSION_PREFIX = hex"1901";

    // NOTE: AddressFrozen is inherited from PaxosBaseAbstract
    // This ensures both main contract and facets have access to the same error

    // ==================================================================================
    // PAXOSBASEABSTRACT IMPLEMENTATION
    // ==================================================================================
    // Implement abstract functions required by PaxosBaseAbstract inheritance

    /**
     * @dev See {PaxosBaseAbstract-_isPaused}
     * @return True if contract is paused
     */
    function _isPaused() internal view virtual override returns (bool) {
        return globalTransferSettings.paused;
    }

    /**
     * @dev See {PaxosBaseAbstract-_isAddrFrozen}
     * @param addr The address to check
     * @return True if address is frozen
     */
    function _isAddrFrozen(address addr) internal view virtual override returns (bool) {
        return _isFrozen(addr);
    }

    /**
     * @dev See {PaxosBaseAbstract-_approve}
     * @param owner The token owner
     * @param spender The address to approve
     * @param value The allowance amount
     */
    function _approve(address owner, address spender, uint256 value) internal virtual override {
        allowed[owner][spender] = value;
        emit Approval(owner, spender, value);
    }

    // NOTE: _transfer is implemented below in the TRANSFER FUNCTIONS section

    // ==================================================================================
    // EIP-712 DOMAIN SEPARATOR (with chain fork protection)
    // ==================================================================================

    /**
     * @notice EIP712 Domain Separator
     * @dev Returns domain separator, always recomputed to handle chain forks
     * @return The domain separator for EIP-712 signatures
     */
    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        return EIP712._makeDomainSeparator(name(), "1");
    }

    // ==================================================================================
    // CLAIM LOGIC AND HIERARCHICAL UPDATE FUNCTIONS
    // ==================================================================================

    // ============ AUTHORIZATION HELPER FUNCTIONS ============

    /**
     * @dev Check if caller is authorized as claimer (either the claimer or has CLAIM_OPERATOR_ROLE)
     * @param payoutGroupId The payout group ID
     * @return True if caller is authorized as claimer
     */
    function _isAuthorizedAsClaimer(uint32 payoutGroupId) internal view returns (bool) {
        bool isClaimer = payoutIdToClaimer[payoutGroupId] == msg.sender;
        return isClaimer || hasRole(Roles.CLAIM_OPERATOR_ROLE, msg.sender);
    }

    /**
     * @dev Check if caller is authorized as manager (either the manager or has CLAIM_ADMIN_ROLE)
     * @param payoutGroupId The payout group ID
     * @return True if caller is authorized as manager
     */
    function _isAuthorizedAsManager(uint32 payoutGroupId) internal view returns (bool) {
        bool isManager = payoutIdToManager[payoutGroupId] == msg.sender;
        return isManager || hasRole(Roles.CLAIM_ADMIN_ROLE, msg.sender);
    }

    /**
     * @dev Validate that addresses are not frozen (caller, account if provided, destination)
     * @param caller The caller address to check
     * @param account Optional account address to check (use address(0) to skip)
     * @param destination The destination address to check
     */
    function _validateNotFrozen(address caller, address account, address destination) internal view {
        if (_isFrozen(caller)) revert AddressFrozen();
        if (account != address(0) && _isFrozen(account)) revert AddressFrozen();
        if (_isFrozen(destination)) revert AddressFrozen();
    }

    /**
     * @dev Validate claim source address - shared by setClaimSource() and initialization
     * @param claimSource The address to validate as claim source
     */
    function _validateClaimSource(address claimSource) internal view {
        // Check registration first (most specific error), then zero address, then frozen
        TokenAccountData memory wallet = _getBalanceData(claimSource);
        if (wallet.payoutGroupId != 0) revert ClaimSourceCannotBeRegistered();
        if (claimSource == address(0)) revert ZeroAddress();
        if (_isFrozen(claimSource)) revert AddressFrozen();
    }

    /**
     * @dev Validate rate bounds - shared by setRateBoundsByAPR() and initialization
     * @param minRate Minimum APR bound
     * @param maxRate Maximum APR bound
     */
    function _validateRateBounds(uint256 minRate, uint256 maxRate) internal pure {
        if (minRate > maxRate) revert InvalidRateBounds();
    }

    /**
     * @dev Check if caller is the claimer OR manager for a payout group (without role checking)
     * @param payoutGroupId The payout group ID
     * @return True if caller is claimer or manager
     */
    function _isClaimerOrManager(uint32 payoutGroupId) internal view returns (bool) {
        bool isClaimer = payoutIdToClaimer[payoutGroupId] == msg.sender;
        bool isManager = payoutIdToManager[payoutGroupId] == msg.sender;
        return isClaimer || isManager;
    }

    // ==================================================================================
    // BUSINESS LOGIC FUNCTIONS
    // ==================================================================================
    // NOTE: Storage accessor functions are now in BaseStorageV3 and ClaimableRewardsStorageV3
    // for access by both PaxosTokenClaimableRewards and ClaimableRewardsBase.
    // This contract contains only complex business logic.

    // ============ CORE LOGIC FUNCTIONS ============

    /**
     * @dev Apply a signed delta to a uint64 value with underflow protection
     * @param current The current value
     * @param delta The signed change (can be positive or negative)
     * @return The new value after applying the delta (clamped to 0 if underflow)
     */
    function _applyDelta(uint64 current, int256 delta) private pure returns (uint64) {
        if (delta >= 0) {
            return current + StorageLib.toUint64Balance(uint256(delta));
        } else {
            uint64 decrease64 = StorageLib.toUint64Balance(uint256(-delta));
            return current >= decrease64 ? current - decrease64 : 0;
        }
    }

    /**
     * @dev Update payout group balance and shares (hierarchical update)
     * @dev Optimized to use single SSTORE by reading to memory, modifying, then writing back
     * OPTIMIZATION: Accepts pre-loaded payoutGroup to avoid redundant SLOAD when caller already has it
     * @param payoutGroupId The payout group ID
     * @param payoutGroup The payout group data (pre-loaded, will be modified)
     * @param balanceDelta The change in balance (can be negative)
     * @param sharesDelta The change in shares (can be negative)
     */
    function _updatePayoutGroupBals(uint32 payoutGroupId, PayoutGroupData memory payoutGroup, int256 balanceDelta, int256 sharesDelta) internal {
        // Work directly on passed struct - NO SLOAD needed

        // Update balance and shares using common delta logic
        payoutGroup.balance = _applyDelta(payoutGroup.balance, balanceDelta);
        payoutGroup.shares = _applyDelta(payoutGroup.shares, sharesDelta);

        // Write entire struct back (single SSTORE)
        payoutData[payoutGroupId] = payoutGroup;
    }


    // ============ SHARED CLAIM FUNCTIONS (used by both ClaimableRewardsFacet and PayoutGroupFacet) ============

    // NOTE: ERC20 events declared here (used by _transfer and _approve)
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /**
     * @dev Check if multiplier ID exists in mapping
     * @param multiplierId The multiplier ID to check
     * @return True if multiplier exists (has non-zero switchTimeMultiplier)
     */
    function _multiplierExists(uint32 multiplierId) internal view returns (bool) {
        return multiplierId > 0 && multiplierId < nextMultiplierId && multipliers[multiplierId].switchTimeMultiplier > 0;
    }

    /**
     * @dev Get the multiplier value at a specific target time
     * @param multiplierId The multiplier ID
     * @param targetTime The target timestamp to query
     * @return The multiplier value at the target time (12 decimals)
     */
    function _getMultiplierAtTime(uint32 multiplierId, uint256 targetTime) internal view returns (uint256) {
        // OPTIMIZATION: Load struct first to avoid duplicate SLOAD
        MultiplierData storage config = multipliers[multiplierId];

        // Check if multiplier exists (switchTimeMultiplier == 0 means deleted/nonexistent)
        if (config.switchTimeMultiplier == 0) {
            revert MultiplierIndexNotFound(multiplierId);
        }

        // OPTIMIZATION: Cache globalTransferSettings fields to avoid repeated field accesses
        uint256 maturityPeriod = globalTransferSettings.maturityPeriod;
        uint256 referenceTime = globalTransferSettings.referenceTime;

        // Check if there's a scheduled rate change
        uint40 switchTime = config.switchTime;
        uint40 afterRate = config.afterRate;

        // Determine which rate to use based on whether the scheduled rate change has occurred
        uint256 rateToUse;
        if (afterRate > 0 && targetTime >= switchTime) {
            // Rate change has occurred - use the new rate
            rateToUse = uint256(afterRate);
        } else {
            // Either no scheduled rate (afterRate == 0) or targetTime is before switchTime
            // In both cases, use beforeRate
            rateToUse = uint256(config.beforeRate);
        }

        // Use unified bidirectional projection - handles both forward and backward automatically
        // switchTimeMultiplier is the multiplier at switchTime, project to targetTime
        return MultiplierGrowthLib.projectMultiplier(
            uint256(config.switchTimeMultiplier),
            rateToUse,
            uint256(switchTime),
            targetTime,
            maturityPeriod,
            referenceTime
        );
    }

    /**
     * @dev Get the current active multiplier for a given ID
     * @dev This function now handles scheduled rate changes automatically
     * @param multiplierId The multiplier ID
     * @return The current multiplier value (12 decimals)
     */
    function _getActiveMultiplier(uint32 multiplierId) internal view returns (uint256) {
        return _getMultiplierAtTime(multiplierId, block.timestamp);
    }


    /**
     * @dev Internal function to claim individual account rewards (shares model)
     * @param account The account to claim for
     * @param destination The destination for rewards
     * @return The rewards claimed
     */
    function _claimIndividualRewards(address account, address destination) internal returns (uint256) {
        TokenAccountData memory wallet = _getBalanceData(account);
        return _claimIndividualRewardsWithData(account, wallet, destination);
    }

    /**
     * @dev Internal function to claim individual account rewards (shares model) - optimized version
     * @dev OPTIMIZATION: Accepts pre-loaded wallet data to avoid duplicate SLOAD
     * @param account The account to claim for
     * @param wallet The account's wallet data (pre-loaded by caller)
     * @param destination The destination for rewards
     */
    function _claimIndividualRewardsWithData(
        address account,
        TokenAccountData memory wallet,
        address destination
    ) internal returns (uint256) {
        if (wallet.payoutGroupId == 0) {
            return 0;
        }

        PayoutGroupData memory payoutGroup = payoutData[uint32(wallet.payoutGroupId)];
        uint32 multiplierId = uint32(payoutGroup.multiplierId);
        uint256 currentMultiplier = _getActiveMultiplier(multiplierId);

        // Handle claimAll detection using timestamps (monotonically non-decreasing)
        uint256 shares = SharesLib.handleClaimAllDetection(
            uint256(wallet.balance),
            uint256(wallet.shares),
            wallet.lastUpdateTime,
            payoutGroup.lastClaimAllTime,
            uint256(payoutGroup.lastClaimAllMultiplier)
        );

        // Calculate rewards up to "now"
        uint256 rewards = SharesLib.calcRewards(shares, currentMultiplier, uint256(wallet.balance));

        if (rewards == 0) {
            return 0;
        }

        // Reset shares to balance equivalent to fully clear rewards
        uint256 newShares = SharesLib.calcShares(uint256(wallet.balance), currentMultiplier);

        // Update wallet with new shares and current timestamp
        uint40 currentTime = uint40(block.timestamp);
        _setBalanceData(
            account,
            uint256(wallet.balance),
            newShares,
            uint256(wallet.payoutGroupId),
            currentTime
        );

        // Update hierarchical shares (shares decreased, so delta is negative)
        int256 sharesDelta = int256(newShares) - int256(shares);

        _updatePayoutGroupBals(wallet.payoutGroupId, payoutGroup, 0, sharesDelta);

        // Claim rewards to destination
        _claimRewards(destination, rewards);

        emit RewardsClaimed(account, wallet.payoutGroupId, destination, rewards);
        return rewards;
    }

    /**
     * @dev Internal function to execute claim all for a payout group (shares model)
     * @dev OPTIMIZATION: Load to memory, modify, write once to avoid repeat SLOADs
     * @param payoutGroupId The payout group ID
     * @param destination The destination for rewards
     * @return The total rewards claimed
     */
    function _executeClaimAll(uint32 payoutGroupId, address destination) internal returns (uint256) {
        // Check frozen status before any state changes, consistent with direct claim functions
        if (_isFrozen(destination)) revert AddressFrozen();

        // Load entire struct to memory to avoid warm SLOADs on field access
        PayoutGroupData memory payoutGroup = payoutData[payoutGroupId];
        uint32 multiplierId = uint32(payoutGroup.multiplierId);

        uint256 currentMultiplier = _getActiveMultiplier(multiplierId);

        uint256 groupBalance = uint256(payoutGroup.balance);
        uint256 groupShares = uint256(payoutGroup.shares);

        // Calculate rewards up to "now"
        uint256 groupRewards = SharesLib.calcRewards(groupShares, currentMultiplier, groupBalance);

        if (groupRewards == 0) {
            return 0;
        }

        // Reset shares and record claimAll event
        // This claims ALL rewards up to "now", so we reset the shares model
        payoutGroup.lastClaimAllTime = uint40(block.timestamp);
        payoutGroup.lastClaimAllMultiplier = StorageLib.toUint48Multiplier(currentMultiplier);

        uint256 newGroupShares = SharesLib.calcShares(groupBalance, currentMultiplier);
        payoutGroup.shares = StorageLib.toUint64Shares(newGroupShares);

        // Write entire struct back to storage (single SSTORE)
        payoutData[payoutGroupId] = payoutGroup;

        _claimRewards(destination, groupRewards);

        emit ClaimAllExecuted(payoutGroupId, msg.sender, destination, groupRewards);
        return groupRewards;
    }

    /**
     * @dev Internal function to claim rewards (transfer from claim source to destination)
     * @param destination The destination address
     * @param amount The amount to claim
     */
    function _claimRewards(address destination, uint256 amount) internal {
        // Check frozen status before early return, consistent with _transfer behavior
        if (_isFrozen(destination)) revert AddressFrozen();
        if (amount == 0) return;

        address claimSource = adminConfig.claimSource;
        if (claimSource == address(0)) revert ClaimSourceNotSet();
        if (_isFrozen(claimSource)) revert AddressFrozen();

        // Update claim source balance (simple path - claim source cannot be in payout group)
        TokenAccountData memory sourceData = _getBalanceData(claimSource);
        uint256 sourceBalance = uint256(sourceData.balance);
        if (sourceBalance < amount) revert InsufficientClaimSourceBalance(amount, sourceBalance);
        _setBalanceData(
            claimSource,
            sourceBalance - amount,
            0,
            0,
            0 // lastUpdateTime not needed for non-payout-group accounts
        );

        // Update destination balance (preserves existing rewards if in payout group)
        TokenAccountData memory destData = _getBalanceData(destination);
        uint256 newDestBalance = uint256(destData.balance) + amount;
        uint40 currentTime = uint40(block.timestamp);
        _updateWalletWithPayoutGroup(destination, destData, newDestBalance, currentTime);

        emit Transfer(claimSource, destination, amount);
    }


    // ============ TRANSFER FUNCTIONS ============
    // These functions handle ERC20 transfers with payout group and multiplier updates
    // Moved from main contract to allow facets (e.g., TokenExtensionsFacet) to call directly

    /**
     * @dev See {PaxosBaseAbstract-_transfer}
     * @dev Internal function to transfer balances from => to.
     * @dev Optimized for minimal SLOAD/SSTORE operations
     * @dev Marked virtual to allow main contract to override for multiple inheritance resolution
     * @param from address The address which you want to send tokens from
     * @param to address The address which you want to transfer to
     * @param value uint256 the amount of tokens to be transferred
     */
    function _transfer(address from, address to, uint256 value) internal virtual override {
        // Check for zero address - use inherited error from PaxosBaseAbstract
        if (to == address(0)) revert ZeroAddress();
        if (_isFrozen(to) || _isFrozen(from)) revert AddressFrozen();

        // Early exit for zero value transfers
        if (value == 0) {
            emit Transfer(from, to, value);
            return;
        }

        // Single SLOAD for both wallets (2 SLOAD total)
        TokenAccountData memory fromWallet = _getBalanceData(from);
        TokenAccountData memory toWallet = _getBalanceData(to);

        if (value > fromWallet.balance) revert InsufficientFunds();

        // Early exit for self-transfers (prevent double-write vulnerability)
        if (from == to) {
            emit Transfer(from, to, value);
            return;
        }

        // Calculate new balances
        uint256 newFromBalance;
        uint256 newToBalance;
        unchecked {
            newFromBalance = uint256(fromWallet.balance) - value;
            newToBalance = uint256(toWallet.balance) + value;
        }

        // OPTIMIZATION 1: No payout groups (most common case)
        if (fromWallet.payoutGroupId == 0 && toWallet.payoutGroupId == 0) {
            // Direct balance updates only - 2 SSTORE total
            _setBalanceData(from, newFromBalance, 0, 0, 0);
            _setBalanceData(to, newToBalance, 0, 0, 0);
            emit Transfer(from, to, value);
            return; // ACHIEVED: 2 SLOAD, 2 SSTORE
        }

        // OPTIMIZATION 2: Same payout group (net zero aggregation change)
        if (fromWallet.payoutGroupId == toWallet.payoutGroupId && fromWallet.payoutGroupId > 0) {
            // Get current multiplier for this group
            PayoutGroupData memory payoutGroup = payoutData[fromWallet.payoutGroupId];

            // Check if payout group is still active (multiplierId == 0 means deleted)
            // If deleted, fall through to normal path to cleanup both orphaned accounts
            if (payoutGroup.multiplierId == 0) {
                _transferWithDifferentPayouts(from, to, fromWallet, toWallet, newFromBalance, newToBalance);
                emit Transfer(from, to, value);
                return;
            }

            uint256 currentMultiplier = _getActiveMultiplier(payoutGroup.multiplierId);
            uint40 currentTime = uint40(block.timestamp);

            // Update FROM and TO balance data with shares - delegate to helper
            _updateWalletSharesForTransfer(from, fromWallet, newFromBalance, payoutGroup, currentMultiplier, currentTime);
            _updateWalletSharesForTransfer(to, toWallet, newToBalance, payoutGroup, currentMultiplier, currentTime);

            // CRITICAL OPTIMIZATION: Skip aggregation updates!
            // When both accounts have same payout group, the net change is zero (shares cancel out)

            emit Transfer(from, to, value);
            return; // ACHIEVED: 4 SLOAD, 2 SSTORE
        }

        // OPTIMIZATION 3: Different payout groups or mixed scenarios
        _transferWithDifferentPayouts(from, to, fromWallet, toWallet, newFromBalance, newToBalance);
        emit Transfer(from, to, value);
    }

    /**
     * @dev Handle transfers between different payout addresses or mixed scenarios
     * @dev Optimized for minimal SLOAD/SSTORE operations with shares-based model
     */
    function _transferWithDifferentPayouts(
        address from,
        address to,
        TokenAccountData memory fromWallet,
        TokenAccountData memory toWallet,
        uint256 newFromBalance,
        uint256 newToBalance
    ) internal {
        uint40 currentTime = uint40(block.timestamp);

        // Update both wallets with payout group tracking
        _updateWalletWithPayoutGroup(from, fromWallet, newFromBalance, currentTime);
        _updateWalletWithPayoutGroup(to, toWallet, newToBalance, currentTime);
    }

    /**
     * @dev Update wallet with payout group (extracted to reduce stack depth)
     * @dev Handles claimAll detection and shares update for a single wallet
     * @param account The account address
     * @param accountData The account wallet data
     * @param newBalance The new balance
     * @param currentTime The current timestamp (pre-computed by caller to avoid redundant SLOAD)
     */
    function _updateWalletWithPayoutGroup(
        address account,
        TokenAccountData memory accountData,
        uint256 newBalance,
        uint40 currentTime
    ) internal {
        if (accountData.payoutGroupId > 0) {
            PayoutGroupData memory payoutGroup = payoutData[accountData.payoutGroupId];

            // Check if payout group is still active (multiplierId == 0 means deleted)
            if (payoutGroup.multiplierId == 0) {
                // Orphaned account - use cleanup function to clear invalid payout reference
                // This allows transfers to succeed even after payout group deletion
                _processWalletChangeWithCleanup(account, accountData, newBalance);
                return;
            }
            uint256 multiplier = _getActiveMultiplier(payoutGroup.multiplierId);

            // Handle claimAll detection using timestamps (monotonically non-decreasing)
            uint256 shares = SharesLib.handleClaimAllDetection(
                uint256(accountData.balance),
                uint256(accountData.shares),
                accountData.lastUpdateTime,
                payoutGroup.lastClaimAllTime,
                uint256(payoutGroup.lastClaimAllMultiplier)
            );

            // Update shares for new balance
            uint256 newShares = SharesLib.updateSharesWithRewardPreservation(
                uint256(accountData.balance), newBalance, shares, multiplier
            );

            _setBalanceData(
                account,
                newBalance,
                newShares,
                uint256(accountData.payoutGroupId),
                currentTime
            );

            // Update hierarchical shares
            int256 balanceDelta = int256(newBalance) - int256(uint256(accountData.balance));
            int256 sharesDelta = SharesLib.calcSharesDelta(balanceDelta, multiplier);
            _updatePayoutGroupBals(accountData.payoutGroupId, payoutGroup, balanceDelta, sharesDelta);
        } else {
            _setBalanceData(account, newBalance, 0, 0, 0);
        }
    }

    /**
     * @dev Process wallet change with cleanup of invalid payout assignment
     * Clears the invalid payout group reference from the wallet
     * @param accountAddr The account address
     * @param wallet The current wallet data
     * @param newBalance The new balance amount
     */
    function _processWalletChangeWithCleanup(
        address accountAddr,
        TokenAccountData memory wallet,
        uint256 newBalance
    ) internal {
        if (uint256(wallet.balance) == newBalance) return; // Early exit for no-change

        // Clear the invalid payout assignment completely (shares=0, groupId=0, periodNum=0)
        _setBalanceData(accountAddr, newBalance, 0, 0, 0);
    }

    /**
     * @dev Update wallet shares for transfer within same payout group (extracted to reduce stack depth)
     * @param account The account address
     * @param accountData The account data
     * @param newBalance The new balance
     * @param payoutGroup The payout group data
     * @param currentMultiplier The current multiplier
     * @param currentTime The current timestamp (pre-computed by caller to avoid redundant SLOAD)
     * @return newShares The updated shares
     */
    function _updateWalletSharesForTransfer(
        address account,
        TokenAccountData memory accountData,
        uint256 newBalance,
        PayoutGroupData memory payoutGroup,
        uint256 currentMultiplier,
        uint40 currentTime
    ) internal returns (uint256 newShares) {
        // Handle claimAll detection using timestamps (monotonically non-decreasing)
        uint256 shares = SharesLib.handleClaimAllDetection(
            uint256(accountData.balance),
            uint256(accountData.shares),
            accountData.lastUpdateTime,
            payoutGroup.lastClaimAllTime,
            uint256(payoutGroup.lastClaimAllMultiplier)
        );

        // Update shares for new balance
        newShares = SharesLib.updateSharesWithRewardPreservation(
            uint256(accountData.balance), newBalance, shares, currentMultiplier
        );

        _setBalanceData(
            account,
            newBalance,
            newShares,
            uint256(accountData.payoutGroupId),
            currentTime
        );
    }

    /**
     * @dev Get the current effective rate for a multiplier (view function)
     * @dev Returns afterRate if the switchTime has passed, otherwise beforeRate
     * @param multData The multiplier data
     * @return The current effective rate (10 decimals APR)
     */
    function _getCurrentEffectiveRate(MultiplierData storage multData) internal view returns (uint256) {
        if (multData.switchTime <= block.timestamp && multData.afterRate > 0) {
            return uint256(multData.afterRate);
        }
        return uint256(multData.beforeRate);
    }

}


// --- File: @openzeppelin/contracts-upgradeable/utils/AddressUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/Address.sol)

pragma solidity ^0.8.1;

/**
 * @dev Collection of functions related to the address type
 */
library AddressUpgradeable {
    /**
     * @dev Returns true if `account` is a contract.
     *
     * [IMPORTANT]
     * ====
     * It is unsafe to assume that an address for which this function returns
     * false is an externally-owned account (EOA) and not a contract.
     *
     * Among others, `isContract` will return false for the following
     * types of addresses:
     *
     *  - an externally-owned account
     *  - a contract in construction
     *  - an address where a contract will be created
     *  - an address where a contract lived, but was destroyed
     *
     * Furthermore, `isContract` will also return true if the target contract within
     * the same transaction is already scheduled for destruction by `SELFDESTRUCT`,
     * which only has an effect at the end of a transaction.
     * ====
     *
     * [IMPORTANT]
     * ====
     * You shouldn't rely on `isContract` to protect against flash loan attacks!
     *
     * Preventing calls from contracts is highly discouraged. It breaks composability, breaks support for smart wallets
     * like Gnosis Safe, and does not provide security since it can be circumvented by calling from a contract
     * constructor.
     * ====
     */
    function isContract(address account) internal view returns (bool) {
        // This method relies on extcodesize/address.code.length, which returns 0
        // for contracts in construction, since the code is only stored at the end
        // of the constructor execution.

        return account.code.length > 0;
    }

    /**
     * @dev Replacement for Solidity's `transfer`: sends `amount` wei to
     * `recipient`, forwarding all available gas and reverting on errors.
     *
     * https://eips.ethereum.org/EIPS/eip-1884[EIP1884] increases the gas cost
     * of certain opcodes, possibly making contracts go over the 2300 gas limit
     * imposed by `transfer`, making them unable to receive funds via
     * `transfer`. {sendValue} removes this limitation.
     *
     * https://consensys.net/diligence/blog/2019/09/stop-using-soliditys-transfer-now/[Learn more].
     *
     * IMPORTANT: because control is transferred to `recipient`, care must be
     * taken to not create reentrancy vulnerabilities. Consider using
     * {ReentrancyGuard} or the
     * https://solidity.readthedocs.io/en/v0.8.0/security-considerations.html#use-the-checks-effects-interactions-pattern[checks-effects-interactions pattern].
     */
    function sendValue(address payable recipient, uint256 amount) internal {
        require(address(this).balance >= amount, "Address: insufficient balance");

        (bool success, ) = recipient.call{value: amount}("");
        require(success, "Address: unable to send value, recipient may have reverted");
    }

    /**
     * @dev Performs a Solidity function call using a low level `call`. A
     * plain `call` is an unsafe replacement for a function call: use this
     * function instead.
     *
     * If `target` reverts with a revert reason, it is bubbled up by this
     * function (like regular Solidity function calls).
     *
     * Returns the raw returned data. To convert to the expected return value,
     * use https://solidity.readthedocs.io/en/latest/units-and-global-variables.html?highlight=abi.decode#abi-encoding-and-decoding-functions[`abi.decode`].
     *
     * Requirements:
     *
     * - `target` must be a contract.
     * - calling `target` with `data` must not revert.
     *
     * _Available since v3.1._
     */
    function functionCall(address target, bytes memory data) internal returns (bytes memory) {
        return functionCallWithValue(target, data, 0, "Address: low-level call failed");
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`], but with
     * `errorMessage` as a fallback revert reason when `target` reverts.
     *
     * _Available since v3.1._
     */
    function functionCall(
        address target,
        bytes memory data,
        string memory errorMessage
    ) internal returns (bytes memory) {
        return functionCallWithValue(target, data, 0, errorMessage);
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but also transferring `value` wei to `target`.
     *
     * Requirements:
     *
     * - the calling contract must have an ETH balance of at least `value`.
     * - the called Solidity function must be `payable`.
     *
     * _Available since v3.1._
     */
    function functionCallWithValue(address target, bytes memory data, uint256 value) internal returns (bytes memory) {
        return functionCallWithValue(target, data, value, "Address: low-level call with value failed");
    }

    /**
     * @dev Same as {xref-Address-functionCallWithValue-address-bytes-uint256-}[`functionCallWithValue`], but
     * with `errorMessage` as a fallback revert reason when `target` reverts.
     *
     * _Available since v3.1._
     */
    function functionCallWithValue(
        address target,
        bytes memory data,
        uint256 value,
        string memory errorMessage
    ) internal returns (bytes memory) {
        require(address(this).balance >= value, "Address: insufficient balance for call");
        (bool success, bytes memory returndata) = target.call{value: value}(data);
        return verifyCallResultFromTarget(target, success, returndata, errorMessage);
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but performing a static call.
     *
     * _Available since v3.3._
     */
    function functionStaticCall(address target, bytes memory data) internal view returns (bytes memory) {
        return functionStaticCall(target, data, "Address: low-level static call failed");
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-string-}[`functionCall`],
     * but performing a static call.
     *
     * _Available since v3.3._
     */
    function functionStaticCall(
        address target,
        bytes memory data,
        string memory errorMessage
    ) internal view returns (bytes memory) {
        (bool success, bytes memory returndata) = target.staticcall(data);
        return verifyCallResultFromTarget(target, success, returndata, errorMessage);
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but performing a delegate call.
     *
     * _Available since v3.4._
     */
    function functionDelegateCall(address target, bytes memory data) internal returns (bytes memory) {
        return functionDelegateCall(target, data, "Address: low-level delegate call failed");
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-string-}[`functionCall`],
     * but performing a delegate call.
     *
     * _Available since v3.4._
     */
    function functionDelegateCall(
        address target,
        bytes memory data,
        string memory errorMessage
    ) internal returns (bytes memory) {
        (bool success, bytes memory returndata) = target.delegatecall(data);
        return verifyCallResultFromTarget(target, success, returndata, errorMessage);
    }

    /**
     * @dev Tool to verify that a low level call to smart-contract was successful, and revert (either by bubbling
     * the revert reason or using the provided one) in case of unsuccessful call or if target was not a contract.
     *
     * _Available since v4.8._
     */
    function verifyCallResultFromTarget(
        address target,
        bool success,
        bytes memory returndata,
        string memory errorMessage
    ) internal view returns (bytes memory) {
        if (success) {
            if (returndata.length == 0) {
                // only check isContract if the call was successful and the return data is empty
                // otherwise we already know that it was a contract
                require(isContract(target), "Address: call to non-contract");
            }
            return returndata;
        } else {
            _revert(returndata, errorMessage);
        }
    }

    /**
     * @dev Tool to verify that a low level call was successful, and revert if it wasn't, either by bubbling the
     * revert reason or using the provided one.
     *
     * _Available since v4.3._
     */
    function verifyCallResult(
        bool success,
        bytes memory returndata,
        string memory errorMessage
    ) internal pure returns (bytes memory) {
        if (success) {
            return returndata;
        } else {
            _revert(returndata, errorMessage);
        }
    }

    function _revert(bytes memory returndata, string memory errorMessage) private pure {
        // Look for revert reason and bubble it up if present
        if (returndata.length > 0) {
            // The easiest way to bubble the revert reason is using memory via assembly
            /// @solidity memory-safe-assembly
            assembly {
                let returndata_size := mload(returndata)
                revert(add(32, returndata), returndata_size)
            }
        } else {
            revert(errorMessage);
        }
    }
}


// --- File: contracts/BaseStorageV3.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { SupplyControl } from "./SupplyControl.sol";
import { SharesLib } from "./lib/SharesLib.sol";
import { StorageLib } from "./lib/StorageLib.sol";

/**
 * @title BaseStorageV3
 * @dev V3 base storage layer with packed storage for PaxosTokenRebaseClaims
 *
 * STORAGE VERSIONING:
 * ===================
 * BaseStorage (V2)   - Core token storage (simple balances, frozen mappings) - used by PaxosTokenV2
 * BaseStorageV3 (V3) - Packed storage at SAME slots for V2→V3 upgrade compatibility
 * ClaimableRewardsStorageV3 - Adds payout groups, multipliers, rewards (V3 additions)
 *
 * CRITICAL: V2→V3 UPGRADE COMPATIBILITY
 * =====================================
 * This contract does NOT inherit BaseStorage. Instead, it duplicates all storage variables
 * with balanceData and tokenAccountFlags at slots 1 and 7 (where V2's balances and frozen were).
 *
 * When upgrading from V2 to V3:
 * - Slot 1: mapping(address => uint256) balances → mapping(address => BalanceData) balanceData
 *   V2 stores uint256, V3 reads BalanceData.balance (uint64) from same slot
 * - Slot 7: mapping(address => bool) frozen → unchanged in V3
 *   Both V2 and V3 use the same bool mapping for frozen status
 *
 * Data is preserved through slot-level reinterpretation - no migration needed!
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract BaseStorageV3 {
    // ==================================================================================
    // STRUCT DEFINITIONS AND CONSTANTS (no storage impact, kept at top for readability)
    // ==================================================================================

    // SLOT 1: ERC20 balance data - REPLACES BaseStorage's mapping(address => uint256) balances
    // Packed struct for gas efficiency with shares-based model
    struct TokenAccountData {
        uint64 balance;                           // 8 bytes (up to ~18 trillion at 6 decimals)
        uint64 shares;                            // 8 bytes (up to 18 trillion at 6 decimals)
                                                  // shares * multiplier represents total value
        uint16 payoutGroupId;                     // 2 bytes (max 65k payout groups)
        uint40 lastUpdateTime;                    // 5 bytes - timestamp when wallet was last updated
        // Total: 23 bytes (9 bytes unused in 32-byte slot)
    }

    // Slot 4: Global transfer settings with paused flag (replaces ownerDeprecated + paused packed in V2)
    // V2 had: address ownerDeprecated (20 bytes) + bool paused (1 byte at offset 20)
    // OPTIMIZATION: Single SLOAD gets all period data + paused flag (saves 2100 gas per transfer)
    // HOT PATH: Loaded on every transfer to check paused state and calculate rewards
    struct GlobalTransferSettings {
        uint40 referenceTime;                   // 5 bytes - start time of all periods
        uint32 maturityPeriod;                  // 4 bytes - seconds for rewards to mature
        bool partnerSignedRegistrationsEnabled; // 1 byte - feature flag
        bytes10 __gap_remaining;                // 10 bytes - padding
        bool paused;                            // 1 byte - pause flag (V2 position at byte 20!)
        // Total: 21 bytes used, 11 bytes remaining in 32-byte slot
    }

    // SLOT 7: Frozen status - same as BaseStorage V2

    // ==================================================================================
    // STORAGE LAYOUT - Duplicates BaseStorage with packed types at slots 1 and 7
    // ==================================================================================

    // Slot 0: Check if contract is initialized until version 1
    bool internal initializedV1;

    // Slot 1: Packed balance data (struct defined above)
    mapping(address => TokenAccountData) internal balanceData;

    // Slot 2: Total supply
    uint256 internal totalSupply_;

    // Slot 3: Storage to keep track of allowances
    mapping(address => mapping(address => uint256)) internal allowed;

    // Slot 4: Global transfer settings (struct defined above)
    GlobalTransferSettings public globalTransferSettings;

    // Slot 5: Asset protection data: Deprecated
    address public assetProtectionRoleDeprecated;

    // Slot 7: Frozen status mapping (matches V2 BaseStorage layout)
    mapping(address => bool) internal frozen;

    // Slot 8: Supply controller of the contract: Deprecated
    address public supplyControllerDeprecated;

    // Slot 9: Proposed owner of the contract: Deprecated
    address public proposedOwnerDeprecated;

    // Slot 10: Delegated transfer data: Deprecated
    address public betaDelegateWhitelisterDeprecated;

    // Slot 11: Deprecated
    mapping(address => bool) internal betaDelegateWhitelistDeprecated;

    // Slot 12: Deprecated
    mapping(address => uint256) internal nextSeqsDeprecated;

    // Slot 13: Hash of the EIP712 Domain Separator data: Deprecated
    // solhint-disable-next-line var-name-mixedcase
    bytes32 public EIP712_DOMAIN_HASH_DEPRECATED;

    // Slot 14: Address of the supply control contract
    SupplyControl public supplyControl;

    // Storage gap: https://docs.openzeppelin.com/upgrades-plugins/1.x/writing-upgradeable#storage-gaps
    uint256[24] __gap_BaseStorageV3;

    // ==================================================================================
    // EIP712/EIP2612/EIP3009 STORAGE - ORDERED FOR V2→V3 UPGRADE COMPATIBILITY
    // ==================================================================================

    // Slot after BaseStorage gap: EIP-712 Domain Separator (DEPRECATED)
    // This storage variable is no longer used as domain separator is always recomputed
    bytes32 private DOMAIN_SEPARATOR_DEPRECATED; // solhint-disable-line var-name-mixedcase

    // EIP-2612 Permit storage
    mapping(address => uint256) internal _nonces;

    // Storage gap for EIP2612 compatibility (10 slots)
    uint256[10] private __gap_EIP2612_compat;

    // EIP-3009 Authorization storage
    mapping(address => mapping(bytes32 => bool)) internal _authorizationStates;

    // Storage gap for EIP3009 compatibility (10 slots)
    uint256[10] private __gap_EIP3009_compat;

    // ==================================================================================
    // STORAGE ACCESSOR FUNCTIONS
    // ==================================================================================
    // These functions provide safe access to BaseStorageV3 storage with proper type conversions.
    // Placed here (not in ClaimableRewardsBase) to be accessible by both:
    // - PaxosTokenClaimableRewards (main contract)
    // - ClaimableRewardsBase (inherited by facets)

    /**
     * @dev Get balance from unified storage
     * @param account The address to get balance for
     * @return The balance as uint256
     */
    function _getBalance(address account) internal view returns (uint256) {
        return uint256(balanceData[account].balance);
    }

    /**
     * @dev Set balance data in unified storage (single SSTORE)
     * @param account The address to set values for
     * @param balance The balance to set
     * @param shares The shares to set
     * @param payoutGroupId The payout group ID to set
     * @param lastUpdateTime The timestamp when this update occurs
     */
    function _setBalanceData(
        address account,
        uint256 balance,
        uint256 shares,
        uint256 payoutGroupId,
        uint40 lastUpdateTime
    ) internal {
        balanceData[account] = TokenAccountData({
            balance: StorageLib.toUint64Balance(balance),
            shares: StorageLib.toUint64Shares(shares),
            payoutGroupId: uint16(payoutGroupId),
            lastUpdateTime: lastUpdateTime
        });
    }

    /**
     * @dev Get complete balance data from unified storage (single SLOAD)
     * @param account The address to get values for
     * @return data The complete TokenAccountData struct
     */
    function _getBalanceData(address account) internal view returns (TokenAccountData memory data) {
        data = balanceData[account];
    }

    /**
     * @dev Check if address is frozen
     * @param account The address to check
     * @return True if address is frozen
     */
    function _isFrozen(address account) internal view returns (bool) {
        return frozen[account];
    }

    /**
     * @dev Set frozen status for an address
     * @param account The address to set frozen status for
     * @param isFrozen Whether this address should be frozen
     */
    function _setFrozen(address account, bool isFrozen) internal {
        frozen[account] = isFrozen;
    }

}


// --- File: @openzeppelin/contracts/utils/cryptography/SignatureChecker.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/cryptography/SignatureChecker.sol)

pragma solidity ^0.8.0;

import "./ECDSA.sol";
import "../../interfaces/IERC1271.sol";

/**
 * @dev Signature verification helper that can be used instead of `ECDSA.recover` to seamlessly support both ECDSA
 * signatures from externally owned accounts (EOAs) as well as ERC1271 signatures from smart contract wallets like
 * Argent and Gnosis Safe.
 *
 * _Available since v4.1._
 */
library SignatureChecker {
    /**
     * @dev Checks if a signature is valid for a given signer and data hash. If the signer is a smart contract, the
     * signature is validated against that smart contract using ERC1271, otherwise it's validated using `ECDSA.recover`.
     *
     * NOTE: Unlike ECDSA signatures, contract signatures are revocable, and the outcome of this function can thus
     * change through time. It could return true at block N and false at block N+1 (or the opposite).
     */
    function isValidSignatureNow(address signer, bytes32 hash, bytes memory signature) internal view returns (bool) {
        (address recovered, ECDSA.RecoverError error) = ECDSA.tryRecover(hash, signature);
        return
            (error == ECDSA.RecoverError.NoError && recovered == signer) ||
            isValidERC1271SignatureNow(signer, hash, signature);
    }

    /**
     * @dev Checks if a signature is valid for a given signer and data hash. The signature is validated
     * against the signer smart contract using ERC1271.
     *
     * NOTE: Unlike ECDSA signatures, contract signatures are revocable, and the outcome of this function can thus
     * change through time. It could return true at block N and false at block N+1 (or the opposite).
     */
    function isValidERC1271SignatureNow(
        address signer,
        bytes32 hash,
        bytes memory signature
    ) internal view returns (bool) {
        (bool success, bytes memory result) = signer.staticcall(
            abi.encodeWithSelector(IERC1271.isValidSignature.selector, hash, signature)
        );
        return (success &&
            result.length >= 32 &&
            abi.decode(result, (bytes32)) == bytes32(IERC1271.isValidSignature.selector));
    }
}


// --- File: @openzeppelin/contracts-v5/utils/Errors.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.1.0) (utils/Errors.sol)

pragma solidity ^0.8.20;

/**
 * @dev Collection of common custom errors used in multiple contracts
 *
 * IMPORTANT: Backwards compatibility is not guaranteed in future versions of the library.
 * It is recommended to avoid relying on the error API for critical functionality.
 *
 * _Available since v5.1._
 */
library Errors {
    /**
     * @dev The ETH balance of the account is not enough to perform the operation.
     */
    error InsufficientBalance(uint256 balance, uint256 needed);

    /**
     * @dev A call to an address target failed. The target may have reverted.
     */
    error FailedCall();

    /**
     * @dev The deployment failed.
     */
    error FailedDeployment();

    /**
     * @dev A necessary precompile is missing.
     */
    error MissingPrecompile(address);
}


// --- File: contracts/TokenAdminEvents.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title TokenAdminEvents
 * @dev Shared event definitions for token administration functionality
 * This contract ensures consistent event signatures across main contract and facets
 */
contract TokenAdminEvents {
    // Pause/Unpause Events
    event Pause();
    event Unpause();

    // Freeze/Unfreeze Events
    event FreezeAddress(address indexed addr);
    event UnfreezeAddress(address indexed addr);
    event FrozenAddressWiped(address indexed addr);
    event RewardsFrozen(address indexed addr, uint32 indexed payoutGroupId, uint256 rewards);
    event FrozenRewardsLost(address indexed addr, uint32 indexed payoutGroupId, uint256 rewards);

    // Supply Control Events
    event SupplyIncreased(address indexed to, uint256 value);
    event SupplyDecreased(address indexed from, uint256 value);
    event SupplyControlSet(address indexed supplyControlAddress);
}


// --- File: contracts/ClaimableRewardsEvents.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title ClaimableRewardsEvents
 * @dev Shared event definitions for V3 claimable rewards functionality
 * This contract ensures consistent event signatures across main contract and facets
 */
contract ClaimableRewardsEvents {
    // Multiplier Management Events
    event MultiplierCreated(uint32 indexed multiplierId, uint256 apr, uint256 timestamp);
    event MultiplierDeleted(uint32 indexed multiplierId);
    event MaturityPeriodSet(uint32 indexed multiplierId, uint256 maturityPeriod);
    event MultiplierRateScheduled(uint32 indexed multiplierId, uint256 newRate, uint256 scheduledTime);
    event ClaimSourceSet(address indexed oldSource, address indexed newSource);
    event RateBoundsSet(uint256 minRate, uint256 maxRate);
    event ReferenceTimeUpdated(uint40 oldReferenceTime, uint40 newReferenceTime);

    // Payout Group Management Events
    event PayoutGroupCreated(uint32 indexed payoutGroupId, address indexed claimer, uint32 indexed multiplierId);
    event PayoutGroupDeleted(uint32 indexed payoutGroupId, address indexed claimer);
    event PayoutGroupMultiplierUpdated(uint32 indexed payoutGroupId, address indexed claimer, uint32 oldMultiplierId, uint32 newMultiplierId);
    event PayoutClaimerUpdated(uint32 indexed payoutGroupId, address indexed oldClaimer, address indexed newClaimer);
    event PayoutGroupManagerSet(uint32 indexed payoutGroupId, address indexed oldManager, address indexed newManager);
    event PayoutGroupDestinationSet(uint32 indexed payoutGroupId, address indexed oldDestination, address indexed newDestination);
    event PartnerSignedRegistrationsEnabledSet(bool enabled);
    event AccountRegistered(address indexed account, uint32 indexed payoutGroupId, address indexed claimer);
    event AccountDeregistered(address indexed account, uint32 indexed payoutGroupId, address indexed claimer);
    event RegistrationProposed(address indexed account, uint32 indexed payoutGroupId, address indexed proposer);
    event RegistrationAccepted(address indexed account, uint32 indexed payoutGroupId);
    event RegistrationProposalCancelled(address indexed account, uint32 indexed payoutGroupId, address indexed proposer);

    // Claiming Events
    event RewardsClaimed(address indexed account, uint32 indexed payoutGroupId, address indexed recipient, uint256 amount);
    event RewardsClaimedBatch(uint32 indexed payoutGroupId, address indexed executor, address indexed destination, uint256 totalAmount, uint256 accountCount);
    event ClaimAllExecuted(uint32 indexed payoutGroupId, address indexed executor, address indexed destination, uint256 amount);
}


// --- File: @openzeppelin/contracts-upgradeable/interfaces/draft-IERC1822Upgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.5.0) (interfaces/draft-IERC1822.sol)

pragma solidity ^0.8.0;

/**
 * @dev ERC1822: Universal Upgradeable Proxy Standard (UUPS) documents a method for upgradeability through a simplified
 * proxy whose upgrades are fully controlled by the current implementation.
 */
interface IERC1822ProxiableUpgradeable {
    /**
     * @dev Returns the storage slot that the proxiable contract assumes is being used to store the implementation
     * address.
     *
     * IMPORTANT: A proxy pointing at a proxiable contract should not be considered proxiable itself, because this risks
     * bricking a proxy that upgrades to it, by delegating to itself until out of gas. Thus it is critical that this
     * function revert if invoked through a proxy.
     */
    function proxiableUUID() external view returns (bytes32);
}


// --- File: contracts/lib/ECRecover.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @title A library that provides a safe ECDSA recovery function
 * @custom:security-contact smart-contract-security@paxos.com
 */
library ECRecover {
    error InvalidValueS();
    error InvalidECRecoverSignature();

    /**
     * @dev Recover signer's address from a signed message.
     * Adapted from: https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v4.8.0/contracts/utils/cryptography/ECDSA.sol
     * Modifications: Accept v, r, and s as separate arguments
     * @param digest    Keccak-256 hash digest of the signed message
     * @param v         v of the signature
     * @param r         r of the signature
     * @param s         s of the signature
     * @return Signer address
     */
    function recover(bytes32 digest, uint8 v, bytes32 r, bytes32 s) internal pure returns (address) {
        // EIP-2 still allows signature malleability for ecrecover(). Remove this possibility and make the signature
        // unique. Appendix F in the Ethereum Yellow paper (https://ethereum.github.io/yellowpaper/paper.pdf), defines
        // the valid range for s in (281): 0 < s < secp256k1n ÷ 2 + 1, and for v in (282): v ∈ {27, 28}. Most
        // signatures from current libraries generate a unique signature with an s-value in the lower half order.
        //
        // If your library generates malleable signatures, such as s-values in the upper range, calculate a new s-value
        // with 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141 - s1 and flip v from 27 to 28 or
        // vice versa. If your library also generates signatures with 0/1 for v instead 27/28, add 27 to v to accept
        // these malleable signatures as well.
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            revert InvalidValueS();
        }

        // If the signature is valid (and not malleable), return the signer address
        address signer = ecrecover(digest, v, r, s);
        if (signer == address(0)) revert InvalidECRecoverSignature();

        return signer;
    }
}


// --- File: @openzeppelin/contracts-v5/utils/introspection/IERC165.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.4.0) (utils/introspection/IERC165.sol)

pragma solidity >=0.4.16;

/**
 * @dev Interface of the ERC-165 standard, as defined in the
 * https://eips.ethereum.org/EIPS/eip-165[ERC].
 *
 * Implementers can declare support of contract interfaces, which can then be
 * queried by others ({ERC165Checker}).
 *
 * For an implementation, see {ERC165}.
 */
interface IERC165 {
    /**
     * @dev Returns true if this contract implements the interface defined by
     * `interfaceId`. See the corresponding
     * https://eips.ethereum.org/EIPS/eip-165#how-interfaces-are-identified[ERC section]
     * to learn more about how these ids are created.
     *
     * This function call must use less than 30 000 gas.
     */
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}


// --- File: @openzeppelin/contracts/utils/Strings.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/Strings.sol)

pragma solidity ^0.8.0;

import "./math/Math.sol";
import "./math/SignedMath.sol";

/**
 * @dev String operations.
 */
library Strings {
    bytes16 private constant _SYMBOLS = "0123456789abcdef";
    uint8 private constant _ADDRESS_LENGTH = 20;

    /**
     * @dev Converts a `uint256` to its ASCII `string` decimal representation.
     */
    function toString(uint256 value) internal pure returns (string memory) {
        unchecked {
            uint256 length = Math.log10(value) + 1;
            string memory buffer = new string(length);
            uint256 ptr;
            /// @solidity memory-safe-assembly
            assembly {
                ptr := add(buffer, add(32, length))
            }
            while (true) {
                ptr--;
                /// @solidity memory-safe-assembly
                assembly {
                    mstore8(ptr, byte(mod(value, 10), _SYMBOLS))
                }
                value /= 10;
                if (value == 0) break;
            }
            return buffer;
        }
    }

    /**
     * @dev Converts a `int256` to its ASCII `string` decimal representation.
     */
    function toString(int256 value) internal pure returns (string memory) {
        return string(abi.encodePacked(value < 0 ? "-" : "", toString(SignedMath.abs(value))));
    }

    /**
     * @dev Converts a `uint256` to its ASCII `string` hexadecimal representation.
     */
    function toHexString(uint256 value) internal pure returns (string memory) {
        unchecked {
            return toHexString(value, Math.log256(value) + 1);
        }
    }

    /**
     * @dev Converts a `uint256` to its ASCII `string` hexadecimal representation with fixed length.
     */
    function toHexString(uint256 value, uint256 length) internal pure returns (string memory) {
        bytes memory buffer = new bytes(2 * length + 2);
        buffer[0] = "0";
        buffer[1] = "x";
        for (uint256 i = 2 * length + 1; i > 1; --i) {
            buffer[i] = _SYMBOLS[value & 0xf];
            value >>= 4;
        }
        require(value == 0, "Strings: hex length insufficient");
        return string(buffer);
    }

    /**
     * @dev Converts an `address` with fixed length of 20 bytes to its not checksummed ASCII `string` hexadecimal representation.
     */
    function toHexString(address addr) internal pure returns (string memory) {
        return toHexString(uint256(uint160(addr)), _ADDRESS_LENGTH);
    }

    /**
     * @dev Returns true if the two strings are equal.
     */
    function equal(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}


// --- File: contracts/test/StorageLibTest.sol ---
// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { StorageLib } from "../lib/StorageLib.sol";

/**
 * @title StorageLibTest
 * @dev Test harness contract to expose StorageLib internal functions for unit testing
 * @notice Function names use `exposed_` prefix instead of `test` to avoid Foundry fuzz interpretation
 */
contract StorageLibTest {
    /**
     * @dev Test wrapper for toUint64Balance
     */
    function exposed_toUint64Balance(uint256 value) external pure returns (uint64) {
        return StorageLib.toUint64Balance(value);
    }

    /**
     * @dev Test wrapper for toUint64Shares
     */
    function exposed_toUint64Shares(uint256 value) external pure returns (uint64) {
        return StorageLib.toUint64Shares(value);
    }

    /**
     * @dev Test wrapper for toUint48Multiplier
     */
    function exposed_toUint48Multiplier(uint256 value) external pure returns (uint48) {
        return StorageLib.toUint48Multiplier(value);
    }

    /**
     * @dev Test wrapper for toUint40Timestamp
     */
    function exposed_toUint40Timestamp(uint256 value) external pure returns (uint40) {
        return StorageLib.toUint40Timestamp(value);
    }

    /**
     * @dev Test wrapper for toUint32RewardPeriod
     */
    function exposed_toUint32RewardPeriod(uint256 value) external pure returns (uint32) {
        return StorageLib.toUint32RewardPeriod(value);
    }

    /**
     * @dev Test wrapper for toUint40APR
     */
    function exposed_toUint40APR(uint256 value) external pure returns (uint40) {
        return StorageLib.toUint40APR(value);
    }
}


// --- File: contracts/facets/TokenExtensionsFacet.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ClaimableRewardsBase } from "../ClaimableRewardsBase.sol";
import { EIP2612Definitions } from "../lib/EIP2612Definitions.sol";
import { EIP3009Definitions } from "../lib/EIP3009Definitions.sol";
import { SignatureChecker } from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

/**
 * @title TokenExtensionsFacet
 * @dev Diamond facet providing EIP-2612 (Permit) and EIP-3009 (Transfer with Authorization) functionality
 * @notice This facet extends the token with meta-transaction capabilities via EIP-712 signatures
 *
 * @dev STORAGE: All storage variables inherited from ClaimableRewardsStorageV3 for shared access:
 *      - _nonces: EIP-2612 permit nonces
 *      - _authorizationStates: EIP-3009 authorization tracking
 *
 * @dev DEPLOYMENT: This facet IS registered and functional via diamond proxy delegatecall.
 *      Storage is shared with main contract through ClaimableRewardsStorageV3 inheritance.
 *
 * EIP-2612 Functions:
 * - permit: Update allowance with a signed permit
 * - nonces: Get permit nonce for an address
 * - cancelPermits: Invalidate pending permits by incrementing nonce
 *
 * EIP-3009 Functions:
 * - transferWithAuthorization: Execute transfer with signature
 * - transferWithAuthorizationBatch: Execute multiple transfers with signatures
 * - receiveWithAuthorization: Receive transfer with signature (payee must be caller)
 * - cancelAuthorization: Cancel a pending authorization
 * - authorizationState: Check if authorization nonce has been used
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract TokenExtensionsFacet is ClaimableRewardsBase, EIP2612Definitions, EIP3009Definitions {
    // Storage inherited from ClaimableRewardsStorageV3:
    // - mapping(address => uint256) internal _nonces;
    // - mapping(address => mapping(bytes32 => bool)) internal _authorizationStates;

    // NOTE: EIP-2612 and EIP-3009 constants, errors, and events inherited from EIP2612Definitions and EIP3009Definitions
    // NOTE: Approval event inherited from ClaimableRewardsBase
    // NOTE: Additional inherited errors from ClaimableRewardsBase: AddressFrozen, InsufficientFunds
    // NOTE: Additional inherited errors from PaxosBaseAbstract (via ClaimableRewardsBase): InvalidSignature, ContractPaused, ZeroAddress, ArgumentLengthMismatch

    /**
     * @notice Returns the token name for EIP-712 domain
     * @return The token name
     */
    function name() public view virtual override returns (string memory) {
        return "Global Dollar";
    }

    // ============ EIP-2612 PERMIT FUNCTIONS ============

    /**
     * @notice Nonces for permit
     * @param owner Token owner's address
     * @return Next nonce
     */
    function nonces(address owner) external view returns (uint256) {
        return _nonces[owner];
    }

    /**
     * @notice Update allowance with a signed permit
     * @param owner     Token owner's address (Authorizer)
     * @param spender   Spender's address
     * @param value     Amount of allowance
     * @param deadline  The time at which this expires (unix time)
     * @param v         v of the signature
     * @param r         r of the signature
     * @param s         s of the signature
     */
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        bytes memory signature = abi.encodePacked(r, s, v);
        _permit(owner, spender, value, deadline, signature);
    }

    /**
     * @notice Update allowance with a signed permit
     * @param owner     Token owner's address (Authorizer)
     * @param spender   Spender's address
     * @param value     Amount of allowance
     * @param deadline  The time at which this expires (unix time)
     * @param signature Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        bytes memory signature
    ) external {
        _permit(owner, spender, value, deadline, signature);
    }


    /**
     * @notice Invalidate one or more pending permits by incrementing the caller's nonce
     * @dev Increments the caller's nonce by `count`, invalidating any permits signed with nonces < new nonce
     * @param count Number of nonces to invalidate (must be > 0 and <= MAX_NONCE_INCREMENT)
     *
     * Example: If current nonce is 5 and count is 3:
     * - New nonce: 8
     * - Canceled permits: those signed with nonces 5, 6, and 7
     */
    function cancelPermits(uint256 count) external {
        if (globalTransferSettings.paused) revert ContractPaused();
        if (_isFrozen(msg.sender)) revert AddressFrozen();
        if (count == 0 || count > MAX_NONCE_INCREMENT) revert InvalidNonceCount();

        _nonces[msg.sender] += count;
        emit PermitInvalidated(msg.sender, _nonces[msg.sender]);
    }

    // ============ EIP-3009 TRANSFER WITH AUTHORIZATION FUNCTIONS ============

    /**
     * @notice Returns the state of an authorization
     * @dev Nonces are randomly generated 32-byte data unique to the authorizer's
     * address
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @return True if the nonce is used
     */
    function authorizationState(address authorizer, bytes32 nonce) external view returns (bool) {
        return _authorizationStates[authorizer][nonce];
    }

    /**
     * @notice Execute a transfer with a signed authorization
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        if (globalTransferSettings.paused) revert ContractPaused();
        bytes memory signature = abi.encodePacked(r, s, v);
        _transferWithAuthorization(
            TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Execute a transfer with a signed authorization
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param signature     Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) external {
        if (globalTransferSettings.paused) revert ContractPaused();
        _transferWithAuthorization(
            TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Execute multiple transfers with signed authorizations
     * @param from          Array of Payer's addresses (Authorizers)
     * @param to            Array of Payee's addresses
     * @param value         Array of amounts to be transferred
     * @param validAfter    Array of times after which this is valid (unix time)
     * @param validBefore   Array of times before which this is valid (unix time)
     * @param nonce         Array of unique nonces
     * @param v             Array of v values of the signatures
     * @param r             Array of r values of the signatures
     * @param s             Array of s values of the signatures
     */
    function transferWithAuthorizationBatch(
        address[] memory from,
        address[] memory to,
        uint256[] memory value,
        uint256[] memory validAfter,
        uint256[] memory validBefore,
        bytes32[] memory nonce,
        uint8[] memory v,
        bytes32[] memory r,
        bytes32[] memory s
    ) external {
        if (globalTransferSettings.paused) revert ContractPaused();
        if (
            to.length != from.length ||
                value.length != from.length ||
                validAfter.length != from.length ||
                validBefore.length != from.length ||
                nonce.length != from.length ||
                v.length != from.length ||
                r.length != from.length ||
                s.length != from.length
        ) revert ArgumentLengthMismatch();

        for (uint16 i = 0; i < from.length; i++) {
            bytes memory signature = abi.encodePacked(r[i], s[i], v[i]);
            _transferWithAuthorization(
                TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
                from[i],
                to[i],
                value[i],
                validAfter[i],
                validBefore[i],
                nonce[i],
                signature
            );
        }
    }

    /**
     * @notice Execute multiple transfers with signed authorizations (bytes signature version)
     * @param from          Array of Payer's addresses (Authorizers)
     * @param to            Array of Payee's addresses
     * @param value         Array of amounts to be transferred
     * @param validAfter    Array of times after which this is valid (unix time)
     * @param validBefore   Array of times before which this is valid (unix time)
     * @param nonce         Array of unique nonces
     * @param signature     Array of packed signatures (bytes format)
     */
    function transferWithAuthorizationBatch(
        address[] memory from,
        address[] memory to,
        uint256[] memory value,
        uint256[] memory validAfter,
        uint256[] memory validBefore,
        bytes32[] memory nonce,
        bytes[] memory signature
    ) external {
        if (globalTransferSettings.paused) revert ContractPaused();
        if (
            to.length != from.length ||
                value.length != from.length ||
                validAfter.length != from.length ||
                validBefore.length != from.length ||
                nonce.length != from.length ||
                signature.length != from.length
        ) revert ArgumentLengthMismatch();

        for (uint16 i = 0; i < from.length; i++) {
            _transferWithAuthorization(
                TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
                from[i],
                to[i],
                value[i],
                validAfter[i],
                validBefore[i],
                nonce[i],
                signature[i]
            );
        }
    }

    /**
     * @notice Receive a transfer with a signed authorization from the payer
     * @dev This has an additional check to ensure that the payee's address matches
     * the caller of this function to prevent front-running attacks. (See security
     * considerations)
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        if (globalTransferSettings.paused) revert ContractPaused();
        if (to != msg.sender) revert CallerMustBePayee();

        bytes memory signature = abi.encodePacked(r, s, v);
        _transferWithAuthorization(
            RECEIVE_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Receive a transfer with a signed authorization from the payer
     * @dev This has an additional check to ensure that the payee's address matches
     * the caller of this function to prevent front-running attacks. (See security
     * considerations)
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param signature     Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) external {
        if (globalTransferSettings.paused) revert ContractPaused();
        if (to != msg.sender) revert CallerMustBePayee();

        _transferWithAuthorization(
            RECEIVE_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Attempt to cancel an authorization
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        bytes memory signature = abi.encodePacked(r, s, v);
        _cancelAuthorization(authorizer, nonce, signature);
    }

    /**
     * @notice Attempt to cancel an authorization
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @param signature     Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        bytes memory signature
    ) external {
        _cancelAuthorization(authorizer, nonce, signature);
    }

    /**
     * @dev Internal function to execute a permit with a signed authorization using bytes signature
     * @param owner     Token owner's address (Authorizer)
     * @param spender   Spender's address
     * @param value     Amount of allowance
     * @param deadline  The time at which this expires (unix time)
     * @param signature Signature byte array produced by an EOA wallet or a contract wallet
     */
    function _permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        bytes memory signature
    ) internal {
        if (globalTransferSettings.paused) revert ContractPaused();
        if (owner == address(0)) revert ZeroAddress();
        if (spender == address(0)) revert ZeroAddress();
        if (deadline < block.timestamp) revert PermitExpired();
        if (_isFrozen(spender) || _isFrozen(owner)) revert AddressFrozen();

        bytes32 digest = keccak256(abi.encodePacked(
            EIP712_VERSION_PREFIX,
            DOMAIN_SEPARATOR(),
            keccak256(abi.encode(PERMIT_TYPEHASH, owner, spender, value, _nonces[owner]++, deadline))
        ));

        if (!SignatureChecker.isValidSignatureNow(owner, digest, signature)) revert InvalidSignature();

        allowed[owner][spender] = value;
        emit Approval(owner, spender, value);
    }

    /**
     * @dev Internal function to cancel an authorization using bytes signature
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @param signature     Packed signature bytes
     */
    function _cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        bytes memory signature
    ) internal {
        if (globalTransferSettings.paused) revert ContractPaused();
        if (_isFrozen(authorizer)) revert AddressFrozen();
        if (_authorizationStates[authorizer][nonce]) {
            emit AuthorizationAlreadyUsed(authorizer, nonce);
            return;
        }

        bytes32 digest = keccak256(abi.encodePacked(
            EIP712_VERSION_PREFIX,
            DOMAIN_SEPARATOR(),
            keccak256(abi.encode(CANCEL_AUTHORIZATION_TYPEHASH, authorizer, nonce))
        ));

        if (!SignatureChecker.isValidSignatureNow(authorizer, digest, signature)) revert InvalidSignature();

        _authorizationStates[authorizer][nonce] = true;
        emit AuthorizationCanceled(authorizer, nonce);
    }

   /*
     * @dev Internal function to execute a single transfer with a signed authorization using bytes signature
     * @param typeHash      The typehash of transfer or receive.
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param signature     Signature byte array produced by an EOA wallet or a contract wallet
     */
    function _transferWithAuthorization(
        bytes32 typeHash,
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) internal {
        if (block.timestamp <= validAfter) revert AuthorizationInvalid();
        if (block.timestamp >= validBefore) revert AuthorizationExpired();

        if (_authorizationStates[from][nonce]) {
            emit AuthorizationAlreadyUsed(from, nonce);
            return;
        }

        bytes32 digest = keccak256(abi.encodePacked(
            EIP712_VERSION_PREFIX,
            DOMAIN_SEPARATOR(),
            keccak256(abi.encode(typeHash, from, to, value, validAfter, validBefore, nonce))
        ));

        if (!SignatureChecker.isValidSignatureNow(from, digest, signature)) revert InvalidSignature();

        _authorizationStates[from][nonce] = true;
        emit AuthorizationUsed(from, nonce);

        // Execute transfer directly - no callback needed
        // _transfer() is inherited from ClaimableRewardsBase (shared logic)
        // No external call needed - executes in same delegatecall context with shared storage
        _transfer(from, to, value);
    }
}


// --- File: contracts/zeppelin/AddressUtils.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;


/**
 * @dev Utility library of inline functions on addresses
 * @custom:security-contact smart-contract-security@paxos.com
 */
library AddressUtils {

    /**
     * Returns whether the target address is a contract
     * @dev This function will return false if invoked during the constructor of a contract,
     * as the code is not actually created until after the constructor finishes.
     * @param addr address to check
     * @return whether the target address is a contract
     */
    function isContract(address addr) internal view returns (bool) {
        uint256 size;
        // XXX Currently there is no better way to check if there is a contract in an address
        // than to check the size of the code at that address.
        // See https://ethereum.stackexchange.com/a/14016/36603
        // for more details about how this works.
        // TODO Check this again before the Serenity release, because all addresses will be
        // contracts then.
        // solhint-disable-next-line no-inline-assembly
        assembly { size := extcodesize(addr) }
        return size > 0;
    }

}


// --- File: @openzeppelin/contracts-upgradeable/utils/math/SignedMathUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.8.0) (utils/math/SignedMath.sol)

pragma solidity ^0.8.0;

/**
 * @dev Standard signed math utilities missing in the Solidity language.
 */
library SignedMathUpgradeable {
    /**
     * @dev Returns the largest of two signed numbers.
     */
    function max(int256 a, int256 b) internal pure returns (int256) {
        return a > b ? a : b;
    }

    /**
     * @dev Returns the smallest of two signed numbers.
     */
    function min(int256 a, int256 b) internal pure returns (int256) {
        return a < b ? a : b;
    }

    /**
     * @dev Returns the average of two signed numbers without overflow.
     * The result is rounded towards zero.
     */
    function average(int256 a, int256 b) internal pure returns (int256) {
        // Formula from the book "Hacker's Delight"
        int256 x = (a & b) + ((a ^ b) >> 1);
        return x + (int256(uint256(x) >> 255) & (a ^ b));
    }

    /**
     * @dev Returns the absolute unsigned value of a signed value.
     */
    function abs(int256 n) internal pure returns (uint256) {
        unchecked {
            // must be unchecked in order to support `n = type(int256).min`
            return uint256(n >= 0 ? n : -n);
        }
    }
}


// --- File: contracts/zeppelin/Proxy.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @title Proxy
 * @dev Implements delegation of calls to other contracts, with proper
 * forwarding of return values and bubbling of failures.
 * It defines a fallback function that delegates all calls to the address
 * returned by the abstract _implementation() internal function.
 * @custom:security-contact smart-contract-security@paxos.com
 */
abstract contract Proxy {
    /**
     * @dev Fallback function.
     * Implemented entirely in `_fallback`.
     */
    fallback () payable external {
        _fallback();
    }

    /**
     * @dev Fallback function for receive, revert as we do not expect ether.
     */
    receive () external payable {
        require(false, "Not expecting ether");
    }

    /**
     * @return The Address of the implementation.
     */
    function _implementation() internal view virtual returns (address);

    /**
     * @dev Delegates execution to an implementation contract.
     * This is a low level function that doesn't return to its internal call site.
     * It will return to the external caller whatever the implementation returns.
     * @param implementation Address to delegate.
     */
    function _delegate(address implementation) internal {
        assembly {
        // Copy msg.data. We take full control of memory in this inline assembly
        // block because it will not return to Solidity code. We overwrite the
        // Solidity scratch pad at memory position 0.
            calldatacopy(0, 0, calldatasize())

        // Call the implementation.
        // out and outsize are 0 because we don't know the size yet.
            let result := delegatecall(gas(), implementation, 0, calldatasize(), 0, 0)

        // Copy the returned data.
            returndatacopy(0, 0, returndatasize())

            switch result
            // delegatecall returns 0 on error.
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }

    /**
     * @dev Function that is run as the first thing in the fallback function.
     * Can be redefined in derived contracts to add functionality.
     * Redefinitions must call super._willFallback().
     */
    function _willFallback() internal virtual {
    }

    /**
     * @dev fallback implementation.
     * Extracted to enable manual triggering.
     */
    function _fallback() internal {
        _willFallback();
        _delegate(_implementation());
    }
}


// --- File: @openzeppelin/contracts/interfaces/IERC1271.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts v4.4.1 (interfaces/IERC1271.sol)

pragma solidity ^0.8.0;

/**
 * @dev Interface of the ERC1271 standard signature validation method for
 * contracts as defined in https://eips.ethereum.org/EIPS/eip-1271[ERC-1271].
 *
 * _Available since v4.1._
 */
interface IERC1271 {
    /**
     * @dev Should return whether the signature provided is valid for the provided data
     * @param hash      Hash of the data to be signed
     * @param signature Signature byte array associated with _data
     */
    function isValidSignature(bytes32 hash, bytes memory signature) external view returns (bytes4 magicValue);
}


// --- File: contracts/ClaimableRewardsStorageV3.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ClaimableRewardsErrors } from "./ClaimableRewardsErrors.sol";

/**
 * @title ClaimableRewardsStorageV3
 * @dev V3 storage layer for claimable rewards functionality (pure storage, no inheritance)
 *
 * STORAGE VERSIONING:
 * ===================
 * BaseStorage (V2)             - Core token storage (simple storage for PaxosTokenV2)
 * BaseStorageV3 (V3)           - V3 packed storage (DOMAIN_SEPARATOR_DEPRECATED, _nonces, _authorizationStates, packed BalanceData)
 * ClaimableRewardsStorageV3    - V3 additions (payout groups, multipliers, rewards)
 *
 * DIAMOND PATTERN ALIGNMENT:
 * =========================
 * This contract does NOT inherit from BaseStorageV3 to allow flexible composition:
 *
 * Main contract:  BaseStorageV3 → AccessControl (201 slots) → ClaimableRewardsStorageV3
 * Facets:         BaseStorageV3 → FacetStorage (201-slot gap) → ClaimableRewardsStorageV3
 *
 * Both arrangements place V3 storage at the same absolute slots, enabling correct
 * delegatecall behavior for diamond pattern facets.
 *
 * V3 storage variables appear at slot 252+ (after AccessControl/gap in both).
 * Changes to V3 storage are safe and don't break V2→V3 upgrade compatibility.
 */
contract ClaimableRewardsStorageV3 is ClaimableRewardsErrors {
    // ==================================================================================
    // V3 STRUCT DEFINITIONS (no storage impact, kept at top for readability)
    // ==================================================================================

    // Payout Group Data - shares-based model
    struct PayoutGroupData {
        uint64 balance;                           // 8 bytes (up to ~18 trillion at 6 decimals)
        uint64 shares;                            // 8 bytes (up to 18 trillion at 6 decimals)
                                                  //   (shares * multiplier represents total value)
        uint16 multiplierId;                      // 2 bytes (max 65k multipliers)
        uint40 lastClaimAllTime;                  // 5 bytes - timestamp when last claimAll occurred
        uint48 lastClaimAllMultiplier;            // 6 bytes (12 decimals, max 281x growth)
                                                  // The multiplier value from which token accounts accrue rewards
                                                  // since the last claimAll. By forcing claimAll when multiplier
                                                  // changes, future accrual works in units of the new multiplier.
        // Total: 29 bytes (3 bytes unused in 32-byte slot)
    }

    // Multiplier Data needed to figure out current multiplier
    struct MultiplierData {
        uint40 beforeRate;                      // 5 bytes - APR rate (fraction w/o 1, 10 decimals)
        uint40 afterRate;                       // 5 bytes - scheduled next rate (10 decimals)
        uint40 switchTime;                      // 5 bytes - timestamp when rate switches (type(uint40).max = no scheduled rate)
        uint48 switchTimeMultiplier;            // 6 bytes - multiplier at switchTime (12 decimals)
        uint16 nextActiveId;                    // 2 bytes - next active multiplier ID (0 = end of list)
        // Total: 23 bytes (9 bytes unused in 32-byte slot)
    }

    // Admin Config Settings - COLD PATH (admin operations only)
    // Separate struct to avoid loading on every transfer
    struct AdminConfigSettings {
        address claimSource;          // 20 bytes - single global claim source (funds all claims)
        uint40 minRate;              // 5 bytes, 10 decimals - Global minimum allowed APR
        uint40 maxRate;              // 5 bytes, 10 decimals - Global maximum allowed APR
        // Total: 30 bytes used, 2 bytes remaining in 32-byte slot
    }

    // Pending Registration Proposal - for smart contract address registration
    // Allows propose-accept flow for addresses that cannot sign EIP712 messages
    struct PendingRegistration {
        uint32 payoutGroupId;        // 4 bytes - payout group ID
        address proposer;            // 20 bytes - who proposed this registration
        // Total: 24 bytes (8 bytes unused)
    }

    // Frozen Data - stored when an address is frozen
    // Contains rewards and payout group ID for restoration on unfreeze
    struct FrozenData {
        uint64 rewards;              // 8 bytes - Frozen reward amount (base units, max ~18 trillion for 6 decimals)
        uint32 payoutGroupId;        // 4 bytes - Original payout group (for restoration on unfreeze)
        // Total: 12 bytes (20 bytes unused in 32-byte slot)
    }

    // NOTE: BalanceData struct, balanceData mapping, and tokenAccountFlags mapping
    // are now inherited from BaseStorage for V2→V3 upgrade compatibility

    // ==================================================================================
    // V3 STORAGE VARIABLES (Slot 252+ in both main contract and facets after alignment)
    // ==================================================================================

    // MAPPING TYPE DESIGN PATTERN:
    // - Keys use uint256 for forward compatibility: allows expansion beyond packed storage
    //   limits (uint24, uint32, etc.) without rewriting mappings. Hash cost is same
    //   regardless of key size, and casts are free.
    // - Values sized appropriately: uint32 provides reasonable ID limits (~4 billion)
    //   while minimizing storage costs on writes.

    mapping(uint256 => PayoutGroupData) internal payoutData;
    mapping(uint256 => address) internal payoutIdToClaimer;
    mapping(uint256 => address) internal payoutIdToManager;
    mapping(uint256 => address) internal payoutIdToDestination;
    uint16 internal nextPayoutId;

    // Multiplier storage with linked list for deletion support
    // Using double mapping (no arrays) to eliminate bounds checks on hot path (-2,100 gas)
    mapping(uint256 => MultiplierData) internal multipliers;
    mapping(uint256 => uint256) internal multiplierPayoutGroupCount; // O(1) deletion safety check
    uint16 internal nextMultiplierId;        // Next ID to assign (starts at 1, 0 = invalid/no multiplier)
    uint16 internal firstActiveId;           // Head of linked list (0 = empty list)
    uint16 internal activeMultiplierCount;   // Count of active multipliers

    AdminConfigSettings internal adminConfig;   // COLD PATH: admin operations only
    mapping(address => mapping(bytes32 => bool)) internal _registrationAuthState;
    mapping(address => PendingRegistration) internal _pendingRegistrations;  // Pending propose-accept registrations
    mapping(address => FrozenData) internal frozenData;  // Frozen data for frozen addresses (rewards + original payout group)

    // Storage gap for future upgrades
    // This gap, combined with the gaps above, reserves space for future V3+ storage additions
    // Total ClaimableRewardsStorage slots used (beyond BaseStorage):
    //   - 1 (_nonces) + 10 (EIP2612 gap) = 11 slots
    //   - 1 (_authorizationStates) + 10 (EIP3009 gap) = 11 slots
    //   - 101 (AccessControl reserved) = 101 slots
    //   - ~15 (new V3 variables: 6 mappings + 1 uint32 + 1 array + 1 mapping + 1 struct + 1 mapping)
    //   - Total used: ~138 slots beyond BaseStorage
    // Leaving this gap smaller to accommodate the reserved AccessControl space

    // ==================================================================================
    // STORAGE ACCESSOR FUNCTIONS
    // ==================================================================================
    // These functions provide safe access to ClaimableRewardsStorageV3 storage.
    // Placed here (not in ClaimableRewardsBase) to be accessible by both:
    // - PaxosTokenClaimableRewards (main contract)
    // - ClaimableRewardsBase (inherited by facets)

    /**
     * @dev Check if payout group is active (has valid claimer)
     * @dev This is the primary check used by facets and is more reliable than checking struct fields
     * @dev The claimer mapping is cleared on deletion, making this a definitive check
     * @param payoutId The payout ID to check
     * @return True if active (payoutId > 0 and has claimer)
     */
    function _isPayoutGroupActive(uint32 payoutId) internal view returns (bool) {
        return payoutId > 0 && payoutIdToClaimer[payoutId] != address(0);
    }

    /**
     * @dev Get payout destination from payout ID
     * @param payoutId The payout ID to look up
     * @return The payout destination address (defaults to claimer if not set, or address(0) if payout group is inactive)
     */
    function _getPayoutDestination(uint32 payoutId) internal view returns (address) {
        address destination = payoutIdToDestination[payoutId];
        return destination != address(0) ? destination : payoutIdToClaimer[payoutId];
    }
}


// --- File: @openzeppelin/contracts-v5/utils/Context.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.0.1) (utils/Context.sol)

pragma solidity ^0.8.20;

/**
 * @dev Provides information about the current execution context, including the
 * sender of the transaction and its data. While these are generally available
 * via msg.sender and msg.data, they should not be accessed in such a direct
 * manner, since when dealing with meta-transactions the account sending and
 * paying for execution may not be the actual sender (as far as an application
 * is concerned).
 *
 * This contract is only required for intermediate, library-like contracts.
 */
abstract contract Context {
    function _msgSender() internal view virtual returns (address) {
        return msg.sender;
    }

    function _msgData() internal view virtual returns (bytes calldata) {
        return msg.data;
    }

    function _contextSuffixLength() internal view virtual returns (uint256) {
        return 0;
    }
}


// --- File: contracts/lib/MultiplierGrowthLib.sol ---
// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { SharesLib } from "./SharesLib.sol";

/**
 * @title MultiplierGrowthLib
 * @notice Utility library for time-based multiplier growth calculations using compound interest
 * @dev Implements period-aligned compound interest: multiplier * (1 + rate)^periods
 *      Uses binary exponentiation (squaring) for O(log n) gas efficiency
 *
 *      PRECISION STRATEGY - 18 DECIMALS FOR INTERMEDIATE CALCULATIONS:
 *      ================================================================
 *      All intermediate calculations use 18 decimals (Ethereum standard) to maximize precision:
 *      - Input APR: 10 decimals (e.g., 0.05 × 10^10 = 500M for 5% APR)
 *      - Input/Output Multipliers: 12 decimals (e.g., 1.0 × 10^12 = 1T)
 *      - Intermediate calculations: 18 decimals (per-period rate, growth factor)
 *      - Final result: scaled back to 12 decimals
 *
 *      Why 18 decimals for intermediates?
 *      - Balanced representation: 18 decimals below + ~20 decimals above = ~38 total (fits in 128 bits)
 *      - Can represent values from 10^-18 to ~10^20 without overflow
 *      - Multiplication-safe: (10^38 × 10^38) / 10^18 = 10^58 < 10^77 (uint256 max)
 *
 *      APR SCALING (10 decimals):
 *      ==========================
 *      APR is stored at 10 decimals (e.g., 0.05 × 10^10 = 500M for 5% APR).
 *      The per-period rate is calculated directly from APR using the period length.
 *
 *      IMPORTANT: Cannot use Solidity's `**` operator for exponentiation.
 *      Example: (1.05e18)^365 would compute intermediate values that overflow uint256.
 *      Instead, we use binary exponentiation with rescaling at each step to maintain precision.
 */
library MultiplierGrowthLib {
    /**
     * @dev Project multiplier between two time points (bidirectional)
     * @notice Automatically handles both forward and backward projection based on time ordering.
     * @param knownMultiplier The multiplier value at knownTime (12 decimals)
     * @param apr The annual percentage rate at 10 decimals
     *            Example: for 5% APR: 500,000,000 (representing 0.05 × 10^10)
     * @param knownTime The timestamp when the multiplier value is known
     * @param targetTime The timestamp to project to (can be before or after knownTime)
     * @param periodLength Length of each compound period in seconds (e.g., 86400 = 1 day)
     * @param referenceTime Global reference time for period alignment
     * @return The projected multiplier value at targetTime (12 decimals)
     */
    function projectMultiplier(
        uint256 knownMultiplier,
        uint256 apr,
        uint256 knownTime,
        uint256 targetTime,
        uint256 periodLength,
        uint256 referenceTime
    ) internal pure returns (uint256) {
        if (periodLength == 0 || targetTime == knownTime) {
            return knownMultiplier;
        }

        if (targetTime > knownTime) {
            // Forward projection: grow from knownTime to targetTime
            uint256 periods = calculatePeriodsCrossed(knownTime, targetTime, periodLength, referenceTime);
            if (periods == 0) return knownMultiplier;

            uint256 perPeriodRate18 = (apr * periodLength * SharesLib.SCALE_10_TO_18) / SharesLib.SECONDS_PER_YEAR;
            uint256 base18 = SharesLib.PRECISION_18 + perPeriodRate18;
            uint256 growth18 = power(base18, periods);

            return (knownMultiplier * growth18) / SharesLib.PRECISION_18;
        } else {
            // Backward projection: undo growth from targetTime to knownTime
            uint256 periods = calculatePeriodsCrossed(targetTime, knownTime, periodLength, referenceTime);
            if (periods == 0) return knownMultiplier;

            uint256 perPeriodRate18 = (apr * periodLength * SharesLib.SCALE_10_TO_18) / SharesLib.SECONDS_PER_YEAR;
            uint256 base18 = SharesLib.PRECISION_18 + perPeriodRate18;
            uint256 growthFactor18 = power(base18, periods);

            return (knownMultiplier * SharesLib.PRECISION_18) / growthFactor18;
        }
    }

    /**
     * @dev Calculate number of complete period boundaries crossed
     * @param cachedTime Starting timestamp
     * @param currentTime Ending timestamp
     * @param periodLength Period duration in seconds
     * @param referenceTime Reference time for period alignment
     * @return Number of complete periods where period end time occurred
     */
    function calculatePeriodsCrossed(
        uint256 cachedTime,
        uint256 currentTime,
        uint256 periodLength,
        uint256 referenceTime
    ) internal pure returns (uint256) {
        // Early exit: if we haven't reached the reference time yet
        if (currentTime < referenceTime) {
            return 0;
        }

        // Calculate which period each timestamp falls in
        uint256 cachedPeriodNum = cachedTime >= referenceTime
            ? (cachedTime - referenceTime) / periodLength
            : 0;

        uint256 currentPeriodNum = (currentTime - referenceTime) / periodLength;

        // Early exit: haven't crossed to next period yet
        if (currentPeriodNum <= cachedPeriodNum) {
            return 0;
        }

        return currentPeriodNum - cachedPeriodNum;
    }

    /**
     * @dev High-precision binary exponentiation: base^exponent at 18 decimals
     * @param base Base value at 18 decimals (e.g., 1.05e18 for 1.05)
     * @param exponent Power to raise to
     * @return result = base^exponent at 18 decimals
     *
     * All inputs and outputs are at 18 decimal precision (Ethereum standard, like Wei).
     * This function maintains 18 decimals throughout - no scaling up or down.
     *
     * Algorithm: Repeated squaring method (binary exponentiation)
     * - For exponent = 13 (binary: 1101):
     *   result = base^8 * base^4 * base^1
     * - Only requires 4 iterations instead of 13
     *
     * Why 18 decimals? Optimal balance for uint256 arithmetic:
     * - Representation space: ~38 decimal digits fit in 128 bits (2^128 ≈ 3.4 × 10^38)
     * - Balanced split: 18 decimals below decimal point + ~20 decimals above
     * - Decimal value range: 10^-18 (precision) to 10^20 (magnitude)
     * - Storage range: 1 to ~10^38 (fits in 128 bits)
     * - Multiplication safety: 128 bits × 128 bits = 256 bits (fits in uint256)
     * - Example: (10^38 × 10^38) / 10^18 = 10^58 < 10^77 (uint256 max)
     *
     * Gas cost: O(log exponent)
     * - 365 periods: ~9 iterations (~180K gas)
     * - vs naive loop: 365 iterations (~7.3M gas)
     *
     * Overflow protection: Explicit checks ensure values stay < 2^128 before multiplication
     * Gas optimization: Uses unchecked math after explicit bounds checking (~180-540 gas savings)
     */
    function power(uint256 base, uint256 exponent) internal pure returns (uint256 result) {
        // Safety threshold: values must stay below 2^128 to prevent overflow
        // When multiplying: 2^128 × 2^128 = 2^256 (exactly fits in uint256)
        uint256 MAX_SAFE = type(uint128).max; // 2^128 - 1 ≈ 3.4 × 10^38

        // Base cases
        if (exponent == 0) {
            return SharesLib.PRECISION_18; // x^0 = 1 at 18 decimals
        }
        if (exponent == 1) {
            return base; // x^1 = x
        }

        // Initialize result to 1.0 at 18 decimals
        result = SharesLib.PRECISION_18;

        // Binary exponentiation using repeated squaring
        // Invariant maintained: original_base^original_exponent = result * base^exponent
        while (exponent > 0) {
            // If exponent is odd, multiply result by current base
            if (exponent % 2 == 1) {
                // Explicit overflow check: ensure both operands < 2^128
                if (result > MAX_SAFE || base > MAX_SAFE) {
                    revert("MultiplierGrowth: value exceeds 2^128");
                }
                // Safe to use unchecked: 2^128 × 2^128 = 2^256 (fits in uint256)
                unchecked {
                    result = (result * base) / SharesLib.PRECISION_18;
                }
            }

            // Halve the exponent (division cannot overflow)
            unchecked {
                exponent = exponent / 2;
            }

            // Square the base (only if we'll use it)
            if (exponent > 0) {
                // Explicit overflow check before squaring
                if (base > MAX_SAFE) {
                    revert("MultiplierGrowth: base exceeds 2^128 before squaring");
                }
                // Safe to use unchecked: 2^128 × 2^128 = 2^256 (fits in uint256)
                unchecked {
                    base = (base * base) / SharesLib.PRECISION_18;
                }
            }
        }

        return result; // Result is at 18 decimals
    }

    /**
     * @dev Binary exponentiation at multiplier precision (12 decimals)
     * Scales to 18 decimals, calculates power, then scales back to 12 decimals
     * @param base Base value (12 decimals, e.g., 1.05e12 for 1.05)
     * @param exponent Power to raise to
     * @return result = base^exponent (12 decimals)
     */
    function powerAtMultPrecision(uint256 base, uint256 exponent) internal pure returns (uint256) {
        uint256 scaleTo18 = SharesLib.PRECISION_18 / SharesLib.MULT_BASE; // 1e6
        uint256 base18 = base * scaleTo18;
        uint256 result18 = power(base18, exponent);
        return result18 / scaleTo18;
    }
}


// --- File: @openzeppelin/contracts-v5/utils/Address.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.5.0) (utils/Address.sol)

pragma solidity ^0.8.20;

import {Errors} from "./Errors.sol";
import {LowLevelCall} from "./LowLevelCall.sol";

/**
 * @dev Collection of functions related to the address type
 */
library Address {
    /**
     * @dev There's no code at `target` (it is not a contract).
     */
    error AddressEmptyCode(address target);

    /**
     * @dev Replacement for Solidity's `transfer`: sends `amount` wei to
     * `recipient`, forwarding all available gas and reverting on errors.
     *
     * https://eips.ethereum.org/EIPS/eip-1884[EIP1884] increases the gas cost
     * of certain opcodes, possibly making contracts go over the 2300 gas limit
     * imposed by `transfer`, making them unable to receive funds via
     * `transfer`. {sendValue} removes this limitation.
     *
     * https://consensys.net/diligence/blog/2019/09/stop-using-soliditys-transfer-now/[Learn more].
     *
     * IMPORTANT: because control is transferred to `recipient`, care must be
     * taken to not create reentrancy vulnerabilities. Consider using
     * {ReentrancyGuard} or the
     * https://solidity.readthedocs.io/en/v0.8.20/security-considerations.html#use-the-checks-effects-interactions-pattern[checks-effects-interactions pattern].
     */
    function sendValue(address payable recipient, uint256 amount) internal {
        if (address(this).balance < amount) {
            revert Errors.InsufficientBalance(address(this).balance, amount);
        }
        if (LowLevelCall.callNoReturn(recipient, amount, "")) {
            // call successful, nothing to do
            return;
        } else if (LowLevelCall.returnDataSize() > 0) {
            LowLevelCall.bubbleRevert();
        } else {
            revert Errors.FailedCall();
        }
    }

    /**
     * @dev Performs a Solidity function call using a low level `call`. A
     * plain `call` is an unsafe replacement for a function call: use this
     * function instead.
     *
     * If `target` reverts with a revert reason or custom error, it is bubbled
     * up by this function (like regular Solidity function calls). However, if
     * the call reverted with no returned reason, this function reverts with a
     * {Errors.FailedCall} error.
     *
     * Returns the raw returned data. To convert to the expected return value,
     * use https://solidity.readthedocs.io/en/latest/units-and-global-variables.html?highlight=abi.decode#abi-encoding-and-decoding-functions[`abi.decode`].
     *
     * Requirements:
     *
     * - `target` must be a contract.
     * - calling `target` with `data` must not revert.
     */
    function functionCall(address target, bytes memory data) internal returns (bytes memory) {
        return functionCallWithValue(target, data, 0);
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but also transferring `value` wei to `target`.
     *
     * Requirements:
     *
     * - the calling contract must have an ETH balance of at least `value`.
     * - the called Solidity function must be `payable`.
     */
    function functionCallWithValue(address target, bytes memory data, uint256 value) internal returns (bytes memory) {
        if (address(this).balance < value) {
            revert Errors.InsufficientBalance(address(this).balance, value);
        }
        bool success = LowLevelCall.callNoReturn(target, value, data);
        if (success && (LowLevelCall.returnDataSize() > 0 || target.code.length > 0)) {
            return LowLevelCall.returnData();
        } else if (success) {
            revert AddressEmptyCode(target);
        } else if (LowLevelCall.returnDataSize() > 0) {
            LowLevelCall.bubbleRevert();
        } else {
            revert Errors.FailedCall();
        }
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but performing a static call.
     */
    function functionStaticCall(address target, bytes memory data) internal view returns (bytes memory) {
        bool success = LowLevelCall.staticcallNoReturn(target, data);
        if (success && (LowLevelCall.returnDataSize() > 0 || target.code.length > 0)) {
            return LowLevelCall.returnData();
        } else if (success) {
            revert AddressEmptyCode(target);
        } else if (LowLevelCall.returnDataSize() > 0) {
            LowLevelCall.bubbleRevert();
        } else {
            revert Errors.FailedCall();
        }
    }

    /**
     * @dev Same as {xref-Address-functionCall-address-bytes-}[`functionCall`],
     * but performing a delegate call.
     */
    function functionDelegateCall(address target, bytes memory data) internal returns (bytes memory) {
        bool success = LowLevelCall.delegatecallNoReturn(target, data);
        if (success && (LowLevelCall.returnDataSize() > 0 || target.code.length > 0)) {
            return LowLevelCall.returnData();
        } else if (success) {
            revert AddressEmptyCode(target);
        } else if (LowLevelCall.returnDataSize() > 0) {
            LowLevelCall.bubbleRevert();
        } else {
            revert Errors.FailedCall();
        }
    }

    /**
     * @dev Tool to verify that a low level call to smart-contract was successful, and reverts if the target
     * was not a contract or bubbling up the revert reason (falling back to {Errors.FailedCall}) in case
     * of an unsuccessful call.
     *
     * NOTE: This function is DEPRECATED and may be removed in the next major release.
     */
    function verifyCallResultFromTarget(
        address target,
        bool success,
        bytes memory returndata
    ) internal view returns (bytes memory) {
        // only check if target is a contract if the call was successful and the return data is empty
        // otherwise we already know that it was a contract
        if (success && (returndata.length > 0 || target.code.length > 0)) {
            return returndata;
        } else if (success) {
            revert AddressEmptyCode(target);
        } else if (returndata.length > 0) {
            LowLevelCall.bubbleRevert(returndata);
        } else {
            revert Errors.FailedCall();
        }
    }

    /**
     * @dev Tool to verify that a low level call was successful, and reverts if it wasn't, either by bubbling the
     * revert reason or with a default {Errors.FailedCall} error.
     */
    function verifyCallResult(bool success, bytes memory returndata) internal pure returns (bytes memory) {
        if (success) {
            return returndata;
        } else if (returndata.length > 0) {
            LowLevelCall.bubbleRevert(returndata);
        } else {
            revert Errors.FailedCall();
        }
    }
}


// --- File: contracts/lib/EIP2612.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { PaxosBaseAbstract } from "./PaxosBaseAbstract.sol";
import { EIP712Domain } from "./EIP712Domain.sol";
import { EIP2612Definitions } from "./EIP2612Definitions.sol";
import { SignatureChecker } from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

/**
 * @title EIP2612 contract
 * @dev An abstract contract to provide EIP2612 functionality.
 * @custom:security-contact smart-contract-security@paxos.com
 */
abstract contract EIP2612 is PaxosBaseAbstract, EIP712Domain, EIP2612Definitions {
    mapping(address => uint256) internal _nonces;
    // Storage gap: https://docs.openzeppelin.com/upgrades-plugins/1.x/writing-upgradeable#storage-gaps
    uint256[10] __gap_EIP2612;

    /**
     * @notice Nonces for permit
     * @param owner Token owner's address
     * @return Next nonce
     */
    function nonces(address owner) external view returns (uint256) {
        return _nonces[owner];
    }

    /**
     * @notice Update allowance with a signed permit
     * @param owner     Token owner's address (Authorizer)
     * @param spender   Spender's address
     * @param value     Amount of allowance
     * @param deadline  The time at which this expires (unix time)
     * @param v         v of the signature
     * @param r         r of the signature
     * @param s         s of the signature
     */
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused isNonZeroAddress(owner) isNonZeroAddress(spender) {
        bytes memory signature = abi.encodePacked(r, s, v);
        _permit(owner, spender, value, deadline, signature);
    }

    /**
     * @notice Update allowance with a signed permit
     * @param owner     Token owner's address (Authorizer)
     * @param spender   Spender's address
     * @param value     Amount of allowance
     * @param deadline  The time at which this expires (unix time)
     * @param signature Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        bytes memory signature
    ) external whenNotPaused isNonZeroAddress(owner) isNonZeroAddress(spender) {
        _permit(owner, spender, value, deadline, signature);
    }

    /**
     * @dev Internal function to execute a permit with a signed authorization using bytes signature
     * @param owner     Token owner's address (Authorizer)
     * @param spender   Spender's address
     * @param value     Amount of allowance
     * @param deadline  The time at which this expires (unix time)
     * @param signature Signature byte array produced by an EOA wallet or a contract wallet
     */
    function _permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        bytes memory signature
    ) internal {
        if (deadline < block.timestamp) revert PermitExpired();
        if (_isAddrFrozen(spender) || _isAddrFrozen(owner)) revert AddressFrozen();

        bytes32 digest = keccak256(abi.encodePacked(
            EIP712_VERSION_PREFIX,
            DOMAIN_SEPARATOR(),
            keccak256(abi.encode(PERMIT_TYPEHASH, owner, spender, value, _nonces[owner]++, deadline))
        ));

        if (!SignatureChecker.isValidSignatureNow(owner, digest, signature)) revert InvalidSignature();

        _approve(owner, spender, value);
    }

    /**
     * @notice Cancel one or more pending permits
     * @dev This function increments the caller's nonce by the specified count,
     * effectively invalidating all permits signed with nonces from the current
     * nonce up to (current + count - 1).
     *
     * Provides a mechanism to cancel pending EIP-2612 permits before expiry.
     *
     * @param count Number of permits to cancel (must be > 0 and <= MAX_NONCE_INCREMENT)
     *
     * Example:
     * - Current nonce: 5
     * - Call cancelPermits(3)
     * - New nonce: 8
     * - Canceled permits: those signed with nonces 5, 6, and 7
     */
    function cancelPermits(uint256 count) external whenNotPaused {
        if (_isAddrFrozen(msg.sender)) revert AddressFrozen();
        if (count == 0 || count > MAX_NONCE_INCREMENT) revert InvalidNonceCount();

        _nonces[msg.sender] += count;
        emit PermitInvalidated(msg.sender, _nonces[msg.sender]);
    }
}


// --- File: contracts/stablecoins/PYUSD.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;


import { PaxosTokenV2 } from "./../PaxosTokenV2.sol";

/**
 * @title PYUSD Smart contract
 * @dev This contract is a {PaxosTokenV2} ERC20 token.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract PYUSD is PaxosTokenV2 {
    /*
     * @dev Returns the name of the token.
     */
    function name() public view virtual override returns (string memory) {
        return "PayPal USD";
    }

    /*
     * @dev Returns the symbol of the token.
     */
    function symbol() public view virtual override returns (string memory) {
        return "PYUSD";
    }

    /*
     * @dev Returns the decimal count of the token.
     */
    function decimals() public view virtual override returns (uint8) {
        return 6;
    }
}


// --- File: contracts/lib/EIP2612Definitions.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @title EIP2612Definitions
 * @dev Shared constants and errors for EIP-2612 (Permit) functionality
 * @notice This contract only defines constants and errors - no storage or functions
 * @custom:security-contact smart-contract-security@paxos.com
 */
abstract contract EIP2612Definitions {
    // keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)")
    bytes32 public constant PERMIT_TYPEHASH = 0x6e71edae12b1b97f4d1f60370fef10105fa2faae0126114a169c64845d6126c9;
    
    // Maximum number of permits that can be canceled in a single transaction
    uint256 public constant MAX_NONCE_INCREMENT = 100;

    /**
     * @dev Emitted when an owner invalidates their nonces to cancel pending permits
     * @param owner The address whose nonces were invalidated
     * @param newNonce The new nonce value after invalidation
     */
    event PermitInvalidated(address indexed owner, uint256 newNonce);

    error PermitExpired();
    error InvalidNonceCount();
}


// --- File: contracts/lib/EIP712.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @title EIP712
 * @notice A library that provides EIP712 helper functions
 * @custom:security-contact smart-contract-security@paxos.com
 */
library EIP712 {
    // keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)")
    bytes32 public constant EIP712_DOMAIN_TYPEHASH = 0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f;

    /**
     * @notice Make EIP712 domain separator
     * @param name      Contract name
     * @param version   Contract version
     * @return Domain separator
     */
    function _makeDomainSeparator(string memory name, string memory version) internal view returns (bytes32) {
        return
            keccak256(
                abi.encode(
                    EIP712_DOMAIN_TYPEHASH,
                    keccak256(bytes(name)),
                    keccak256(bytes(version)),
                    block.chainid,
                    address(this)
                )
            );
    }
}


// --- File: contracts/PaxosTokenClaimableRewards.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

// EIP2612 and EIP3009 storage in BaseStorageV3 for shared facet access
// DOMAIN_SEPARATOR_DEPRECATED from BaseStorageV3, PaxosBaseAbstract provides modifiers
import { PaxosBaseAbstract } from "./lib/PaxosBaseAbstract.sol";
import { EIP712 } from "./lib/EIP712.sol";
import { ClaimableRewardsBase } from "./ClaimableRewardsBase.sol";
import { StorageLib } from "./lib/StorageLib.sol";
import { Roles } from "./lib/Roles.sol";

/**
 * @title PaxosTokenClaimableRewards
 * @dev this contract is a Pausable ERC20 token with Burn and Mint
 * controlled by a `SupplyControl` contract.
 * NOTE: The storage defined here will actually be held in the Proxy
 * contract and all calls to this contract should be made through
 * the proxy, including admin actions done as owner or supplyController.
 * Any call to transfer against this contract should fail
 * with insufficient funds since no tokens will be issued there.
 * @custom:security-contact smart-contract-security@paxos.com
 *
 * ARCHITECTURE:
 * ============
 * This contract inherits from ClaimableRewardsBase, which provides:
 * - All storage contracts (BaseStorageV3, ClaimableRewardsStorageV3)
 * - All event contracts (ClaimableRewardsEvents, TokenAdminEvents)
 * - AccessControl functionality
 * - All claimable rewards business logic (transfer, balance updates, claims)
 */
contract PaxosTokenClaimableRewards is PaxosBaseAbstract, ClaimableRewardsBase {
    // PaxosBaseAbstract provides modifiers (isNonZeroAddress, etc.)
    // ClaimableRewardsBase provides all business logic and storage

    /**
     * EVENTS
     * NOTE: ERC20 events (Transfer, Approval) are inherited from ClaimableRewardsBase
     */

    // NOTE: Admin events (Pause, Unpause, Freeze, Supply Control, etc.) are inherited from TokenAdminEvents contract
    // NOTE: V3 Claimable Rewards events are inherited from ClaimableRewardsEvents contract

    /**
     * ERRORS
     * NOTE: InsufficientFunds is inherited from ClaimableRewardsBase
     * NOTE: AddressFrozen, AlreadyPaused, AlreadyUnPaused are inherited from PaxosBaseAbstract (via ClaimableRewardsBase)
     */
    error OnlySupplyController();
    error AddressNotFrozen();
    error ZeroValue();
    error InsufficientAllowance();
    error SupplyControllerUnchanged();
    error OnlySupplyControllerOrOwner();
    error BadDestination();
    error FacetNotFound();

    /**
     * @dev Struct to bundle a facet address with its selectors for initialization.
     * Similar to Diamond standard's FacetCut but simplified for this use case.
     */
    struct FacetCut {
        address facet;
        bytes4[] selectors;
    }

    /**
     * @dev Struct to bundle V3 role addresses for initialization.
     * Used to avoid stack too deep errors with many parameters.
     */
    struct V3RoleAddresses {
        address multAdmin;           // MULT_ADMIN_ROLE
        address multRateAdmin;       // MULT_RATE_ROLE
        address payoutGroupAdmin;    // PAYOUT_GROUP_ADMIN_ROLE
        address payoutGroupRegistrar; // PAYOUT_GROUP_REGISTRAR_ROLE
        address claimOperator;       // CLAIM_OPERATOR_ROLE
        address claimAdmin;          // CLAIM_ADMIN_ROLE
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * External Functions
     */

    /**
     * Public Functions
     */

    /**
     * @notice Initialize the contract.
     * @dev Wrapper around {_initialize}. This is useful to get the version before
     * it is updated by {reinitializer}. Registers facets atomically during initialization
     * so contract is fully functional immediately.
     * @param initialDelay Initial delay for changing the owner
     * @param initialOwner Address of the initial owner (receives DEFAULT_ADMIN_ROLE)
     * @param pauser Address of the pauser (receives PAUSE_ROLE)
     * @param assetProtector Address of the asset protector (receives ASSET_PROTECTION_ROLE)
     * @param facetCuts Array of FacetCut structs mapping facet addresses to their selectors
     * @param claimSource Address to use as claim source (where rewards come from)
     * @param minRate Minimum APR bound (10 decimals, e.g., 0 for no minimum)
     * @param maxRate Maximum APR bound (10 decimals, e.g., type(uint40).max for unlimited)
     * @param v3Roles Struct containing addresses for V3 roles (multAdmin, multRateAdmin, etc.)
     */
    function initialize(
        uint48 initialDelay,
        address initialOwner,
        address pauser,
        address assetProtector,
        FacetCut[] calldata facetCuts,
        address claimSource,
        uint256 minRate,
        uint256 maxRate,
        V3RoleAddresses calldata v3Roles
    ) public {
        uint64 pastVersion = _getInitializedVersion();
        _initialize(
            pastVersion, initialDelay, initialOwner, pauser, assetProtector,
            facetCuts, claimSource, minRate, maxRate, v3Roles
        );
    }

    /**
     * @notice Returns the total supply of the token (sum of all balances).
     * @dev Standard ERC20 behavior: totalSupply = sum of all account balances.
     *      Does NOT include unclaimed rewards (those are transferred from claim source during claims).
     * @return An uint256 representing the total supply.
     */
    function totalSupply() public view returns (uint256) {
        return totalSupply_;
    }

    /**
     * @notice Execute a transfer
     * @dev Transfer token to the specified address from msg.sender
     * @param to The address to transfer to
     * @param value The amount to be transferred
     * @return True if successful
     */
    function transfer(address to, uint256 value) public whenNotPaused returns (bool) {
        _transfer(msg.sender, to, value);
        return true;
    }

    /**
     * @notice Gets the ERC20 balance of the specified address (base balance only, excludes unclaimed rewards)
     * @dev This follows ERC20 standard - unclaimed rewards are NEVER included in balanceOf
     * @param addr The address to query the the balance of
     * @return An uint256 representing the ERC20 balance owned by the passed address
     */
    function balanceOf(address addr) public view returns (uint256) {
        return _getBalance(addr);
    }

    /**
     * @notice Transfer tokens from one address to another
     * @param from address The address which you want to send tokens from
     * @param to address The address which you want to transfer to
     * @param value uint256 the amount of tokens to be transferred
     * @return True if successful
     */
    function transferFrom(address from, address to, uint256 value) public whenNotPaused returns (bool) {
        if (_isAddrFrozen(msg.sender)) revert AddressFrozen();
        _transferFromAllowance(from, to, value);
        return true;
    }

    /**
     * @notice Transfer tokens from one set of addresses to another in a single transaction
     * @param from addres[] The addresses which you want to send tokens from
     * @param to address[] The addresses which you want to transfer to
     * @param value uint256[] The amounts of tokens to be transferred
     * @return True if successful
     */
    function transferFromBatch(
        address[] calldata from,
        address[] calldata to,
        uint256[] calldata value
    ) public whenNotPaused returns (bool) {
        // Validate length of each parameter with "_from" argument to make sure lengths of all input arguments are the same.
        if (to.length != from.length || value.length != from.length) revert ArgumentLengthMismatch();
        if (_isAddrFrozen(msg.sender)) revert AddressFrozen();
        for (uint16 i = 0; i < from.length; i++) {
            _transferFromAllowance(from[i], to[i], value[i]);
        }
        return true;
    }

    /**
     * @notice Set allowance of spender to spend tokens on behalf of msg.sender
     * @dev Approve the passed address to spend the specified amount of tokens on behalf of msg.sender.
     * Beware that changing an allowance with this method brings the risk that someone may use both the old
     * and the new allowance by unfortunate transaction ordering. One possible solution to mitigate this
     * race condition is to first reduce the spender's allowance to 0 and set the desired value afterwards:
     * https://github.com/ethereum/EIPs/issues/20#issuecomment-263524729
     * @param spender The address which will spend the funds
     * @param value The amount of tokens to be spent
     * @return True if successful
     */
    function approve(address spender, uint256 value) public whenNotPaused isNonZeroAddress(spender) returns (bool) {
        if (_isAddrFrozen(spender) || _isAddrFrozen(msg.sender)) revert AddressFrozen();
        _approve(msg.sender, spender, value);
        return true;
    }

    /**
     * @notice Increase the allowance of spender to spend tokens on behalf of msg.sender
     * @dev Increase the amount of tokens that an owner allowed to a spender.
     * To increment allowed value is better to use this function to avoid 2 calls (and wait until the first transaction
     * is mined) instead of approve.
     * @param spender The address which will spend the funds
     * @param addedValue The amount of tokens to increase the allowance by
     * @return True if successful
     */
    function increaseApproval(address spender, uint256 addedValue) public whenNotPaused returns (bool) {
        if (_isAddrFrozen(spender) || _isAddrFrozen(msg.sender)) revert AddressFrozen();
        if (addedValue == 0) revert ZeroValue();
        allowed[msg.sender][spender] += addedValue;
        emit Approval(msg.sender, spender, allowed[msg.sender][spender]);
        return true;
    }

    /**
     * @notice Decrease the allowance of spender to spend tokens on behalf of msg.sender
     * @dev Decrease the amount of tokens that an owner allowed to a spender.
     * To decrement allowed value is better to use this function to avoid 2 calls (and wait until the first transaction
     * is mined) instead of approve.
     * @param spender The address which will spend the funds
     * @param subtractedValue The amount of tokens to decrease the allowance by
     * @return True if successful
     */
    function decreaseApproval(address spender, uint256 subtractedValue) public whenNotPaused returns (bool) {
        if (_isAddrFrozen(spender) || _isAddrFrozen(msg.sender)) revert AddressFrozen();
        if (subtractedValue == 0) revert ZeroValue();
        if (subtractedValue > allowed[msg.sender][spender]) {
            allowed[msg.sender][spender] = 0;
        } else {
            allowed[msg.sender][spender] -= subtractedValue;
        }
        emit Approval(msg.sender, spender, allowed[msg.sender][spender]);
        return true;
    }

    /**
     * @dev Get the amount of token allowance that an owner allowed to a spender
     * @param owner address The address which owns the funds
     * @param spender address The address which will spend the funds
     * @return A uint256 specifying the amount of tokens still available for the spender
     */
    function allowance(address owner, address spender) public view returns (uint256) {
        return allowed[owner][spender];
    }

    /**
     * @notice Increases the total supply by minting tokens to a specified address
     * @dev V2-compatible mint function. Function is marked virtual to aid in testing, but is never overridden on the actual token.
     * @param value The number of tokens to add
     * @param mintToAddress Address to mint tokens to
     * @return success A boolean that indicates if the operation was successful
     */
    function increaseSupplyToAddress(uint256 value, address mintToAddress) public virtual returns (bool success) {
        if (_isAddrFrozen(mintToAddress)) revert AddressFrozen();
        supplyControl.canMintToAddress(mintToAddress, value, msg.sender);

        totalSupply_ += value;

        // Update aggregated balance if this address has a payout address
        TokenAccountData memory wallet = _getBalanceData(mintToAddress);
        uint256 newBalance = uint256(wallet.balance) + value;

        // Update wallet with payout group (handles invalid payout cleanup internally)
        uint40 currentTime = uint40(block.timestamp);
        _updateWalletWithPayoutGroup(mintToAddress, wallet, newBalance, currentTime);

        emit SupplyIncreased(mintToAddress, value);
        emit Transfer(address(0), mintToAddress, value);
        return true;
    }

    /**
     * @dev Wrapper around 'increaseSupplyToAddress' to extend the API
     * @param value The number of tokens to add.
     * @return success A boolean that indicates if the operation was successful
     */
    function increaseSupply(uint256 value) public returns (bool success) {
        return increaseSupplyToAddress(value, msg.sender);
    }

    /**
     * @dev Wrapper around `increaseSupplyToAddress` to extend the API
     * @param account Address to mint tokens to
     * @param amount The number of tokens to add
     */
    function mint(address account, uint256 amount) public {
        increaseSupplyToAddress(amount, account);
    }

    /**
     * @notice Decreases the total supply by burning tokens from a specified address
     * @dev V2-compatible burn function. Function is marked virtual to aid in testing, but is never overridden on the actual token.
     * @param value The number of tokens to remove
     * @param burnFromAddress Address to burn tokens from
     * @return success A boolean that indicates if the operation was successful
     */
    function decreaseSupplyFromAddress(uint256 value, address burnFromAddress) public virtual returns (bool success) {
        if (_isAddrFrozen(burnFromAddress)) revert AddressFrozen();
        supplyControl.canBurnFromAddress(burnFromAddress, msg.sender);
        uint256 currentBalance = _getBalance(burnFromAddress);
        if (value > currentBalance) revert InsufficientFunds();

        totalSupply_ -= value;

        // Update aggregated balance if this address has a payout address
        TokenAccountData memory wallet = _getBalanceData(burnFromAddress);
        uint256 newBalance = currentBalance - value;

        // Update wallet with payout group (handles invalid payout cleanup internally)
        uint40 currentTime = uint40(block.timestamp);
        _updateWalletWithPayoutGroup(burnFromAddress, wallet, newBalance, currentTime);

        emit SupplyDecreased(burnFromAddress, value);
        emit Transfer(burnFromAddress, address(0), value);
        return true;
    }

    /**
     * @dev Wrapper around 'decreaseSupplyFromAddress' to extend the API
     * @param value The number of tokens to remove.
     * @return success A boolean that indicates if the operation was successful
     */
    function decreaseSupply(uint256 value) public returns (bool success) {
        return decreaseSupplyFromAddress(value, msg.sender);
    }

    /**
     * @dev Wrapper around `decreaseSupply` to extend the API
     * @param amount The number of tokens to remove
     */
    function burn(uint256 amount) public {
        decreaseSupply(amount);
    }

    /**
     * Internal Functions
     */

    /**
     * @dev See {PaxosBaseAbstract-_isPaused}
     * @dev Override required to resolve multiple inheritance (PaxosBaseAbstract + ClaimableRewardsBase)
     */
    function _isPaused() internal view override(PaxosBaseAbstract, ClaimableRewardsBase) returns (bool) {
        return super._isPaused();
    }

    /**
     * @dev See {PaxosBaseAbstract-_isAddrFrozen}
     * @dev Override required to resolve multiple inheritance (PaxosBaseAbstract + ClaimableRewardsBase)
     */
    function _isAddrFrozen(address addr) internal view override(PaxosBaseAbstract, ClaimableRewardsBase) returns (bool) {
        return super._isAddrFrozen(addr);
    }

    /**
     * @dev Internal function to transfer balances from => to.
     * Internal to the contract - see transferFrom and transferFromBatch.
     * @param from address The address which you want to send tokens from
     * @param to address The address which you want to transfer to
     * @param value uint256 the amount of tokens to be transferred
     */
    function _transferFromAllowance(address from, address to, uint256 value) internal {
        if (value > allowed[from][msg.sender]) revert InsufficientAllowance();
        _transfer(from, to, value);
        allowed[from][msg.sender] -= value;
    }

    /**
     * @dev See {PaxosBaseAbstract-_approve}
     * @dev Override required to resolve multiple inheritance (PaxosBaseAbstract + ClaimableRewardsBase)
     */
    function _approve(address owner, address spender, uint256 value) internal override(PaxosBaseAbstract, ClaimableRewardsBase) {
        super._approve(owner, spender, value);
    }

    /**
     * @dev See {PaxosBaseAbstract-_transfer}
     * @dev Override required to resolve multiple inheritance (PaxosBaseAbstract + ClaimableRewardsBase)
     * Delegates to ClaimableRewardsBase implementation
     */
    function _transfer(address from, address to, uint256 value) internal override(PaxosBaseAbstract, ClaimableRewardsBase) {
        super._transfer(from, to, value);
    }

    /**
     * Private Functions
     */

    /**
     * @dev Called on deployment, can only be called once. If the contract is ever upgraded,
     * the version in reinitializer will be incremented and additional initialization logic
     * can be added for the new version.
     * @param pastVersion Previous contract version
     * @param initialDelay Initial delay for changing the owner
     * @param initialOwner Address of the initial owner
     * @param pauser Address of the pauser
     * @param assetProtector Address of the asset protector
     * @param facetCuts Array of FacetCut structs mapping facet addresses to their selectors
     * @param claimSource Address to use as claim source
     * @param minRate Minimum APR bound (10 decimals)
     * @param maxRate Maximum APR bound (10 decimals)
     * @param v3Roles Struct containing addresses for V3 roles
     * @custom:oz-upgrades-validate-as-initializer
     */
    function _initialize(
        uint64 pastVersion,
        uint48 initialDelay,
        address initialOwner,
        address pauser,
        address assetProtector,
        FacetCut[] calldata facetCuts,
        address claimSource,
        uint256 minRate,
        uint256 maxRate,
        V3RoleAddresses calldata v3Roles
    ) private reinitializer(3) {
        _initializeV1(pastVersion);
        _initializeV2(initialDelay, initialOwner, pauser, assetProtector);
        _initializeV3WithConfig(claimSource, minRate, maxRate, v3Roles);
        _registerFacets(facetCuts);
    }

    /**
     * @dev Called on deployment to initialize V1 state. If contract already initialized,
     * it returns immediately.
     * @param pastVersion Previous contract version
     */
    function _initializeV1(uint64 pastVersion) private {
        if (pastVersion < 1 && !initializedV1) {
            totalSupply_ = 0;
            initializedV1 = true;
        }
    }

    /**
     * @dev Called on deployment to initialize V2 state
     * @param initialDelay Initial delay for changing the owner
     * @param initialOwner Address of the initial owner
     * @param pauser Address of the pauser
     * @param assetProtector Address of the assetProtector
     */
    function _initializeV2(
        uint48 initialDelay,
        address initialOwner,
        address pauser,
        address assetProtector
    ) private isNonZeroAddress(pauser) isNonZeroAddress(assetProtector) {
        __AccessControlDefaultAdminRules_init(initialDelay, initialOwner);
        _grantRole(Roles.PAUSE_ROLE, pauser);
        _grantRole(Roles.ASSET_PROTECTION_ROLE, assetProtector);
    }

    /**
     * @dev Initialize V3 state with claimable rewards functionality AND register facets atomically.
     * This ensures that facet functions work immediately after upgrade with no gap.
     *
     * V2→V3 UPGRADE COMPATIBILITY:
     * This public function allows V2 contracts to be upgraded to V3 atomically.
     *
     * @param facetCuts Array of FacetCut structs mapping facet addresses to their selectors
     * @param claimSource Address to use as claim source (where rewards come from)
     * @param minRate Minimum APR bound (10 decimals, e.g., 0 for no minimum)
     * @param maxRate Maximum APR bound (10 decimals, e.g., type(uint40).max for unlimited)
     * @param v3Roles Struct containing addresses for V3 roles (multAdmin, multRateAdmin, etc.)
     */
    function initializeV3(
        FacetCut[] calldata facetCuts,
        address claimSource,
        uint256 minRate,
        uint256 maxRate,
        V3RoleAddresses calldata v3Roles
    ) external reinitializer(3) {
        _initializeV3WithConfig(claimSource, minRate, maxRate, v3Roles);
        _registerFacets(facetCuts);
    }

    /**
     * @dev Private function to initialize V3 state with claimable rewards functionality.
     * This includes role grants, multiplier setup, and global configuration with provided values.
     * @param claimSource Address to use as claim source
     * @param minRate Minimum APR bound (10 decimals)
     * @param maxRate Maximum APR bound (10 decimals)
     * @param v3Roles Struct containing addresses for V3 roles
     */
    function _initializeV3WithConfig(
        address claimSource,
        uint256 minRate,
        uint256 maxRate,
        V3RoleAddresses calldata v3Roles
    ) private {
        // Use shared validation functions (same as setClaimSource and setRateBoundsByAPR)
        _validateClaimSource(claimSource);
        _validateRateBounds(minRate, maxRate);

        // Grant multiplier management roles
        _grantRole(Roles.MULT_ADMIN_ROLE, v3Roles.multAdmin);
        _grantRole(Roles.MULT_RATE_ROLE, v3Roles.multRateAdmin);

        // Grant payout group management roles
        _grantRole(Roles.PAYOUT_GROUP_ADMIN_ROLE, v3Roles.payoutGroupAdmin);
        _grantRole(Roles.PAYOUT_GROUP_REGISTRAR_ROLE, v3Roles.payoutGroupRegistrar);

        // Grant claim roles
        _grantRole(Roles.CLAIM_OPERATOR_ROLE, v3Roles.claimOperator);
        _grantRole(Roles.CLAIM_ADMIN_ROLE, v3Roles.claimAdmin);

        // Initialize multiplier linked list tracking (no pre-created multipliers)
        // Multipliers must be created via createMultiplier() after setting rate bounds
        nextMultiplierId = 1;       // First multiplier will be ID 1
        firstActiveId = 0;          // Empty list
        activeMultiplierCount = 0;  // No multipliers

        // Initialize period settings (hot path)
        globalTransferSettings.maturityPeriod = StorageLib.toUint32RewardPeriod(86400); // 1 day default
        globalTransferSettings.partnerSignedRegistrationsEnabled = false; // Disabled by default
        globalTransferSettings.referenceTime = 0; // Unix epoch (UTC midnight aligned)

        // Initialize admin config settings with PROVIDED values
        adminConfig.claimSource = claimSource;
        adminConfig.minRate = StorageLib.toUint40APR(minRate);
        adminConfig.maxRate = StorageLib.toUint40APR(maxRate);

        // Initialize nextPayoutId (must be in initializer for upgrade safety)
        nextPayoutId = 1; // Start at 1 since 0 means "no payout group"
    }

    /**
     * @dev Register all facet selectors atomically.
     * Selectors are passed as calldata arrays to avoid hardcoding them in bytecode,
     * significantly reducing contract size. Emits FacetUpdate for each selector.
     *
     * @param facetCuts Array of FacetCut structs mapping facet addresses to their selectors
     */
    function _registerFacets(FacetCut[] calldata facetCuts) private {
        for (uint256 i = 0; i < facetCuts.length; ) {
            address facet = facetCuts[i].facet;
            bytes4[] calldata selectors = facetCuts[i].selectors;
            for (uint256 j = 0; j < selectors.length; ) {
                facets[selectors[j]] = facet;
                emit FacetUpdate(selectors[j], facet);
                unchecked { ++j; }
            }
            unchecked { ++i; }
        }
    }

    // =============================================================
    // DIAMOND FACET SUPPORT
    // =============================================================

    /**
     * @dev Mapping from function selector to facet address
     */
    mapping(bytes4 => address) public facets;

    /**
     * @dev Event emitted when facet is added/updated/removed
     */
    event FacetUpdate(bytes4 indexed selector, address indexed facet);

    /**
     * @notice Add or update a facet function
     * @dev Only admin can manage facets
     * @param selector The function selector
     * @param facetAddress The facet contract address (zero to remove)
     */
    function setFacet(bytes4 selector, address facetAddress) external onlyRole(DEFAULT_ADMIN_ROLE) {
        facets[selector] = facetAddress;
        emit FacetUpdate(selector, facetAddress);
    }

    /**
     * @notice Batch set facet functions from one or more facets
     * @dev Uses _registerFacets to apply all cuts. More efficient for setting up multiple facets in one tx.
     * @param facetCuts Array of FacetCut structs (facet address + selectors per facet)
     */
    function batchSetFacet(FacetCut[] calldata facetCuts) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _registerFacets(facetCuts);
    }

    /**
     * @notice Get the facet address for a function selector
     * @param selector The function selector
     * @return The facet contract address
     */
    function getFacet(bytes4 selector) external view returns (address) {
        return facets[selector];
    }

    /**
     * @dev Fallback function to delegate calls to facets
     * This handles any function not defined in the main contract
     */
    fallback() external payable {
        address facet = facets[msg.sig];
        if (facet == address(0)) revert FacetNotFound();

        // Use delegatecall to execute facet function in this contract's context
        assembly {
            // Copy calldata
            calldatacopy(0, 0, calldatasize())
            
            // Execute delegatecall
            let result := delegatecall(gas(), facet, 0, calldatasize(), 0, 0)
            
            // Copy return data
            returndatacopy(0, 0, returndatasize())
            
            // Handle return
            switch result
            case 0 {
                revert(0, returndatasize())
            }
            default {
                return(0, returndatasize())
            }
        }
    }

    /**
     * @dev Receive function for direct ETH transfers (should not happen in normal operation)
     */
    receive() external payable {
        revert("Direct ETH transfers not supported");
    }

}


// --- File: contracts/stablecoins/USDP.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;


import { PaxosTokenV2 } from "./../PaxosTokenV2.sol";

/**
 * @title USDP Smart contract
 * @dev This contract is a {PaxosTokenV2} ERC20 token.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract USDP is PaxosTokenV2 {
    /*
     * @dev Returns the name of the token.
     */
    function name() public view virtual override returns (string memory) {
        return "Pax Dollar";
    }

    /*
     * @dev Returns the symbol of the token.
     */
    function symbol() public view virtual override returns (string memory) {
        return "USDP";
    }

    /*
     * @dev Returns the decimal count of the token.
     */
    function decimals() public view virtual override returns (uint8) {
        return 18;
    }
}


// --- File: contracts/lib/SharesLib.sol ---
// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/**
 * @title SharesLib
 * @dev Shares-based reward calculation library for V3 rebase claims
 *
 * Key Formula: shares * multiplier / MULT_BASE = balance + rewards
 * - Shares are stored at 6 decimals (same as balance)
 * - Multiplier is stored at 12 decimals (MULT_BASE = 1e12)
 * - Rates (APR) are stored at 10 decimals (RATE_BASE = 1e10)
 * - Rewards = (shares * multiplier / MULT_BASE) - balance
 */
library SharesLib {
    uint256 internal constant MULT_BASE = 1e12; // 12 decimals for multipliers
    uint256 internal constant RATE_BASE = 1e10; // 10 decimals for APR rates
    uint256 internal constant PRECISION_18 = 1e18; // 18 decimals for intermediate calculations
    uint256 internal constant SCALE_10_TO_18 = 1e8; // Scaling factor: 1e18 / 1e10
    uint256 internal constant SECONDS_PER_YEAR = 365 days; // 31,536,000 seconds

    // Errors
    error ZeroMultiplier();
    error PeriodNumOverflow();

    /**
     * @dev Convert balance to shares at current multiplier
     * Formula: shares = (balance * MULT_BASE) / multiplier
     * @param balance The balance amount (6 decimals)
     * @param multiplier The current multiplier (12 decimals)
     * @return shares The calculated shares (6 decimals)
     */
    function calcShares(uint256 balance, uint256 multiplier) internal pure returns (uint256 shares) {
        if (multiplier == 0) revert ZeroMultiplier();
        return (balance * MULT_BASE) / multiplier;
    }

    /**
     * @dev Convert shares to balance equivalent
     * Formula: balance = (shares * multiplier) / MULT_BASE
     * @param shares The shares amount (6 decimals)
     * @param multiplier The current multiplier (12 decimals)
     * @return balance The calculated balance (6 decimals)
     */
    function calcBalance(uint256 shares, uint256 multiplier) internal pure returns (uint256 balance) {
        return (shares * multiplier) / MULT_BASE;
    }

    /**
     * @dev Calculate rewards from shares and current balance
     * Formula: rewards = (shares * multiplier / MULT_BASE) - balance
     * @param shares The shares amount (6 decimals)
     * @param multiplier The current multiplier (12 decimals)
     * @param balance The current balance (6 decimals)
     * @return rewards The calculated rewards (6 decimals), or 0 if negative
     */
    function calcRewards(uint256 shares, uint256 multiplier, uint256 balance) internal pure returns (uint256 rewards) {
        uint256 totalValue = calcBalance(shares, multiplier);
        return totalValue > balance ? totalValue - balance : 0;
    }

    /**
     * @dev Calculate current period number from global settings
     * Periods are calculated from referenceTime and maturityPeriod
     * @param referenceTime The timestamp for period 0 or reference
     * @param maturityPeriod The period in seconds for each period
     * @param currentTime The current block timestamp
     * @return periodNum The current period number
     */
    function getCurrentPeriodNum(
        uint40 referenceTime,
        uint32 maturityPeriod,
        uint256 currentTime
    ) internal pure returns (uint32 periodNum) {
        if (maturityPeriod == 0) {
            return 0; // No periods, stay at 0
        }

        // Calculate periods elapsed since reference time
        uint256 timeElapsed = currentTime > referenceTime
            ? currentTime - referenceTime
            : 0;
        uint256 periodsElapsed = timeElapsed / maturityPeriod;

        if (periodsElapsed > type(uint32).max) revert PeriodNumOverflow();

        return uint32(periodsElapsed);
    }

    /**
     * @dev Update shares when balance changes, preserving unclaimed rewards
     * Formula: newShares = (newBalance + unclaimedRewards) * MULT_BASE / multiplier
     * where: unclaimedRewards = (currentShares * multiplier / MULT_BASE) - oldBalance
     * @param oldBalance Previous balance (6 decimals)
     * @param newBalance New balance (6 decimals)
     * @param currentShares Current shares (6 decimals)
     * @param currentMultiplier Current multiplier (12 decimals)
     * @return newShares The updated shares (6 decimals)
     */
    function updateSharesWithRewardPreservation(
        uint256 oldBalance,
        uint256 newBalance,
        uint256 currentShares,
        uint256 currentMultiplier
    ) internal pure returns (uint256 newShares) {
        // Note: multiplier == 0 check is in calcShares(), no need to duplicate here

        if (currentShares == 0) {
            // No existing shares - just convert new balance
            return newBalance > 0 ? calcShares(newBalance, currentMultiplier) : 0;
        }

        // Calculate current unclaimed rewards
        uint256 unclaimedRewards = calcRewards(currentShares, currentMultiplier, oldBalance);

        // New shares preserve unclaimed rewards
        return calcShares(newBalance + unclaimedRewards, currentMultiplier);
    }

    /**
     * @dev Handle claimAll detection and adjust shares accordingly
     *
     * lastClaimAllMultiplier is the multiplier value from which token accounts accrue rewards
     * since the last claimAll. By forcing claimAll when multiplier changes, future accrual
     * computation works in units of the new multiplier.
     *
     * Uses timestamp-based detection: if wallet was updated before or at claimAll time,
     * recalculate shares using lastClaimAllMultiplier as the new base. Timestamp-based detection
     * is reliable because block.timestamp is monotonically non-decreasing, unlike period numbers
     * which can reset when setMaturityPeriod or setReferenceTime is called.
     *
     * @param balance Current balance (6 decimals)
     * @param currentShares Current shares (6 decimals)
     * @param walletLastUpdate Timestamp when wallet was last updated
     * @param lastClaimAllTime Timestamp when last claimAll occurred
     * @param lastClaimAllMultiplier Payout group's multiplier value from which to accrue (12 decimals)
     * @return adjustedShares The adjusted shares after claimAll (6 decimals)
     */
    function handleClaimAllDetection(
        uint256 balance,
        uint256 currentShares,
        uint40 walletLastUpdate,
        uint40 lastClaimAllTime,
        uint256 lastClaimAllMultiplier
    ) internal pure returns (uint256 adjustedShares) {
        // Check if wallet was updated AFTER the last claimAll using timestamps
        // Timestamps are monotonically non-decreasing, so this comparison is always reliable
        if (walletLastUpdate > lastClaimAllTime) {
            // Wallet updated after claimAll - shares already correct
            return currentShares;
        }

        // Wallet updated before or at claimAll - claimAll zeroed rewards
        // Recalculate shares based purely on balance (zero rewards)
        // Note: multiplier == 0 check is in calcShares(), no need to duplicate here
        return calcShares(balance, lastClaimAllMultiplier);
    }

    /**
     * @dev Calculate sharesDelta for a balance change
     * This is used to maintain share conservation across hierarchical levels
     * @param balanceDelta The change in balance (can be positive or negative in int256)
     * @param multiplier The current multiplier (12 decimals)
     * @return sharesDelta The change in shares (6 decimals)
     */
    function calcSharesDelta(int256 balanceDelta, uint256 multiplier) internal pure returns (int256 sharesDelta) {
        // Note: multiplier == 0 check is in calcShares(), no need to duplicate here

        if (balanceDelta >= 0) {
            uint256 positiveDelta = uint256(balanceDelta);
            return int256(calcShares(positiveDelta, multiplier));
        } else {
            uint256 negativeDelta = uint256(-balanceDelta);
            return -int256(calcShares(negativeDelta, multiplier));
        }
    }
}


// --- File: @openzeppelin/contracts/utils/math/SignedMath.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.8.0) (utils/math/SignedMath.sol)

pragma solidity ^0.8.0;

/**
 * @dev Standard signed math utilities missing in the Solidity language.
 */
library SignedMath {
    /**
     * @dev Returns the largest of two signed numbers.
     */
    function max(int256 a, int256 b) internal pure returns (int256) {
        return a > b ? a : b;
    }

    /**
     * @dev Returns the smallest of two signed numbers.
     */
    function min(int256 a, int256 b) internal pure returns (int256) {
        return a < b ? a : b;
    }

    /**
     * @dev Returns the average of two signed numbers without overflow.
     * The result is rounded towards zero.
     */
    function average(int256 a, int256 b) internal pure returns (int256) {
        // Formula from the book "Hacker's Delight"
        int256 x = (a & b) + ((a ^ b) >> 1);
        return x + (int256(uint256(x) >> 255) & (a ^ b));
    }

    /**
     * @dev Returns the absolute unsigned value of a signed value.
     */
    function abs(int256 n) internal pure returns (uint256) {
        unchecked {
            // must be unchecked in order to support `n = type(int256).min`
            return uint256(n >= 0 ? n : -n);
        }
    }
}


// --- File: contracts/lib/EIP3009.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { PaxosBaseAbstract } from "./PaxosBaseAbstract.sol";
import { EIP712Domain } from "./EIP712Domain.sol";
import { EIP3009Definitions } from "./EIP3009Definitions.sol";
import { SignatureChecker } from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

/**
 * @title EIP3009 contract
 * @dev An abstract contract to provide EIP3009 functionality.
 * @notice These functions do not prevent replay attacks when an initial
 * transaction fails. If conditions change, such as the contract going
 * from paused to unpaused, an external observer can reuse the data from the
 * failed transaction to execute it later.
 * @custom:security-contact smart-contract-security@paxos.com
 */
abstract contract EIP3009 is PaxosBaseAbstract, EIP712Domain, EIP3009Definitions {
    /**
     * @dev authorizer address => nonce => state (true = used / false = unused)
     */
    mapping(address => mapping(bytes32 => bool)) internal _authorizationStates;

    // Storage gap: https://docs.openzeppelin.com/upgrades-plugins/1.x/writing-upgradeable#storage-gaps
    uint256[10] __gap_EIP3009;

    /**
     * @notice Returns the state of an authorization
     * @dev Nonces are randomly generated 32-byte data unique to the authorizer's
     * address
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @return True if the nonce is used
     */
    function authorizationState(address authorizer, bytes32 nonce) external view returns (bool) {
        return _authorizationStates[authorizer][nonce];
    }

    /**
     * @notice Execute a transfer with a signed authorization
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused {
        bytes memory signature = abi.encodePacked(r, s, v);
        _transferWithAuthorization(
            TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Execute a transfer with a signed authorization
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param signature     Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) external whenNotPaused {
        _transferWithAuthorization(
            TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Execute multiple transfers with signed authorizations
     * @param from          Array of Payer's addresses (Authorizers)
     * @param to            Array of Payee's addresses
     * @param value         Array of amounts to be transferred
     * @param validAfter    Array of times after which this is valid (unix time)
     * @param validBefore   Array of times before which this is valid (unix time)
     * @param nonce         Array of unique nonces
     * @param v             Array of v values of the signatures
     * @param r             Array of r values of the signatures
     * @param s             Array of s values of the signatures
     */
    function transferWithAuthorizationBatch(
        address[] memory from,
        address[] memory to,
        uint256[] memory value,
        uint256[] memory validAfter,
        uint256[] memory validBefore,
        bytes32[] memory nonce,
        uint8[] memory v,
        bytes32[] memory r,
        bytes32[] memory s
    ) external whenNotPaused {
        // Validate length of each parameter with "from" argument to make sure lengths of all input arguments are the same.
        if (
            !(to.length == from.length &&
                value.length == from.length &&
                validAfter.length == from.length &&
                validBefore.length == from.length &&
                nonce.length == from.length &&
                v.length == from.length &&
                r.length == from.length &&
                s.length == from.length)
        ) {
            revert ArgumentLengthMismatch();
        }

        for (uint16 i = 0; i < from.length; i++) {
            bytes memory signature = abi.encodePacked(r[i], s[i], v[i]);
            _transferWithAuthorization(
                TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
                from[i],
                to[i],
                value[i],
                validAfter[i],
                validBefore[i],
                nonce[i],
                signature
            );
        }
    }

    /**
     * @notice Execute multiple transfers with signed authorizations (bytes signature version)
     * @param from          Array of Payer's addresses (Authorizers)
     * @param to            Array of Payee's addresses
     * @param value         Array of amounts to be transferred
     * @param validAfter    Array of times after which this is valid (unix time)
     * @param validBefore   Array of times before which this is valid (unix time)
     * @param nonce         Array of unique nonces
     * @param signature     Array of packed signatures (bytes format)
     */
    function transferWithAuthorizationBatch(
        address[] memory from,
        address[] memory to,
        uint256[] memory value,
        uint256[] memory validAfter,
        uint256[] memory validBefore,
        bytes32[] memory nonce,
        bytes[] memory signature
    ) external whenNotPaused {
        // Validate length of each parameter with "from" argument to make sure lengths of all input arguments are the same.
        if (
            !(to.length == from.length &&
                value.length == from.length &&
                validAfter.length == from.length &&
                validBefore.length == from.length &&
                nonce.length == from.length &&
                signature.length == from.length)
        ) {
            revert ArgumentLengthMismatch();
        }

        for (uint16 i = 0; i < from.length; i++) {
            _transferWithAuthorization(
                TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
                from[i],
                to[i],
                value[i],
                validAfter[i],
                validBefore[i],
                nonce[i],
                signature[i]
            );
        }
    }

    /**
     * @notice Receive a transfer with a signed authorization from the payer
     * @dev This has an additional check to ensure that the payee's address matches
     * the caller of this function to prevent front-running attacks. (See security
     * considerations)
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused {
        if (to != msg.sender) revert CallerMustBePayee();

        bytes memory signature = abi.encodePacked(r, s, v);
        _transferWithAuthorization(
            RECEIVE_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Receive a transfer with a signed authorization from the payer
     * @dev This has an additional check to ensure that the payee's address matches
     * the caller of this function to prevent front-running attacks. (See security
     * considerations)
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param signature     Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) external whenNotPaused {
        if (to != msg.sender) revert CallerMustBePayee();

        _transferWithAuthorization(
            RECEIVE_WITH_AUTHORIZATION_TYPEHASH,
            from,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            signature
        );
    }

    /**
     * @notice Attempt to cancel an authorization
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @param v             v of the signature
     * @param r             r of the signature
     * @param s             s of the signature
     */
    function cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external whenNotPaused {
        bytes memory signature = abi.encodePacked(r, s, v);
        _cancelAuthorization(authorizer, nonce, signature);
    }

    /**
     * @notice Attempt to cancel an authorization
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @param signature     Unstructured bytes signature signed by an EOA wallet or a contract wallet
     */
    function cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        bytes memory signature
    ) external whenNotPaused {
        _cancelAuthorization(authorizer, nonce, signature);
    }

    /**
     * @dev Internal function to cancel an authorization using bytes signature
     * @param authorizer    Authorizer's address
     * @param nonce         Nonce of the authorization
     * @param signature     Packed signature bytes
     */
    function _cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        bytes memory signature
    ) internal {
        if (_isAddrFrozen(authorizer)) revert AddressFrozen();
        if (_authorizationStates[authorizer][nonce]) {
            emit AuthorizationAlreadyUsed(authorizer, nonce);
            return; //Return instead of throwing an error to prevent front running from blocking complex txs
        }

        bytes32 digest = keccak256(abi.encodePacked(
            EIP712_VERSION_PREFIX,
            DOMAIN_SEPARATOR(),
            keccak256(abi.encode(CANCEL_AUTHORIZATION_TYPEHASH, authorizer, nonce))
        ));

        if (!SignatureChecker.isValidSignatureNow(authorizer, digest, signature)) revert InvalidSignature();

        _authorizationStates[authorizer][nonce] = true;
        emit AuthorizationCanceled(authorizer, nonce);
    }


    /*
     * @dev Internal function to execute a single transfer with a signed authorization using bytes signature
     * @param typeHash      The typehash of transfer or receive.
     * @param from          Payer's address (Authorizer)
     * @param to            Payee's address
     * @param value         Amount to be transferred
     * @param validAfter    The time after which this is valid (unix time)
     * @param validBefore   The time before which this is valid (unix time)
     * @param nonce         Unique nonce
     * @param signature     Signature byte array produced by an EOA wallet or a contract wallet
     */
    function _transferWithAuthorization(
        bytes32 typeHash,
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) internal {
        if (block.timestamp <= validAfter) revert AuthorizationInvalid();
        if (block.timestamp >= validBefore) revert AuthorizationExpired();

        if (_authorizationStates[from][nonce]) {
            emit AuthorizationAlreadyUsed(from, nonce);
            return; //Return instead of throwing an error to prevent front running from blocking batches
        }

        bytes32 digest = keccak256(abi.encodePacked(
            EIP712_VERSION_PREFIX,
            DOMAIN_SEPARATOR(),
            keccak256(abi.encode(typeHash, from, to, value, validAfter, validBefore, nonce))
        ));

        if (!SignatureChecker.isValidSignatureNow(from, digest, signature)) revert InvalidSignature();

        _authorizationStates[from][nonce] = true;
        emit AuthorizationUsed(from, nonce);

        _transfer(from, to, value);
    }
}


// --- File: @openzeppelin/contracts-upgradeable/proxy/beacon/IBeaconUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts v4.4.1 (proxy/beacon/IBeacon.sol)

pragma solidity ^0.8.0;

/**
 * @dev This is the interface that {BeaconProxy} expects of its beacon.
 */
interface IBeaconUpgradeable {
    /**
     * @dev Must return an address that can be used as a delegate call target.
     *
     * {BeaconProxy} will check that this address is a contract.
     */
    function implementation() external view returns (address);
}


// --- File: @openzeppelin/contracts-v5/governance/TimelockController.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.5.0) (governance/TimelockController.sol)

pragma solidity ^0.8.20;

import {AccessControl} from "../access/AccessControl.sol";
import {ERC721Holder} from "../token/ERC721/utils/ERC721Holder.sol";
import {ERC1155Holder} from "../token/ERC1155/utils/ERC1155Holder.sol";
import {Address} from "../utils/Address.sol";
import {IERC165} from "../utils/introspection/ERC165.sol";

/**
 * @dev Contract module which acts as a timelocked controller. When set as the
 * owner of an `Ownable` smart contract, it enforces a timelock on all
 * `onlyOwner` maintenance operations. This gives time for users of the
 * controlled contract to exit before a potentially dangerous maintenance
 * operation is applied.
 *
 * By default, this contract is self administered, meaning administration tasks
 * have to go through the timelock process. The proposer (resp executor) role
 * is in charge of proposing (resp executing) operations. A common use case is
 * to position this {TimelockController} as the owner of a smart contract, with
 * a multisig or a DAO as the sole proposer.
 */
contract TimelockController is AccessControl, ERC721Holder, ERC1155Holder {
    bytes32 public constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 public constant CANCELLER_ROLE = keccak256("CANCELLER_ROLE");
    uint256 internal constant DONE_TIMESTAMP = uint256(1);

    mapping(bytes32 id => uint256) private _timestamps;
    uint256 private _minDelay;

    enum OperationState {
        Unset,
        Waiting,
        Ready,
        Done
    }

    /**
     * @dev Mismatch between the parameters length for an operation call.
     */
    error TimelockInvalidOperationLength(uint256 targets, uint256 payloads, uint256 values);

    /**
     * @dev The schedule operation doesn't meet the minimum delay.
     */
    error TimelockInsufficientDelay(uint256 delay, uint256 minDelay);

    /**
     * @dev The current state of an operation is not as required.
     * The `expectedStates` is a bitmap with the bits enabled for each OperationState enum position
     * counting from right to left.
     *
     * See {_encodeStateBitmap}.
     */
    error TimelockUnexpectedOperationState(bytes32 operationId, bytes32 expectedStates);

    /**
     * @dev The predecessor to an operation not yet done.
     */
    error TimelockUnexecutedPredecessor(bytes32 predecessorId);

    /**
     * @dev The caller account is not authorized.
     */
    error TimelockUnauthorizedCaller(address caller);

    /**
     * @dev Emitted when a call is scheduled as part of operation `id`.
     */
    event CallScheduled(
        bytes32 indexed id,
        uint256 indexed index,
        address target,
        uint256 value,
        bytes data,
        bytes32 predecessor,
        uint256 delay
    );

    /**
     * @dev Emitted when a call is performed as part of operation `id`.
     */
    event CallExecuted(bytes32 indexed id, uint256 indexed index, address target, uint256 value, bytes data);

    /**
     * @dev Emitted when new proposal is scheduled with non-zero salt.
     */
    event CallSalt(bytes32 indexed id, bytes32 salt);

    /**
     * @dev Emitted when operation `id` is cancelled.
     */
    event Cancelled(bytes32 indexed id);

    /**
     * @dev Emitted when the minimum delay for future operations is modified.
     */
    event MinDelayChange(uint256 oldDuration, uint256 newDuration);

    /**
     * @dev Initializes the contract with the following parameters:
     *
     * - `minDelay`: initial minimum delay in seconds for operations
     * - `proposers`: accounts to be granted proposer and canceller roles
     * - `executors`: accounts to be granted executor role
     * - `admin`: optional account to be granted admin role; disable with zero address
     *
     * IMPORTANT: The optional admin can aid with initial configuration of roles after deployment
     * without being subject to delay, but this role should be subsequently renounced in favor of
     * administration through timelocked proposals. Previous versions of this contract would assign
     * this admin to the deployer automatically and should be renounced as well.
     */
    constructor(uint256 minDelay, address[] memory proposers, address[] memory executors, address admin) {
        // self administration
        _grantRole(DEFAULT_ADMIN_ROLE, address(this));

        // optional admin
        if (admin != address(0)) {
            _grantRole(DEFAULT_ADMIN_ROLE, admin);
        }

        // register proposers and cancellers
        for (uint256 i = 0; i < proposers.length; ++i) {
            _grantRole(PROPOSER_ROLE, proposers[i]);
            _grantRole(CANCELLER_ROLE, proposers[i]);
        }

        // register executors
        for (uint256 i = 0; i < executors.length; ++i) {
            _grantRole(EXECUTOR_ROLE, executors[i]);
        }

        _minDelay = minDelay;
        emit MinDelayChange(0, minDelay);
    }

    /**
     * @dev Modifier to make a function callable only by a certain role. In
     * addition to checking the sender's role, `address(0)` 's role is also
     * considered. Granting a role to `address(0)` is equivalent to enabling
     * this role for everyone.
     */
    modifier onlyRoleOrOpenRole(bytes32 role) {
        if (!hasRole(role, address(0))) {
            _checkRole(role, _msgSender());
        }
        _;
    }

    /**
     * @dev Contract might receive/hold ETH as part of the maintenance process.
     */
    receive() external payable virtual {}

    /// @inheritdoc IERC165
    function supportsInterface(
        bytes4 interfaceId
    ) public view virtual override(AccessControl, ERC1155Holder) returns (bool) {
        return super.supportsInterface(interfaceId);
    }

    /**
     * @dev Returns whether an id corresponds to a registered operation. This
     * includes both Waiting, Ready, and Done operations.
     */
    function isOperation(bytes32 id) public view returns (bool) {
        return getOperationState(id) != OperationState.Unset;
    }

    /**
     * @dev Returns whether an operation is pending or not. Note that a "pending" operation may also be "ready".
     */
    function isOperationPending(bytes32 id) public view returns (bool) {
        OperationState state = getOperationState(id);
        return state == OperationState.Waiting || state == OperationState.Ready;
    }

    /**
     * @dev Returns whether an operation is ready for execution. Note that a "ready" operation is also "pending".
     */
    function isOperationReady(bytes32 id) public view returns (bool) {
        return getOperationState(id) == OperationState.Ready;
    }

    /**
     * @dev Returns whether an operation is done or not.
     */
    function isOperationDone(bytes32 id) public view returns (bool) {
        return getOperationState(id) == OperationState.Done;
    }

    /**
     * @dev Returns the timestamp at which an operation becomes ready (0 for
     * unset operations, 1 for done operations).
     */
    function getTimestamp(bytes32 id) public view virtual returns (uint256) {
        return _timestamps[id];
    }

    /**
     * @dev Returns operation state.
     */
    function getOperationState(bytes32 id) public view virtual returns (OperationState) {
        uint256 timestamp = getTimestamp(id);
        if (timestamp == 0) {
            return OperationState.Unset;
        } else if (timestamp == DONE_TIMESTAMP) {
            return OperationState.Done;
        } else if (timestamp > block.timestamp) {
            return OperationState.Waiting;
        } else {
            return OperationState.Ready;
        }
    }

    /**
     * @dev Returns the minimum delay in seconds for an operation to become valid.
     *
     * This value can be changed by executing an operation that calls `updateDelay`.
     */
    function getMinDelay() public view virtual returns (uint256) {
        return _minDelay;
    }

    /**
     * @dev Returns the identifier of an operation containing a single
     * transaction.
     */
    function hashOperation(
        address target,
        uint256 value,
        bytes calldata data,
        bytes32 predecessor,
        bytes32 salt
    ) public pure virtual returns (bytes32) {
        return keccak256(abi.encode(target, value, data, predecessor, salt));
    }

    /**
     * @dev Returns the identifier of an operation containing a batch of
     * transactions.
     */
    function hashOperationBatch(
        address[] calldata targets,
        uint256[] calldata values,
        bytes[] calldata payloads,
        bytes32 predecessor,
        bytes32 salt
    ) public pure virtual returns (bytes32) {
        return keccak256(abi.encode(targets, values, payloads, predecessor, salt));
    }

    /**
     * @dev Schedule an operation containing a single transaction.
     *
     * Emits {CallSalt} if salt is nonzero, and {CallScheduled}.
     *
     * Requirements:
     *
     * - the caller must have the 'proposer' role.
     */
    function schedule(
        address target,
        uint256 value,
        bytes calldata data,
        bytes32 predecessor,
        bytes32 salt,
        uint256 delay
    ) public virtual onlyRole(PROPOSER_ROLE) {
        bytes32 id = hashOperation(target, value, data, predecessor, salt);
        _schedule(id, delay);
        emit CallScheduled(id, 0, target, value, data, predecessor, delay);
        if (salt != bytes32(0)) {
            emit CallSalt(id, salt);
        }
    }

    /**
     * @dev Schedule an operation containing a batch of transactions.
     *
     * Emits {CallSalt} if salt is nonzero, and one {CallScheduled} event per transaction in the batch.
     *
     * Requirements:
     *
     * - the caller must have the 'proposer' role.
     */
    function scheduleBatch(
        address[] calldata targets,
        uint256[] calldata values,
        bytes[] calldata payloads,
        bytes32 predecessor,
        bytes32 salt,
        uint256 delay
    ) public virtual onlyRole(PROPOSER_ROLE) {
        if (targets.length != values.length || targets.length != payloads.length) {
            revert TimelockInvalidOperationLength(targets.length, payloads.length, values.length);
        }

        bytes32 id = hashOperationBatch(targets, values, payloads, predecessor, salt);
        _schedule(id, delay);
        for (uint256 i = 0; i < targets.length; ++i) {
            emit CallScheduled(id, i, targets[i], values[i], payloads[i], predecessor, delay);
        }
        if (salt != bytes32(0)) {
            emit CallSalt(id, salt);
        }
    }

    /**
     * @dev Schedule an operation that is to become valid after a given delay.
     */
    function _schedule(bytes32 id, uint256 delay) private {
        if (isOperation(id)) {
            revert TimelockUnexpectedOperationState(id, _encodeStateBitmap(OperationState.Unset));
        }
        uint256 minDelay = getMinDelay();
        if (delay < minDelay) {
            revert TimelockInsufficientDelay(delay, minDelay);
        }
        _timestamps[id] = block.timestamp + delay;
    }

    /**
     * @dev Cancel an operation.
     *
     * Requirements:
     *
     * - the caller must have the 'canceller' role.
     */
    function cancel(bytes32 id) public virtual onlyRole(CANCELLER_ROLE) {
        if (!isOperationPending(id)) {
            revert TimelockUnexpectedOperationState(
                id,
                _encodeStateBitmap(OperationState.Waiting) | _encodeStateBitmap(OperationState.Ready)
            );
        }
        delete _timestamps[id];

        emit Cancelled(id);
    }

    /**
     * @dev Execute a ready operation containing a single transaction.
     *
     * Emits a {CallExecuted} event.
     *
     * Requirements:
     *
     * - the caller must have the 'executor' role.
     */
    // This function can reenter, but it doesn't pose a risk because _afterCall checks that the proposal is pending,
    // thus any modifications to the operation during reentrancy should be caught.
    // slither-disable-next-line reentrancy-eth
    function execute(
        address target,
        uint256 value,
        bytes calldata payload,
        bytes32 predecessor,
        bytes32 salt
    ) public payable virtual onlyRoleOrOpenRole(EXECUTOR_ROLE) {
        bytes32 id = hashOperation(target, value, payload, predecessor, salt);

        _beforeCall(id, predecessor);
        _execute(target, value, payload);
        emit CallExecuted(id, 0, target, value, payload);
        _afterCall(id);
    }

    /**
     * @dev Execute a ready operation containing a batch of transactions.
     *
     * Emits one {CallExecuted} event per transaction in the batch.
     *
     * Requirements:
     *
     * - the caller must have the 'executor' role.
     */
    // This function can reenter, but it doesn't pose a risk because _afterCall checks that the proposal is pending,
    // thus any modifications to the operation during reentrancy should be caught.
    // slither-disable-next-line reentrancy-eth
    function executeBatch(
        address[] calldata targets,
        uint256[] calldata values,
        bytes[] calldata payloads,
        bytes32 predecessor,
        bytes32 salt
    ) public payable virtual onlyRoleOrOpenRole(EXECUTOR_ROLE) {
        if (targets.length != values.length || targets.length != payloads.length) {
            revert TimelockInvalidOperationLength(targets.length, payloads.length, values.length);
        }

        bytes32 id = hashOperationBatch(targets, values, payloads, predecessor, salt);

        _beforeCall(id, predecessor);
        for (uint256 i = 0; i < targets.length; ++i) {
            address target = targets[i];
            uint256 value = values[i];
            bytes calldata payload = payloads[i];
            _execute(target, value, payload);
            emit CallExecuted(id, i, target, value, payload);
        }
        _afterCall(id);
    }

    /**
     * @dev Execute an operation's call.
     */
    function _execute(address target, uint256 value, bytes calldata data) internal virtual {
        (bool success, bytes memory returndata) = target.call{value: value}(data);
        Address.verifyCallResult(success, returndata);
    }

    /**
     * @dev Checks before execution of an operation's calls.
     */
    function _beforeCall(bytes32 id, bytes32 predecessor) private view {
        if (!isOperationReady(id)) {
            revert TimelockUnexpectedOperationState(id, _encodeStateBitmap(OperationState.Ready));
        }
        if (predecessor != bytes32(0) && !isOperationDone(predecessor)) {
            revert TimelockUnexecutedPredecessor(predecessor);
        }
    }

    /**
     * @dev Checks after execution of an operation's calls.
     */
    function _afterCall(bytes32 id) private {
        if (!isOperationReady(id)) {
            revert TimelockUnexpectedOperationState(id, _encodeStateBitmap(OperationState.Ready));
        }
        _timestamps[id] = DONE_TIMESTAMP;
    }

    /**
     * @dev Changes the minimum timelock duration for future operations.
     *
     * Emits a {MinDelayChange} event.
     *
     * Requirements:
     *
     * - the caller must be the timelock itself. This can only be achieved by scheduling and later executing
     * an operation where the timelock is the target and the data is the ABI-encoded call to this function.
     */
    function updateDelay(uint256 newDelay) public virtual {
        address sender = _msgSender();
        if (sender != address(this)) {
            revert TimelockUnauthorizedCaller(sender);
        }
        emit MinDelayChange(_minDelay, newDelay);
        _minDelay = newDelay;
    }

    /**
     * @dev Encodes a `OperationState` into a `bytes32` representation where each bit enabled corresponds to
     * the underlying position in the `OperationState` enum. For example:
     *
     * 0x000...1000
     *   ^^^^^^----- ...
     *         ^---- Done
     *          ^--- Ready
     *           ^-- Waiting
     *            ^- Unset
     */
    function _encodeStateBitmap(OperationState operationState) internal pure returns (bytes32) {
        return bytes32(1 << uint8(operationState));
    }
}


// --- File: @openzeppelin/contracts-v5/utils/introspection/ERC165.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.4.0) (utils/introspection/ERC165.sol)

pragma solidity ^0.8.20;

import {IERC165} from "./IERC165.sol";

/**
 * @dev Implementation of the {IERC165} interface.
 *
 * Contracts that want to implement ERC-165 should inherit from this contract and override {supportsInterface} to check
 * for the additional interface id that will be supported. For example:
 *
 * ```solidity
 * function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
 *     return interfaceId == type(MyInterface).interfaceId || super.supportsInterface(interfaceId);
 * }
 * ```
 */
abstract contract ERC165 is IERC165 {
    /// @inheritdoc IERC165
    function supportsInterface(bytes4 interfaceId) public view virtual returns (bool) {
        return interfaceId == type(IERC165).interfaceId;
    }
}


// --- File: @openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (proxy/utils/UUPSUpgradeable.sol)

pragma solidity ^0.8.0;

import "../../interfaces/draft-IERC1822Upgradeable.sol";
import "../ERC1967/ERC1967UpgradeUpgradeable.sol";
import {Initializable} from "./Initializable.sol";

/**
 * @dev An upgradeability mechanism designed for UUPS proxies. The functions included here can perform an upgrade of an
 * {ERC1967Proxy}, when this contract is set as the implementation behind such a proxy.
 *
 * A security mechanism ensures that an upgrade does not turn off upgradeability accidentally, although this risk is
 * reinstated if the upgrade retains upgradeability but removes the security mechanism, e.g. by replacing
 * `UUPSUpgradeable` with a custom implementation of upgrades.
 *
 * The {_authorizeUpgrade} function must be overridden to include access restriction to the upgrade mechanism.
 *
 * _Available since v4.1._
 */
abstract contract UUPSUpgradeable is Initializable, IERC1822ProxiableUpgradeable, ERC1967UpgradeUpgradeable {
    /// @custom:oz-upgrades-unsafe-allow state-variable-immutable state-variable-assignment
    address private immutable __self = address(this);

    /**
     * @dev Check that the execution is being performed through a delegatecall call and that the execution context is
     * a proxy contract with an implementation (as defined in ERC1967) pointing to self. This should only be the case
     * for UUPS and transparent proxies that are using the current contract as their implementation. Execution of a
     * function through ERC1167 minimal proxies (clones) would not normally pass this test, but is not guaranteed to
     * fail.
     */
    modifier onlyProxy() {
        require(address(this) != __self, "Function must be called through delegatecall");
        require(_getImplementation() == __self, "Function must be called through active proxy");
        _;
    }

    /**
     * @dev Check that the execution is not being performed through a delegate call. This allows a function to be
     * callable on the implementing contract but not through proxies.
     */
    modifier notDelegated() {
        require(address(this) == __self, "UUPSUpgradeable: must not be called through delegatecall");
        _;
    }

    function __UUPSUpgradeable_init() internal onlyInitializing {
    }

    function __UUPSUpgradeable_init_unchained() internal onlyInitializing {
    }
    /**
     * @dev Implementation of the ERC1822 {proxiableUUID} function. This returns the storage slot used by the
     * implementation. It is used to validate the implementation's compatibility when performing an upgrade.
     *
     * IMPORTANT: A proxy pointing at a proxiable contract should not be considered proxiable itself, because this risks
     * bricking a proxy that upgrades to it, by delegating to itself until out of gas. Thus it is critical that this
     * function revert if invoked through a proxy. This is guaranteed by the `notDelegated` modifier.
     */
    function proxiableUUID() external view virtual override notDelegated returns (bytes32) {
        return _IMPLEMENTATION_SLOT;
    }

    /**
     * @dev Upgrade the implementation of the proxy to `newImplementation`.
     *
     * Calls {_authorizeUpgrade}.
     *
     * Emits an {Upgraded} event.
     *
     * @custom:oz-upgrades-unsafe-allow-reachable delegatecall
     */
    function upgradeTo(address newImplementation) public virtual onlyProxy {
        _authorizeUpgrade(newImplementation);
        _upgradeToAndCallUUPS(newImplementation, new bytes(0), false);
    }

    /**
     * @dev Upgrade the implementation of the proxy to `newImplementation`, and subsequently execute the function call
     * encoded in `data`.
     *
     * Calls {_authorizeUpgrade}.
     *
     * Emits an {Upgraded} event.
     *
     * @custom:oz-upgrades-unsafe-allow-reachable delegatecall
     */
    function upgradeToAndCall(address newImplementation, bytes memory data) public payable virtual onlyProxy {
        _authorizeUpgrade(newImplementation);
        _upgradeToAndCallUUPS(newImplementation, data, true);
    }

    /**
     * @dev Function that should revert when `msg.sender` is not authorized to upgrade the contract. Called by
     * {upgradeTo} and {upgradeToAndCall}.
     *
     * Normally, this function will use an xref:access.adoc[access control] modifier such as {Ownable-onlyOwner}.
     *
     * ```solidity
     * function _authorizeUpgrade(address) internal override onlyOwner {}
     * ```
     */
    function _authorizeUpgrade(address newImplementation) internal virtual;

    /**
     * @dev This empty reserved space is put in place to allow future versions to add new
     * variables without shifting down storage in the inheritance chain.
     * See https://docs.openzeppelin.com/contracts/4.x/upgradeable#storage_gaps
     */
    uint256[50] private __gap;
}


// --- File: contracts/lib/StorageLib.sol ---
// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { SharesLib } from "./SharesLib.sol";

/**
 * @title StorageLib
 * @dev Library for pure type conversion and validation functions
 *
 * ARCHITECTURE:
 * ============
 * This library provides pure helper functions for V3's packed storage architecture.
 * By using a library for type conversions, we achieve clean separation of concerns:
 * - Storage contracts: Pure storage variables and structs
 * - StorageLib: Pure type conversions and validations
 * - Base contracts: Business logic and storage access
 *
 * TYPE CONVERSIONS:
 * ================
 * All conversions include overflow checks and revert with specific errors.
 * This ensures safe downcasting from uint256 to smaller types used in packed storage.
 */
library StorageLib {
    // Overflow protection errors for data type conversions
    error BalanceOverflow();
    error SharesOverflow();
    error MultiplierOverflow();
    error TimestampOverflow();
    error RewardPeriodOverflow();
    error RateOverflow();
    error InvalidPeriodLength();

    /**
     * @dev Safe conversion from uint256 to uint64 with overflow check for balances
     * @param value The uint256 value to convert (6 decimals for USDG)
     * @return The safely converted uint64 value
     */
    function toUint64Balance(uint256 value) internal pure returns (uint64) {
        if (value > type(uint64).max) {
            revert BalanceOverflow();
        }
        return uint64(value);
    }

    /**
     * @dev Safe conversion from uint256 to uint64 with overflow check for shares
     * @param value The uint256 value to convert
     * @return The safely converted uint64 value
     */
    function toUint64Shares(uint256 value) internal pure returns (uint64) {
        if (value > type(uint64).max) {
            revert SharesOverflow();
        }
        return uint64(value);
    }

    /**
     * @dev Safe conversion from uint256 to uint48 with overflow check for multipliers
     * @param value The uint256 value to convert (12 decimals)
     * @return The safely converted uint48 value
     */
    function toUint48Multiplier(uint256 value) internal pure returns (uint48) {
        if (value > type(uint48).max) {
            revert MultiplierOverflow();
        }
        return uint48(value);
    }

    /**
     * @dev Safe conversion from uint256 to uint40 with overflow check for timestamps
     * @param value The uint256 value to convert
     * @return The safely converted uint40 value
     */
    function toUint40Timestamp(uint256 value) internal pure returns (uint40) {
        if (value > type(uint40).max) {
            revert TimestampOverflow();
        }
        return uint40(value);
    }

    /**
     * @dev Safe conversion from uint256 to uint32 with overflow check for reward periods
     * @param value The uint256 value to convert
     * @return The safely converted uint32 value
     */
    function toUint32RewardPeriod(uint256 value) internal pure returns (uint32) {
        if (value > type(uint32).max) {
            revert RewardPeriodOverflow();
        }
        return uint32(value);
    }

    /**
     * @dev Safe conversion from uint256 to uint40 with overflow check for APR
     * @param value The uint256 value to convert (10 decimals, max 100 = 10,000% APR)
     * @return The safely converted uint40 value
     */
    function toUint40APR(uint256 value) internal pure returns (uint40) {
        if (value > type(uint40).max) {
            revert RateOverflow();
        }
        return uint40(value);
    }
}


// --- File: @openzeppelin/contracts-upgradeable/utils/StringsUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/Strings.sol)

pragma solidity ^0.8.0;

import "./math/MathUpgradeable.sol";
import "./math/SignedMathUpgradeable.sol";

/**
 * @dev String operations.
 */
library StringsUpgradeable {
    bytes16 private constant _SYMBOLS = "0123456789abcdef";
    uint8 private constant _ADDRESS_LENGTH = 20;

    /**
     * @dev Converts a `uint256` to its ASCII `string` decimal representation.
     */
    function toString(uint256 value) internal pure returns (string memory) {
        unchecked {
            uint256 length = MathUpgradeable.log10(value) + 1;
            string memory buffer = new string(length);
            uint256 ptr;
            /// @solidity memory-safe-assembly
            assembly {
                ptr := add(buffer, add(32, length))
            }
            while (true) {
                ptr--;
                /// @solidity memory-safe-assembly
                assembly {
                    mstore8(ptr, byte(mod(value, 10), _SYMBOLS))
                }
                value /= 10;
                if (value == 0) break;
            }
            return buffer;
        }
    }

    /**
     * @dev Converts a `int256` to its ASCII `string` decimal representation.
     */
    function toString(int256 value) internal pure returns (string memory) {
        return string(abi.encodePacked(value < 0 ? "-" : "", toString(SignedMathUpgradeable.abs(value))));
    }

    /**
     * @dev Converts a `uint256` to its ASCII `string` hexadecimal representation.
     */
    function toHexString(uint256 value) internal pure returns (string memory) {
        unchecked {
            return toHexString(value, MathUpgradeable.log256(value) + 1);
        }
    }

    /**
     * @dev Converts a `uint256` to its ASCII `string` hexadecimal representation with fixed length.
     */
    function toHexString(uint256 value, uint256 length) internal pure returns (string memory) {
        bytes memory buffer = new bytes(2 * length + 2);
        buffer[0] = "0";
        buffer[1] = "x";
        for (uint256 i = 2 * length + 1; i > 1; --i) {
            buffer[i] = _SYMBOLS[value & 0xf];
            value >>= 4;
        }
        require(value == 0, "Strings: hex length insufficient");
        return string(buffer);
    }

    /**
     * @dev Converts an `address` with fixed length of 20 bytes to its not checksummed ASCII `string` hexadecimal representation.
     */
    function toHexString(address addr) internal pure returns (string memory) {
        return toHexString(uint256(uint160(addr)), _ADDRESS_LENGTH);
    }

    /**
     * @dev Returns true if the two strings are equal.
     */
    function equal(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}


// --- File: contracts/test/GasProfiler.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { PaxosTokenClaimableRewards } from "../PaxosTokenClaimableRewards.sol";
import { SharesLib } from "../lib/SharesLib.sol";

/**
 * @title GasProfiler
 * @dev Helper contract for detailed gas profiling of transfers
 *
 * This contract extends PaxosTokenClaimableRewards to add gas measurement instrumentation
 * without modifying the core contract logic.
 */
contract GasProfiler is PaxosTokenClaimableRewards {

    event GasCheckpoint(string indexed label, uint256 gasRemaining, uint256 gasUsed);
    event StorageOperation(string indexed operation, string indexed slot, uint256 gasCost);
    event TransferBreakdown(
        string scenario,
        uint256 totalGas,
        uint256 sloadCount,
        uint256 sstoreCount,
        uint256 computeGas,
        uint256 storageGas
    );

    struct GasSnapshot {
        uint256 gasAtStart;  // 32 bytes
        uint256 gasAtEnd;    // 32 bytes
        string label;        // dynamic size (32 bytes + length + data)
        // Note: This struct uses multiple 32-byte slots due to dynamic string
    }

    GasSnapshot[] public snapshots;
    uint256 public sloadCount;
    uint256 public sstoreCount;
    uint256 public lastGas;

    // Storage slot labels for tracking
    string constant SLOT_FROM_BALANCE = "balanceData[from]";
    string constant SLOT_TO_BALANCE = "balanceData[to]";
    string constant SLOT_PAYOUT_GROUP = "payoutData[groupId]";
    string constant SLOT_MULTIPLIER_DATA = "multipliers[multId]";

    /**
     * @dev Instrumented transfer function with gas profiling
     */
    function profiledTransfer(
        address from,
        address to,
        uint256 value
    ) public returns (uint256 gasUsed) {
        uint256 gasStart = gasleft();
        lastGas = gasStart;
        sloadCount = 0;
        sstoreCount = 0;
        delete snapshots;

        checkpoint("START");

        // Call the actual transfer
        _transfer(from, to, value);

        checkpoint("END");

        gasUsed = gasStart - gasleft();

        // Emit detailed breakdown
        uint256 storageGas = (sloadCount * 100) + (sstoreCount * 5000); // Warm: 100 SLOAD, 5000 SSTORE
        uint256 computeGas = gasUsed > storageGas ? gasUsed - storageGas : 0;

        emit TransferBreakdown(
            getScenarioType(from, to),
            gasUsed,
            sloadCount,
            sstoreCount,
            computeGas,
            storageGas
        );

        return gasUsed;
    }

    /**
     * @dev Track a gas measurement checkpoint
     */
    function checkpoint(string memory label) internal {
        uint256 currentGas = gasleft();
        uint256 gasUsed = lastGas - currentGas;

        snapshots.push(GasSnapshot({
            gasAtStart: lastGas,
            gasAtEnd: currentGas,
            label: label
        }));

        emit GasCheckpoint(label, currentGas, gasUsed);
        lastGas = currentGas;
    }

    /**
     * @dev Tracked version of _getBalanceData
     */
    function trackGetBalanceData(address addr) internal returns (TokenAccountData memory) {
        uint256 gasBefore = gasleft();
        TokenAccountData memory data = _getBalanceData(addr);
        uint256 gasAfter = gasleft();

        sloadCount++;
        emit StorageOperation("SLOAD", string(abi.encodePacked("balanceData[", addressToString(addr), "]")), gasBefore - gasAfter);

        return data;
    }

    /**
     * @dev Tracked version of _setBalanceData
     */
    function trackSetBalanceData(
        address addr,
        uint256 balance,
        uint256 shares,
        uint256 payoutGroupId,
        uint40 lastUpdateTime
    ) internal {
        uint256 gasBefore = gasleft();
        _setBalanceData(addr, balance, shares, payoutGroupId, lastUpdateTime);
        uint256 gasAfter = gasleft();

        sstoreCount++;
        emit StorageOperation("SSTORE", string(abi.encodePacked("balanceData[", addressToString(addr), "]")), gasBefore - gasAfter);
    }

    /**
     * @dev Get scenario type from addresses
     */
    function getScenarioType(address from, address to) internal view returns (string memory) {
        TokenAccountData memory fromWallet = _getBalanceData(from);
        TokenAccountData memory toWallet = _getBalanceData(to);

        if (fromWallet.payoutGroupId == 0 && toWallet.payoutGroupId == 0) {
            return "NO_PAYOUT";
        }

        if (fromWallet.payoutGroupId == toWallet.payoutGroupId && fromWallet.payoutGroupId > 0) {
            return "SAME_PAYOUT";
        }

        // Check if different multipliers
        if (fromWallet.payoutGroupId > 0 && toWallet.payoutGroupId > 0) {
            PayoutGroupData memory fromPayout = payoutData[fromWallet.payoutGroupId];
            PayoutGroupData memory toPayout = payoutData[toWallet.payoutGroupId];

            if (fromPayout.multiplierId == toPayout.multiplierId) {
                return "DIFF_PAYOUT_SAME_MULT";
            } else {
                return "DIFF_PAYOUT_DIFF_MULT";
            }
        }

        return "MIXED";
    }

    /**
     * @dev Get all snapshots
     */
    function getSnapshots() external view returns (GasSnapshot[] memory) {
        return snapshots;
    }

    /**
     * @dev Helper to convert address to string
     */
    function addressToString(address addr) internal pure returns (string memory) {
        bytes memory data = abi.encodePacked(addr);
        bytes memory alphabet = "0123456789abcdef";
        bytes memory str = new bytes(42);
        str[0] = '0';
        str[1] = 'x';
        for (uint256 i = 0; i < 20; i++) {
            str[2+i*2] = alphabet[uint8(data[i] >> 4)];
            str[3+i*2] = alphabet[uint8(data[i] & 0x0f)];
        }
        return string(str);
    }

    /**
     * @dev Get detailed transfer gas breakdown
     */
    function getTransferBreakdown(
        address from,
        address to,
        uint256 value
    ) external returns (
        uint256 totalGas,
        uint256 sloads,
        uint256 sstores,
        string memory scenario,
        uint256[] memory checkpointGas
    ) {
        uint256 gasStart = gasleft();
        profiledTransfer(from, to, value);
        totalGas = gasStart - gasleft();

        sloads = sloadCount;
        sstores = sstoreCount;
        scenario = getScenarioType(from, to);

        checkpointGas = new uint256[](snapshots.length);
        for (uint256 i = 0; i < snapshots.length; i++) {
            checkpointGas[i] = snapshots[i].gasAtStart - snapshots[i].gasAtEnd;
        }

        return (totalGas, sloads, sstores, scenario, checkpointGas);
    }
}


// --- File: @openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (proxy/utils/Initializable.sol)

pragma solidity ^0.8.2;

import "../../utils/AddressUpgradeable.sol";

/**
 * @dev This is a base contract to aid in writing upgradeable contracts, or any kind of contract that will be deployed
 * behind a proxy. Since proxied contracts do not make use of a constructor, it's common to move constructor logic to an
 * external initializer function, usually called `initialize`. It then becomes necessary to protect this initializer
 * function so it can only be called once. The {initializer} modifier provided by this contract will have this effect.
 *
 * The initialization functions use a version number. Once a version number is used, it is consumed and cannot be
 * reused. This mechanism prevents re-execution of each "step" but allows the creation of new initialization steps in
 * case an upgrade adds a module that needs to be initialized.
 *
 * For example:
 *
 * [.hljs-theme-light.nopadding]
 * ```solidity
 * contract MyToken is ERC20Upgradeable {
 *     function initialize() initializer public {
 *         __ERC20_init("MyToken", "MTK");
 *     }
 * }
 *
 * contract MyTokenV2 is MyToken, ERC20PermitUpgradeable {
 *     function initializeV2() reinitializer(2) public {
 *         __ERC20Permit_init("MyToken");
 *     }
 * }
 * ```
 *
 * TIP: To avoid leaving the proxy in an uninitialized state, the initializer function should be called as early as
 * possible by providing the encoded function call as the `_data` argument to {ERC1967Proxy-constructor}.
 *
 * CAUTION: When used with inheritance, manual care must be taken to not invoke a parent initializer twice, or to ensure
 * that all initializers are idempotent. This is not verified automatically as constructors are by Solidity.
 *
 * [CAUTION]
 * ====
 * Avoid leaving a contract uninitialized.
 *
 * An uninitialized contract can be taken over by an attacker. This applies to both a proxy and its implementation
 * contract, which may impact the proxy. To prevent the implementation contract from being used, you should invoke
 * the {_disableInitializers} function in the constructor to automatically lock it when it is deployed:
 *
 * [.hljs-theme-light.nopadding]
 * ```
 * /// @custom:oz-upgrades-unsafe-allow constructor
 * constructor() {
 *     _disableInitializers();
 * }
 * ```
 * ====
 */
abstract contract Initializable {
    /**
     * @dev Indicates that the contract has been initialized.
     * @custom:oz-retyped-from bool
     */
    uint8 private _initialized;

    /**
     * @dev Indicates that the contract is in the process of being initialized.
     */
    bool private _initializing;

    /**
     * @dev Triggered when the contract has been initialized or reinitialized.
     */
    event Initialized(uint8 version);

    /**
     * @dev A modifier that defines a protected initializer function that can be invoked at most once. In its scope,
     * `onlyInitializing` functions can be used to initialize parent contracts.
     *
     * Similar to `reinitializer(1)`, except that functions marked with `initializer` can be nested in the context of a
     * constructor.
     *
     * Emits an {Initialized} event.
     */
    modifier initializer() {
        bool isTopLevelCall = !_initializing;
        require(
            (isTopLevelCall && _initialized < 1) || (!AddressUpgradeable.isContract(address(this)) && _initialized == 1),
            "Initializable: contract is already initialized"
        );
        _initialized = 1;
        if (isTopLevelCall) {
            _initializing = true;
        }
        _;
        if (isTopLevelCall) {
            _initializing = false;
            emit Initialized(1);
        }
    }

    /**
     * @dev A modifier that defines a protected reinitializer function that can be invoked at most once, and only if the
     * contract hasn't been initialized to a greater version before. In its scope, `onlyInitializing` functions can be
     * used to initialize parent contracts.
     *
     * A reinitializer may be used after the original initialization step. This is essential to configure modules that
     * are added through upgrades and that require initialization.
     *
     * When `version` is 1, this modifier is similar to `initializer`, except that functions marked with `reinitializer`
     * cannot be nested. If one is invoked in the context of another, execution will revert.
     *
     * Note that versions can jump in increments greater than 1; this implies that if multiple reinitializers coexist in
     * a contract, executing them in the right order is up to the developer or operator.
     *
     * WARNING: setting the version to 255 will prevent any future reinitialization.
     *
     * Emits an {Initialized} event.
     */
    modifier reinitializer(uint8 version) {
        require(!_initializing && _initialized < version, "Initializable: contract is already initialized");
        _initialized = version;
        _initializing = true;
        _;
        _initializing = false;
        emit Initialized(version);
    }

    /**
     * @dev Modifier to protect an initialization function so that it can only be invoked by functions with the
     * {initializer} and {reinitializer} modifiers, directly or indirectly.
     */
    modifier onlyInitializing() {
        require(_initializing, "Initializable: contract is not initializing");
        _;
    }

    /**
     * @dev Locks the contract, preventing any future reinitialization. This cannot be part of an initializer call.
     * Calling this in the constructor of a contract will prevent that contract from being initialized or reinitialized
     * to any version. It is recommended to use this to lock implementation contracts that are designed to be called
     * through proxies.
     *
     * Emits an {Initialized} event the first time it is successfully executed.
     */
    function _disableInitializers() internal virtual {
        require(!_initializing, "Initializable: contract is initializing");
        if (_initialized != type(uint8).max) {
            _initialized = type(uint8).max;
            emit Initialized(type(uint8).max);
        }
    }

    /**
     * @dev Returns the highest version that has been initialized. See {reinitializer}.
     */
    function _getInitializedVersion() internal view returns (uint8) {
        return _initialized;
    }

    /**
     * @dev Returns `true` if the contract is currently initializing. See {onlyInitializing}.
     */
    function _isInitializing() internal view returns (bool) {
        return _initializing;
    }
}


// --- File: @openzeppelin/contracts-v5/token/ERC721/IERC721Receiver.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.4.0) (token/ERC721/IERC721Receiver.sol)

pragma solidity >=0.5.0;

/**
 * @title ERC-721 token receiver interface
 * @dev Interface for any contract that wants to support safeTransfers
 * from ERC-721 asset contracts.
 */
interface IERC721Receiver {
    /**
     * @dev Whenever an {IERC721} `tokenId` token is transferred to this contract via {IERC721-safeTransferFrom}
     * by `operator` from `from`, this function is called.
     *
     * It must return its Solidity selector to confirm the token transfer.
     * If any other value is returned or the interface is not implemented by the recipient, the transfer will be
     * reverted.
     *
     * The selector can be obtained in Solidity with `IERC721Receiver.onERC721Received.selector`.
     */
    function onERC721Received(
        address operator,
        address from,
        uint256 tokenId,
        bytes calldata data
    ) external returns (bytes4);
}


// --- File: contracts/facets/ClaimableRewardsFacet.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ClaimableRewardsBase } from "../ClaimableRewardsBase.sol";

/**
 * @title ClaimableRewardsFacet
 * @notice Diamond facet for claiming rewards functionality
 * @dev Handles all 4 claim functions with upToCheckpoint parameter
 *
 * @dev STORAGE: All storage variables inherited from ClaimableRewardsStorageV3 for shared access.
 *      Storage is shared with main contract through ClaimableRewardsStorageV3 inheritance.
 *
 * Functions:
 * - Claimer functions (2): claimAll, claimForAddresses
 * - Manager functions (2): claimAllTo, claimForAddressesTo
 *
 * All functions accept upToCheckpoint parameter:
 * - upToCheckpoint = false (default): claim rewards up to current time ("now")
 * - upToCheckpoint = true: claim rewards up to the last checkpoint time
 *
 * Authorization logic now delegated to ClaimableRewardsBase helpers (_isAuthorizedAsClaimer,
 * _isAuthorizedAsManager, _validateNotFrozen) to eliminate code duplication.
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract ClaimableRewardsFacet is ClaimableRewardsBase {
    // NOTE: Role constants (CLAIM_OPERATOR_ROLE, CLAIM_ADMIN_ROLE) inherited from ClaimableRewardsBase
    // NOTE: Shared errors are inherited via ClaimableRewardsBase:
    //       - From ClaimableRewardsErrors: InactivePayoutGroup, InvalidClaimer, NotAccountClaimer, PayoutGroupMismatch
    //       - From ClaimableRewardsBase: AddressFrozen, InsufficientFunds
    //       - From PaxosBaseAbstract (via ClaimableRewardsBase): ContractPaused, ZeroAddress

    // Facet-specific errors
    error InvalidDestination();

    // NOTE: whenNotPaused modifier inherited from PaxosBaseAbstract via ClaimableRewardsBase

    // Modifiers
    modifier validDestination(address destination) {
        if (destination == address(0)) revert InvalidDestination();
        _;
    }

    // ============ CLAIMER FUNCTIONS ============

    /**
     * @notice Claim all rewards for entire payout group (to configured destination)
     * @dev Callable by: Payout Group Claimer OR CLAIM_OPERATOR_ROLE
     * @param payoutGroupId The payout group ID
     * @return totalClaimed The total amount of rewards claimed
     */
    function claimAll(uint32 payoutGroupId) external whenNotPaused returns (uint256 totalClaimed) {
        return _claimAllAsClaimer(payoutGroupId);
    }

    /**
     * @notice Claim rewards for one or more accounts (to configured destination)
     * @dev Callable by: Payout Group Claimer OR CLAIM_OPERATOR_ROLE
     * @param payoutGroupId The payout group ID
     * @param accounts Array of accounts to claim for (can be single account)
     * @return totalClaimed The total amount of rewards claimed
     */
    function claimForAddresses(uint32 payoutGroupId, address[] calldata accounts) external whenNotPaused returns (uint256 totalClaimed) {
        return _claimForAddressesAsClaimer(payoutGroupId, accounts);
    }

    // ============ MANAGER FUNCTIONS ============

    /**
     * @notice Claim all rewards for entire payout group (to specified destination)
     * @dev Callable by: Payout Group Manager OR CLAIM_ADMIN_ROLE
     * @param payoutGroupId The payout group ID
     * @param destination The address to send claimed rewards to
     * @return totalClaimed The total amount of rewards claimed
     */
    function claimAllTo(uint32 payoutGroupId, address destination) external validDestination(destination) whenNotPaused returns (uint256 totalClaimed) {
        return _claimAllAsManager(payoutGroupId, destination);
    }

    /**
     * @notice Claim rewards for one or more accounts (to specified destination)
     * @dev Callable by: Payout Group Manager OR CLAIM_ADMIN_ROLE
     * @param payoutGroupId The payout group ID
     * @param accounts Array of accounts to claim for (can be single account)
     * @param destination The address to send rewards to
     * @return totalClaimed The total amount of rewards claimed
     */
    function claimForAddressesTo(uint32 payoutGroupId, address[] calldata accounts, address destination) external validDestination(destination) whenNotPaused returns (uint256 totalClaimed) {
        return _claimForAddressesAsManager(payoutGroupId, accounts, destination);
    }

    // ============ INTERNAL HELPER FUNCTIONS ============

    /**
     * @dev Internal helper for claimAll (claimer functions)
     * @param payoutGroupId The payout group ID
     * @return totalClaimed The total amount of rewards claimed
     */
    function _claimAllAsClaimer(uint32 payoutGroupId) internal returns (uint256) {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();

        // Check authorization and freeze status
        if (!_isAuthorizedAsClaimer(payoutGroupId)) revert NotAccountClaimer();

        address destination = _getPayoutDestination(uint32(payoutGroupId));
        if (destination == address(0)) revert InvalidDestination();

        _validateNotFrozen(msg.sender, address(0), destination);

        return _executeClaimAll(payoutGroupId, destination);
    }

    /**
     * @dev Internal helper for claimForAddresses (claimer functions)
     * @param payoutGroupId The payout group ID
     * @param accounts Array of accounts to claim for
     * @return totalClaimed The total amount of rewards claimed
     */
    function _claimForAddressesAsClaimer(uint32 payoutGroupId, address[] calldata accounts) internal returns (uint256) {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();

        // Check authorization
        if (!_isAuthorizedAsClaimer(payoutGroupId)) revert NotAccountClaimer();

        address destination = _getPayoutDestination(uint32(payoutGroupId));
        if (destination == address(0)) revert InvalidDestination();

        // Validate caller and destination are not frozen (account check happens in loop)
        _validateNotFrozen(msg.sender, address(0), destination);

        return _processBatchClaims(payoutGroupId, accounts, destination);
    }

    /**
     * @dev Internal helper for claimAllTo (manager functions)
     * @param payoutGroupId The payout group ID
     * @param destination The address to send claimed rewards to
     * @return totalClaimed The total amount of rewards claimed
     */
    function _claimAllAsManager(uint32 payoutGroupId, address destination) internal returns (uint256) {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();

        // Check authorization
        if (!_isAuthorizedAsManager(payoutGroupId)) revert InvalidClaimer();

        // Validate freeze status
        _validateNotFrozen(msg.sender, address(0), destination);

        return _executeClaimAll(payoutGroupId, destination);
    }

    /**
     * @dev Internal helper for claimForAddressesTo (manager functions)
     * @param payoutGroupId The payout group ID
     * @param accounts Array of accounts to claim for
     * @param destination The address to send rewards to
     * @return totalClaimed The total amount of rewards claimed
     */
    function _claimForAddressesAsManager(uint32 payoutGroupId, address[] calldata accounts, address destination) internal returns (uint256) {
        if (!_isPayoutGroupActive(payoutGroupId)) revert InactivePayoutGroup();

        // Check authorization
        if (!_isAuthorizedAsManager(payoutGroupId)) revert InvalidClaimer();

        // Validate caller and destination are not frozen (account check happens in loop)
        _validateNotFrozen(msg.sender, address(0), destination);

        return _processBatchClaims(payoutGroupId, accounts, destination);
    }

    /**
     * @dev Process batch claims for multiple accounts
     * @param payoutGroupId The payout group ID
     * @param accounts Array of accounts to claim for
     * @param destination The destination address for rewards
     * @return totalClaimed The total amount of rewards claimed
     */
    function _processBatchClaims(uint32 payoutGroupId, address[] calldata accounts, address destination) internal returns (uint256 totalClaimed) {
        uint256 accountCount = accounts.length;
        for (uint256 i = 0; i < accountCount;) {
            address account = accounts[i];

            TokenAccountData memory accountData = _getBalanceData(account);
            if (accountData.payoutGroupId != payoutGroupId) revert PayoutGroupMismatch(payoutGroupId, accountData.payoutGroupId);

            // Check if account being claimed is frozen (individual check per account)
            if (_isFrozen(account)) revert AddressFrozen();

            // OPTIMIZATION: Pass already-loaded accountData to avoid duplicate SLOAD
            totalClaimed += _claimIndividualRewardsWithData(account, accountData, destination);

            unchecked { ++i; }
        }

        emit RewardsClaimedBatch(payoutGroupId, msg.sender, destination, totalClaimed, accountCount);
        return totalClaimed;
    }
}


// --- File: @openzeppelin/contracts-upgradeable/utils/introspection/IERC165Upgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts v4.4.1 (utils/introspection/IERC165.sol)

pragma solidity ^0.8.0;

/**
 * @dev Interface of the ERC165 standard, as defined in the
 * https://eips.ethereum.org/EIPS/eip-165[EIP].
 *
 * Implementers can declare support of contract interfaces, which can then be
 * queried by others ({ERC165Checker}).
 *
 * For an implementation, see {ERC165}.
 */
interface IERC165Upgradeable {
    /**
     * @dev Returns true if this contract implements the interface defined by
     * `interfaceId`. See the corresponding
     * https://eips.ethereum.org/EIPS/eip-165#how-interfaces-are-identified[EIP section]
     * to learn more about how these ids are created.
     *
     * This function call must use less than 30 000 gas.
     */
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}


// --- File: contracts/ClaimableRewardsErrors.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title ClaimableRewardsErrors
 * @dev Shared error definitions for V3 claimable rewards system
 *
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract ClaimableRewardsErrors {
    // ==================================================================================
    // CORE ERRORS
    // ==================================================================================

    /**
     * @dev Thrown when attempting a claim operation but the claim source address is not set
     */
    error ClaimSourceNotSet();

    /**
     * @dev Thrown when the claim source does not have sufficient balance to fund a claim
     * @param required The amount of tokens required for the claim
     * @param available The actual balance available in the claim source
     */
    error InsufficientClaimSourceBalance(uint256 required, uint256 available);

    /**
     * @dev Thrown when attempting to register the claim source address to a payout group
     */
    error ClaimSourceCannotBeRegistered();

    // NOTE: AddressFrozen is NOT included here because it's already defined in PaxosBaseAbstract
    // and would cause a conflict when main contract inherits from both chains.
    // Facets get AddressFrozen from ClaimableRewardsBase where it's declared locally.

    // ==================================================================================
    // STORAGE ERRORS
    // ==================================================================================

    /**
     * @dev Thrown when total balance calculation would overflow
     */
    error TotalBalanceOverflow();

    /**
     * @dev Thrown when attempting to register an account that is already registered
     */
    error AlreadyRegistered();

    /**
     * @dev Thrown when attempting to operate on an unregistered account
     */
    error NotRegistered();

    // ==================================================================================
    // PAYOUT GROUP ERRORS
    // ==================================================================================

    /**
     * @dev Thrown when attempting to operate on an inactive payout group
     * @dev A payout group is inactive if it has been deleted or never created
     */
    error InactivePayoutGroup();

    /**
     * @dev Thrown when an invalid claimer address is provided
     * @dev Used in both claim operations and payout group management
     */
    error InvalidClaimer();

    /**
     * @dev Thrown when the caller is not authorized as the account claimer
     * @dev Used to restrict claim operations to authorized parties
     */
    error NotAccountClaimer();

    /**
     * @dev Thrown when attempting to operate with an invalid account address (e.g., zero address)
     */
    error InvalidAccount();

    /**
     * @dev Thrown when attempting to register the contract address to a payout group
     */
    error ContractCannotBeRegistered();

    /**
     * @dev Thrown when attempting to operate on a payout group that doesn't exist
     */
    error PayoutGroupNotFound();

    /**
     * @dev Thrown when attempting to accept a registration that doesn't exist
     */
    error NoRegistrationProposal();

    /**
     * @dev Thrown when the payout group ID in the proposal doesn't match the requested ID
     * @param expected The payout group ID in the pending proposal
     * @param actual The payout group ID provided in the accept call
     */
    error PayoutGroupMismatch(uint32 expected, uint32 actual);

    /**
     * @dev Thrown when attempting to cancel a proposal but caller is not the proposer
     */
    error NotProposer();

    // ==================================================================================
    // MULTIPLIER ERRORS
    // ==================================================================================

    /**
     * @dev Thrown when attempting to access a multiplier that doesn't exist
     * @param index The multiplier index that was not found
     */
    error MultiplierIndexNotFound(uint32 index);

    /**
     * @dev Thrown when minRate > maxRate in rate bounds configuration
     */
    error InvalidRateBounds();
}


// --- File: @openzeppelin/contracts/utils/math/Math.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/math/Math.sol)

pragma solidity ^0.8.0;

/**
 * @dev Standard math utilities missing in the Solidity language.
 */
library Math {
    enum Rounding {
        Down, // Toward negative infinity
        Up, // Toward infinity
        Zero // Toward zero
    }

    /**
     * @dev Returns the largest of two numbers.
     */
    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    /**
     * @dev Returns the smallest of two numbers.
     */
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    /**
     * @dev Returns the average of two numbers. The result is rounded towards
     * zero.
     */
    function average(uint256 a, uint256 b) internal pure returns (uint256) {
        // (a + b) / 2 can overflow.
        return (a & b) + (a ^ b) / 2;
    }

    /**
     * @dev Returns the ceiling of the division of two numbers.
     *
     * This differs from standard division with `/` in that it rounds up instead
     * of rounding down.
     */
    function ceilDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        // (a + b - 1) / b can overflow on addition, so we distribute.
        return a == 0 ? 0 : (a - 1) / b + 1;
    }

    /**
     * @notice Calculates floor(x * y / denominator) with full precision. Throws if result overflows a uint256 or denominator == 0
     * @dev Original credit to Remco Bloemen under MIT license (https://xn--2-umb.com/21/muldiv)
     * with further edits by Uniswap Labs also under MIT license.
     */
    function mulDiv(uint256 x, uint256 y, uint256 denominator) internal pure returns (uint256 result) {
        unchecked {
            // 512-bit multiply [prod1 prod0] = x * y. Compute the product mod 2^256 and mod 2^256 - 1, then use
            // use the Chinese Remainder Theorem to reconstruct the 512 bit result. The result is stored in two 256
            // variables such that product = prod1 * 2^256 + prod0.
            uint256 prod0; // Least significant 256 bits of the product
            uint256 prod1; // Most significant 256 bits of the product
            assembly {
                let mm := mulmod(x, y, not(0))
                prod0 := mul(x, y)
                prod1 := sub(sub(mm, prod0), lt(mm, prod0))
            }

            // Handle non-overflow cases, 256 by 256 division.
            if (prod1 == 0) {
                // Solidity will revert if denominator == 0, unlike the div opcode on its own.
                // The surrounding unchecked block does not change this fact.
                // See https://docs.soliditylang.org/en/latest/control-structures.html#checked-or-unchecked-arithmetic.
                return prod0 / denominator;
            }

            // Make sure the result is less than 2^256. Also prevents denominator == 0.
            require(denominator > prod1, "Math: mulDiv overflow");

            ///////////////////////////////////////////////
            // 512 by 256 division.
            ///////////////////////////////////////////////

            // Make division exact by subtracting the remainder from [prod1 prod0].
            uint256 remainder;
            assembly {
                // Compute remainder using mulmod.
                remainder := mulmod(x, y, denominator)

                // Subtract 256 bit number from 512 bit number.
                prod1 := sub(prod1, gt(remainder, prod0))
                prod0 := sub(prod0, remainder)
            }

            // Factor powers of two out of denominator and compute largest power of two divisor of denominator. Always >= 1.
            // See https://cs.stackexchange.com/q/138556/92363.

            // Does not overflow because the denominator cannot be zero at this stage in the function.
            uint256 twos = denominator & (~denominator + 1);
            assembly {
                // Divide denominator by twos.
                denominator := div(denominator, twos)

                // Divide [prod1 prod0] by twos.
                prod0 := div(prod0, twos)

                // Flip twos such that it is 2^256 / twos. If twos is zero, then it becomes one.
                twos := add(div(sub(0, twos), twos), 1)
            }

            // Shift in bits from prod1 into prod0.
            prod0 |= prod1 * twos;

            // Invert denominator mod 2^256. Now that denominator is an odd number, it has an inverse modulo 2^256 such
            // that denominator * inv = 1 mod 2^256. Compute the inverse by starting with a seed that is correct for
            // four bits. That is, denominator * inv = 1 mod 2^4.
            uint256 inverse = (3 * denominator) ^ 2;

            // Use the Newton-Raphson iteration to improve the precision. Thanks to Hensel's lifting lemma, this also works
            // in modular arithmetic, doubling the correct bits in each step.
            inverse *= 2 - denominator * inverse; // inverse mod 2^8
            inverse *= 2 - denominator * inverse; // inverse mod 2^16
            inverse *= 2 - denominator * inverse; // inverse mod 2^32
            inverse *= 2 - denominator * inverse; // inverse mod 2^64
            inverse *= 2 - denominator * inverse; // inverse mod 2^128
            inverse *= 2 - denominator * inverse; // inverse mod 2^256

            // Because the division is now exact we can divide by multiplying with the modular inverse of denominator.
            // This will give us the correct result modulo 2^256. Since the preconditions guarantee that the outcome is
            // less than 2^256, this is the final result. We don't need to compute the high bits of the result and prod1
            // is no longer required.
            result = prod0 * inverse;
            return result;
        }
    }

    /**
     * @notice Calculates x * y / denominator with full precision, following the selected rounding direction.
     */
    function mulDiv(uint256 x, uint256 y, uint256 denominator, Rounding rounding) internal pure returns (uint256) {
        uint256 result = mulDiv(x, y, denominator);
        if (rounding == Rounding.Up && mulmod(x, y, denominator) > 0) {
            result += 1;
        }
        return result;
    }

    /**
     * @dev Returns the square root of a number. If the number is not a perfect square, the value is rounded down.
     *
     * Inspired by Henry S. Warren, Jr.'s "Hacker's Delight" (Chapter 11).
     */
    function sqrt(uint256 a) internal pure returns (uint256) {
        if (a == 0) {
            return 0;
        }

        // For our first guess, we get the biggest power of 2 which is smaller than the square root of the target.
        //
        // We know that the "msb" (most significant bit) of our target number `a` is a power of 2 such that we have
        // `msb(a) <= a < 2*msb(a)`. This value can be written `msb(a)=2**k` with `k=log2(a)`.
        //
        // This can be rewritten `2**log2(a) <= a < 2**(log2(a) + 1)`
        // → `sqrt(2**k) <= sqrt(a) < sqrt(2**(k+1))`
        // → `2**(k/2) <= sqrt(a) < 2**((k+1)/2) <= 2**(k/2 + 1)`
        //
        // Consequently, `2**(log2(a) / 2)` is a good first approximation of `sqrt(a)` with at least 1 correct bit.
        uint256 result = 1 << (log2(a) >> 1);

        // At this point `result` is an estimation with one bit of precision. We know the true value is a uint128,
        // since it is the square root of a uint256. Newton's method converges quadratically (precision doubles at
        // every iteration). We thus need at most 7 iteration to turn our partial result with one bit of precision
        // into the expected uint128 result.
        unchecked {
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            result = (result + a / result) >> 1;
            return min(result, a / result);
        }
    }

    /**
     * @notice Calculates sqrt(a), following the selected rounding direction.
     */
    function sqrt(uint256 a, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = sqrt(a);
            return result + (rounding == Rounding.Up && result * result < a ? 1 : 0);
        }
    }

    /**
     * @dev Return the log in base 2, rounded down, of a positive value.
     * Returns 0 if given 0.
     */
    function log2(uint256 value) internal pure returns (uint256) {
        uint256 result = 0;
        unchecked {
            if (value >> 128 > 0) {
                value >>= 128;
                result += 128;
            }
            if (value >> 64 > 0) {
                value >>= 64;
                result += 64;
            }
            if (value >> 32 > 0) {
                value >>= 32;
                result += 32;
            }
            if (value >> 16 > 0) {
                value >>= 16;
                result += 16;
            }
            if (value >> 8 > 0) {
                value >>= 8;
                result += 8;
            }
            if (value >> 4 > 0) {
                value >>= 4;
                result += 4;
            }
            if (value >> 2 > 0) {
                value >>= 2;
                result += 2;
            }
            if (value >> 1 > 0) {
                result += 1;
            }
        }
        return result;
    }

    /**
     * @dev Return the log in base 2, following the selected rounding direction, of a positive value.
     * Returns 0 if given 0.
     */
    function log2(uint256 value, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = log2(value);
            return result + (rounding == Rounding.Up && 1 << result < value ? 1 : 0);
        }
    }

    /**
     * @dev Return the log in base 10, rounded down, of a positive value.
     * Returns 0 if given 0.
     */
    function log10(uint256 value) internal pure returns (uint256) {
        uint256 result = 0;
        unchecked {
            if (value >= 10 ** 64) {
                value /= 10 ** 64;
                result += 64;
            }
            if (value >= 10 ** 32) {
                value /= 10 ** 32;
                result += 32;
            }
            if (value >= 10 ** 16) {
                value /= 10 ** 16;
                result += 16;
            }
            if (value >= 10 ** 8) {
                value /= 10 ** 8;
                result += 8;
            }
            if (value >= 10 ** 4) {
                value /= 10 ** 4;
                result += 4;
            }
            if (value >= 10 ** 2) {
                value /= 10 ** 2;
                result += 2;
            }
            if (value >= 10 ** 1) {
                result += 1;
            }
        }
        return result;
    }

    /**
     * @dev Return the log in base 10, following the selected rounding direction, of a positive value.
     * Returns 0 if given 0.
     */
    function log10(uint256 value, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = log10(value);
            return result + (rounding == Rounding.Up && 10 ** result < value ? 1 : 0);
        }
    }

    /**
     * @dev Return the log in base 256, rounded down, of a positive value.
     * Returns 0 if given 0.
     *
     * Adding one to the result gives the number of pairs of hex symbols needed to represent `value` as a hex string.
     */
    function log256(uint256 value) internal pure returns (uint256) {
        uint256 result = 0;
        unchecked {
            if (value >> 128 > 0) {
                value >>= 128;
                result += 16;
            }
            if (value >> 64 > 0) {
                value >>= 64;
                result += 8;
            }
            if (value >> 32 > 0) {
                value >>= 32;
                result += 4;
            }
            if (value >> 16 > 0) {
                value >>= 16;
                result += 2;
            }
            if (value >> 8 > 0) {
                result += 1;
            }
        }
        return result;
    }

    /**
     * @dev Return the log in base 256, following the selected rounding direction, of a positive value.
     * Returns 0 if given 0.
     */
    function log256(uint256 value, Rounding rounding) internal pure returns (uint256) {
        unchecked {
            uint256 result = log256(value);
            return result + (rounding == Rounding.Up && 1 << (result << 3) < value ? 1 : 0);
        }
    }
}


// --- File: @openzeppelin/contracts/utils/structs/DoubleEndedQueue.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/structs/DoubleEndedQueue.sol)
pragma solidity ^0.8.4;

import "../math/SafeCast.sol";

/**
 * @dev A sequence of items with the ability to efficiently push and pop items (i.e. insert and remove) on both ends of
 * the sequence (called front and back). Among other access patterns, it can be used to implement efficient LIFO and
 * FIFO queues. Storage use is optimized, and all operations are O(1) constant time. This includes {clear}, given that
 * the existing queue contents are left in storage.
 *
 * The struct is called `Bytes32Deque`. Other types can be cast to and from `bytes32`. This data structure can only be
 * used in storage, and not in memory.
 * ```solidity
 * DoubleEndedQueue.Bytes32Deque queue;
 * ```
 *
 * _Available since v4.6._
 */
library DoubleEndedQueue {
    /**
     * @dev An operation (e.g. {front}) couldn't be completed due to the queue being empty.
     */
    error Empty();

    /**
     * @dev An operation (e.g. {at}) couldn't be completed due to an index being out of bounds.
     */
    error OutOfBounds();

    /**
     * @dev Indices are signed integers because the queue can grow in any direction. They are 128 bits so begin and end
     * are packed in a single storage slot for efficient access. Since the items are added one at a time we can safely
     * assume that these 128-bit indices will not overflow, and use unchecked arithmetic.
     *
     * Struct members have an underscore prefix indicating that they are "private" and should not be read or written to
     * directly. Use the functions provided below instead. Modifying the struct manually may violate assumptions and
     * lead to unexpected behavior.
     *
     * Indices are in the range [begin, end) which means the first item is at data[begin] and the last item is at
     * data[end - 1].
     */
    struct Bytes32Deque {
        int128 _begin;
        int128 _end;
        mapping(int128 => bytes32) _data;
    }

    /**
     * @dev Inserts an item at the end of the queue.
     */
    function pushBack(Bytes32Deque storage deque, bytes32 value) internal {
        int128 backIndex = deque._end;
        deque._data[backIndex] = value;
        unchecked {
            deque._end = backIndex + 1;
        }
    }

    /**
     * @dev Removes the item at the end of the queue and returns it.
     *
     * Reverts with `Empty` if the queue is empty.
     */
    function popBack(Bytes32Deque storage deque) internal returns (bytes32 value) {
        if (empty(deque)) revert Empty();
        int128 backIndex;
        unchecked {
            backIndex = deque._end - 1;
        }
        value = deque._data[backIndex];
        delete deque._data[backIndex];
        deque._end = backIndex;
    }

    /**
     * @dev Inserts an item at the beginning of the queue.
     */
    function pushFront(Bytes32Deque storage deque, bytes32 value) internal {
        int128 frontIndex;
        unchecked {
            frontIndex = deque._begin - 1;
        }
        deque._data[frontIndex] = value;
        deque._begin = frontIndex;
    }

    /**
     * @dev Removes the item at the beginning of the queue and returns it.
     *
     * Reverts with `Empty` if the queue is empty.
     */
    function popFront(Bytes32Deque storage deque) internal returns (bytes32 value) {
        if (empty(deque)) revert Empty();
        int128 frontIndex = deque._begin;
        value = deque._data[frontIndex];
        delete deque._data[frontIndex];
        unchecked {
            deque._begin = frontIndex + 1;
        }
    }

    /**
     * @dev Returns the item at the beginning of the queue.
     *
     * Reverts with `Empty` if the queue is empty.
     */
    function front(Bytes32Deque storage deque) internal view returns (bytes32 value) {
        if (empty(deque)) revert Empty();
        int128 frontIndex = deque._begin;
        return deque._data[frontIndex];
    }

    /**
     * @dev Returns the item at the end of the queue.
     *
     * Reverts with `Empty` if the queue is empty.
     */
    function back(Bytes32Deque storage deque) internal view returns (bytes32 value) {
        if (empty(deque)) revert Empty();
        int128 backIndex;
        unchecked {
            backIndex = deque._end - 1;
        }
        return deque._data[backIndex];
    }

    /**
     * @dev Return the item at a position in the queue given by `index`, with the first item at 0 and last item at
     * `length(deque) - 1`.
     *
     * Reverts with `OutOfBounds` if the index is out of bounds.
     */
    function at(Bytes32Deque storage deque, uint256 index) internal view returns (bytes32 value) {
        // int256(deque._begin) is a safe upcast
        int128 idx = SafeCast.toInt128(int256(deque._begin) + SafeCast.toInt256(index));
        if (idx >= deque._end) revert OutOfBounds();
        return deque._data[idx];
    }

    /**
     * @dev Resets the queue back to being empty.
     *
     * NOTE: The current items are left behind in storage. This does not affect the functioning of the queue, but misses
     * out on potential gas refunds.
     */
    function clear(Bytes32Deque storage deque) internal {
        deque._begin = 0;
        deque._end = 0;
    }

    /**
     * @dev Returns the number of items in the queue.
     */
    function length(Bytes32Deque storage deque) internal view returns (uint256) {
        // The interface preserves the invariant that begin <= end so we assume this will not overflow.
        // We also assume there are at most int256.max items in the queue.
        unchecked {
            return uint256(int256(deque._end) - int256(deque._begin));
        }
    }

    /**
     * @dev Returns true if the queue is empty.
     */
    function empty(Bytes32Deque storage deque) internal view returns (bool) {
        return deque._end <= deque._begin;
    }
}


// --- File: contracts/test/MultiplierGrowthLibTest.sol ---
// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { MultiplierGrowthLib } from "../lib/MultiplierGrowthLib.sol";

/**
 * @title MultiplierGrowthLibTest
 * @notice Test harness contract to expose MultiplierGrowthLib internal functions for unit testing
 */
contract MultiplierGrowthLibTest {
    /**
     * @notice Expose calculatePeriodsCrossed for testing
     */
    function calculatePeriodsCrossed(
        uint256 lastTime,
        uint256 currentTime,
        uint256 periodLength,
        uint256 referenceTime
    ) external pure returns (uint256) {
        return MultiplierGrowthLib.calculatePeriodsCrossed(
            lastTime,
            currentTime,
            periodLength,
            referenceTime
        );
    }

    /**
     * @notice Expose power for testing at multiplier precision (12 decimals)
     */
    function power(uint256 base, uint256 exponent) external pure returns (uint256) {
        return MultiplierGrowthLib.powerAtMultPrecision(base, exponent);
    }

    /**
     * @notice Expose projectMultiplier for testing (bidirectional)
     */
    function projectMultiplier(
        uint256 knownMultiplier,
        uint256 apr,
        uint256 knownTime,
        uint256 targetTime,
        uint256 periodLength,
        uint256 referenceTime
    ) external pure returns (uint256) {
        return MultiplierGrowthLib.projectMultiplier(
            knownMultiplier,
            apr,
            knownTime,
            targetTime,
            periodLength,
            referenceTime
        );
    }

    /**
     * @notice Forward projection wrapper (delegates to projectMultiplier)
     */
    function getForwardProjectedMultiplier(
        uint256 cachedMultiplier,
        uint256 apr,
        uint256 cachedTime,
        uint256 currentTime,
        uint256 periodLength,
        uint256 referenceTime
    ) external pure returns (uint256) {
        return MultiplierGrowthLib.projectMultiplier(
            cachedMultiplier,
            apr,
            cachedTime,
            currentTime,
            periodLength,
            referenceTime
        );
    }

    /**
     * @notice Backward projection wrapper (delegates to projectMultiplier)
     */
    function getBackwardProjectedMultiplier(
        uint256 futureMultiplier,
        uint256 apr,
        uint256 targetTime,
        uint256 futureTime,
        uint256 periodLength,
        uint256 referenceTime
    ) external pure returns (uint256) {
        return MultiplierGrowthLib.projectMultiplier(
            futureMultiplier,
            apr,
            futureTime,
            targetTime,
            periodLength,
            referenceTime
        );
    }
}


// --- File: @openzeppelin/contracts-upgradeable/access/AccessControlDefaultAdminRulesUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (access/AccessControlDefaultAdminRules.sol)

pragma solidity ^0.8.0;

import "./AccessControlUpgradeable.sol";
import "./IAccessControlDefaultAdminRulesUpgradeable.sol";
import "../utils/math/SafeCastUpgradeable.sol";
import "../interfaces/IERC5313Upgradeable.sol";
import {Initializable} from "../proxy/utils/Initializable.sol";

/**
 * @dev Extension of {AccessControl} that allows specifying special rules to manage
 * the `DEFAULT_ADMIN_ROLE` holder, which is a sensitive role with special permissions
 * over other roles that may potentially have privileged rights in the system.
 *
 * If a specific role doesn't have an admin role assigned, the holder of the
 * `DEFAULT_ADMIN_ROLE` will have the ability to grant it and revoke it.
 *
 * This contract implements the following risk mitigations on top of {AccessControl}:
 *
 * * Only one account holds the `DEFAULT_ADMIN_ROLE` since deployment until it's potentially renounced.
 * * Enforces a 2-step process to transfer the `DEFAULT_ADMIN_ROLE` to another account.
 * * Enforces a configurable delay between the two steps, with the ability to cancel before the transfer is accepted.
 * * The delay can be changed by scheduling, see {changeDefaultAdminDelay}.
 * * It is not possible to use another role to manage the `DEFAULT_ADMIN_ROLE`.
 *
 * Example usage:
 *
 * ```solidity
 * contract MyToken is AccessControlDefaultAdminRules {
 *   constructor() AccessControlDefaultAdminRules(
 *     3 days,
 *     msg.sender // Explicit initial `DEFAULT_ADMIN_ROLE` holder
 *    ) {}
 * }
 * ```
 *
 * _Available since v4.9._
 */
abstract contract AccessControlDefaultAdminRulesUpgradeable is Initializable, IAccessControlDefaultAdminRulesUpgradeable, IERC5313Upgradeable, AccessControlUpgradeable {
    // pending admin pair read/written together frequently
    address private _pendingDefaultAdmin;
    uint48 private _pendingDefaultAdminSchedule; // 0 == unset

    uint48 private _currentDelay;
    address private _currentDefaultAdmin;

    // pending delay pair read/written together frequently
    uint48 private _pendingDelay;
    uint48 private _pendingDelaySchedule; // 0 == unset

    /**
     * @dev Sets the initial values for {defaultAdminDelay} and {defaultAdmin} address.
     */
    function __AccessControlDefaultAdminRules_init(uint48 initialDelay, address initialDefaultAdmin) internal onlyInitializing {
        __AccessControlDefaultAdminRules_init_unchained(initialDelay, initialDefaultAdmin);
    }

    function __AccessControlDefaultAdminRules_init_unchained(uint48 initialDelay, address initialDefaultAdmin) internal onlyInitializing {
        require(initialDefaultAdmin != address(0), "AccessControl: 0 default admin");
        _currentDelay = initialDelay;
        _grantRole(DEFAULT_ADMIN_ROLE, initialDefaultAdmin);
    }

    /**
     * @dev See {IERC165-supportsInterface}.
     */
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IAccessControlDefaultAdminRulesUpgradeable).interfaceId || super.supportsInterface(interfaceId);
    }

    /**
     * @dev See {IERC5313-owner}.
     */
    function owner() public view virtual returns (address) {
        return defaultAdmin();
    }

    ///
    /// Override AccessControl role management
    ///

    /**
     * @dev See {AccessControl-grantRole}. Reverts for `DEFAULT_ADMIN_ROLE`.
     */
    function grantRole(bytes32 role, address account) public virtual override(AccessControlUpgradeable, IAccessControlUpgradeable) {
        require(role != DEFAULT_ADMIN_ROLE, "AccessControl: can't directly grant default admin role");
        super.grantRole(role, account);
    }

    /**
     * @dev See {AccessControl-revokeRole}. Reverts for `DEFAULT_ADMIN_ROLE`.
     */
    function revokeRole(bytes32 role, address account) public virtual override(AccessControlUpgradeable, IAccessControlUpgradeable) {
        require(role != DEFAULT_ADMIN_ROLE, "AccessControl: can't directly revoke default admin role");
        super.revokeRole(role, account);
    }

    /**
     * @dev See {AccessControl-renounceRole}.
     *
     * For the `DEFAULT_ADMIN_ROLE`, it only allows renouncing in two steps by first calling
     * {beginDefaultAdminTransfer} to the `address(0)`, so it's required that the {pendingDefaultAdmin} schedule
     * has also passed when calling this function.
     *
     * After its execution, it will not be possible to call `onlyRole(DEFAULT_ADMIN_ROLE)` functions.
     *
     * NOTE: Renouncing `DEFAULT_ADMIN_ROLE` will leave the contract without a {defaultAdmin},
     * thereby disabling any functionality that is only available for it, and the possibility of reassigning a
     * non-administrated role.
     */
    function renounceRole(bytes32 role, address account) public virtual override(AccessControlUpgradeable, IAccessControlUpgradeable) {
        if (role == DEFAULT_ADMIN_ROLE && account == defaultAdmin()) {
            (address newDefaultAdmin, uint48 schedule) = pendingDefaultAdmin();
            require(
                newDefaultAdmin == address(0) && _isScheduleSet(schedule) && _hasSchedulePassed(schedule),
                "AccessControl: only can renounce in two delayed steps"
            );
            delete _pendingDefaultAdminSchedule;
        }
        super.renounceRole(role, account);
    }

    /**
     * @dev See {AccessControl-_grantRole}.
     *
     * For `DEFAULT_ADMIN_ROLE`, it only allows granting if there isn't already a {defaultAdmin} or if the
     * role has been previously renounced.
     *
     * NOTE: Exposing this function through another mechanism may make the `DEFAULT_ADMIN_ROLE`
     * assignable again. Make sure to guarantee this is the expected behavior in your implementation.
     */
    function _grantRole(bytes32 role, address account) internal virtual override {
        if (role == DEFAULT_ADMIN_ROLE) {
            require(defaultAdmin() == address(0), "AccessControl: default admin already granted");
            _currentDefaultAdmin = account;
        }
        super._grantRole(role, account);
    }

    /**
     * @dev See {AccessControl-_revokeRole}.
     */
    function _revokeRole(bytes32 role, address account) internal virtual override {
        if (role == DEFAULT_ADMIN_ROLE && account == defaultAdmin()) {
            delete _currentDefaultAdmin;
        }
        super._revokeRole(role, account);
    }

    /**
     * @dev See {AccessControl-_setRoleAdmin}. Reverts for `DEFAULT_ADMIN_ROLE`.
     */
    function _setRoleAdmin(bytes32 role, bytes32 adminRole) internal virtual override {
        require(role != DEFAULT_ADMIN_ROLE, "AccessControl: can't violate default admin rules");
        super._setRoleAdmin(role, adminRole);
    }

    ///
    /// AccessControlDefaultAdminRules accessors
    ///

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function defaultAdmin() public view virtual returns (address) {
        return _currentDefaultAdmin;
    }

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function pendingDefaultAdmin() public view virtual returns (address newAdmin, uint48 schedule) {
        return (_pendingDefaultAdmin, _pendingDefaultAdminSchedule);
    }

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function defaultAdminDelay() public view virtual returns (uint48) {
        uint48 schedule = _pendingDelaySchedule;
        return (_isScheduleSet(schedule) && _hasSchedulePassed(schedule)) ? _pendingDelay : _currentDelay;
    }

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function pendingDefaultAdminDelay() public view virtual returns (uint48 newDelay, uint48 schedule) {
        schedule = _pendingDelaySchedule;
        return (_isScheduleSet(schedule) && !_hasSchedulePassed(schedule)) ? (_pendingDelay, schedule) : (0, 0);
    }

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function defaultAdminDelayIncreaseWait() public view virtual returns (uint48) {
        return 5 days;
    }

    ///
    /// AccessControlDefaultAdminRules public and internal setters for defaultAdmin/pendingDefaultAdmin
    ///

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function beginDefaultAdminTransfer(address newAdmin) public virtual onlyRole(DEFAULT_ADMIN_ROLE) {
        _beginDefaultAdminTransfer(newAdmin);
    }

    /**
     * @dev See {beginDefaultAdminTransfer}.
     *
     * Internal function without access restriction.
     */
    function _beginDefaultAdminTransfer(address newAdmin) internal virtual {
        uint48 newSchedule = SafeCastUpgradeable.toUint48(block.timestamp) + defaultAdminDelay();
        _setPendingDefaultAdmin(newAdmin, newSchedule);
        emit DefaultAdminTransferScheduled(newAdmin, newSchedule);
    }

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function cancelDefaultAdminTransfer() public virtual onlyRole(DEFAULT_ADMIN_ROLE) {
        _cancelDefaultAdminTransfer();
    }

    /**
     * @dev See {cancelDefaultAdminTransfer}.
     *
     * Internal function without access restriction.
     */
    function _cancelDefaultAdminTransfer() internal virtual {
        _setPendingDefaultAdmin(address(0), 0);
    }

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function acceptDefaultAdminTransfer() public virtual {
        (address newDefaultAdmin, ) = pendingDefaultAdmin();
        require(_msgSender() == newDefaultAdmin, "AccessControl: pending admin must accept");
        _acceptDefaultAdminTransfer();
    }

    /**
     * @dev See {acceptDefaultAdminTransfer}.
     *
     * Internal function without access restriction.
     */
    function _acceptDefaultAdminTransfer() internal virtual {
        (address newAdmin, uint48 schedule) = pendingDefaultAdmin();
        require(_isScheduleSet(schedule) && _hasSchedulePassed(schedule), "AccessControl: transfer delay not passed");
        _revokeRole(DEFAULT_ADMIN_ROLE, defaultAdmin());
        _grantRole(DEFAULT_ADMIN_ROLE, newAdmin);
        delete _pendingDefaultAdmin;
        delete _pendingDefaultAdminSchedule;
    }

    ///
    /// AccessControlDefaultAdminRules public and internal setters for defaultAdminDelay/pendingDefaultAdminDelay
    ///

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function changeDefaultAdminDelay(uint48 newDelay) public virtual onlyRole(DEFAULT_ADMIN_ROLE) {
        _changeDefaultAdminDelay(newDelay);
    }

    /**
     * @dev See {changeDefaultAdminDelay}.
     *
     * Internal function without access restriction.
     */
    function _changeDefaultAdminDelay(uint48 newDelay) internal virtual {
        uint48 newSchedule = SafeCastUpgradeable.toUint48(block.timestamp) + _delayChangeWait(newDelay);
        _setPendingDelay(newDelay, newSchedule);
        emit DefaultAdminDelayChangeScheduled(newDelay, newSchedule);
    }

    /**
     * @inheritdoc IAccessControlDefaultAdminRulesUpgradeable
     */
    function rollbackDefaultAdminDelay() public virtual onlyRole(DEFAULT_ADMIN_ROLE) {
        _rollbackDefaultAdminDelay();
    }

    /**
     * @dev See {rollbackDefaultAdminDelay}.
     *
     * Internal function without access restriction.
     */
    function _rollbackDefaultAdminDelay() internal virtual {
        _setPendingDelay(0, 0);
    }

    /**
     * @dev Returns the amount of seconds to wait after the `newDelay` will
     * become the new {defaultAdminDelay}.
     *
     * The value returned guarantees that if the delay is reduced, it will go into effect
     * after a wait that honors the previously set delay.
     *
     * See {defaultAdminDelayIncreaseWait}.
     */
    function _delayChangeWait(uint48 newDelay) internal view virtual returns (uint48) {
        uint48 currentDelay = defaultAdminDelay();

        // When increasing the delay, we schedule the delay change to occur after a period of "new delay" has passed, up
        // to a maximum given by defaultAdminDelayIncreaseWait, by default 5 days. For example, if increasing from 1 day
        // to 3 days, the new delay will come into effect after 3 days. If increasing from 1 day to 10 days, the new
        // delay will come into effect after 5 days. The 5 day wait period is intended to be able to fix an error like
        // using milliseconds instead of seconds.
        //
        // When decreasing the delay, we wait the difference between "current delay" and "new delay". This guarantees
        // that an admin transfer cannot be made faster than "current delay" at the time the delay change is scheduled.
        // For example, if decreasing from 10 days to 3 days, the new delay will come into effect after 7 days.
        return
            newDelay > currentDelay
                ? uint48(MathUpgradeable.min(newDelay, defaultAdminDelayIncreaseWait())) // no need to safecast, both inputs are uint48
                : currentDelay - newDelay;
    }

    ///
    /// Private setters
    ///

    /**
     * @dev Setter of the tuple for pending admin and its schedule.
     *
     * May emit a DefaultAdminTransferCanceled event.
     */
    function _setPendingDefaultAdmin(address newAdmin, uint48 newSchedule) private {
        (, uint48 oldSchedule) = pendingDefaultAdmin();

        _pendingDefaultAdmin = newAdmin;
        _pendingDefaultAdminSchedule = newSchedule;

        // An `oldSchedule` from `pendingDefaultAdmin()` is only set if it hasn't been accepted.
        if (_isScheduleSet(oldSchedule)) {
            // Emit for implicit cancellations when another default admin was scheduled.
            emit DefaultAdminTransferCanceled();
        }
    }

    /**
     * @dev Setter of the tuple for pending delay and its schedule.
     *
     * May emit a DefaultAdminDelayChangeCanceled event.
     */
    function _setPendingDelay(uint48 newDelay, uint48 newSchedule) private {
        uint48 oldSchedule = _pendingDelaySchedule;

        if (_isScheduleSet(oldSchedule)) {
            if (_hasSchedulePassed(oldSchedule)) {
                // Materialize a virtual delay
                _currentDelay = _pendingDelay;
            } else {
                // Emit for implicit cancellations when another delay was scheduled.
                emit DefaultAdminDelayChangeCanceled();
            }
        }

        _pendingDelay = newDelay;
        _pendingDelaySchedule = newSchedule;
    }

    ///
    /// Private helpers
    ///

    /**
     * @dev Defines if an `schedule` is considered set. For consistency purposes.
     */
    function _isScheduleSet(uint48 schedule) private pure returns (bool) {
        return schedule != 0;
    }

    /**
     * @dev Defines if an `schedule` is considered passed. For consistency purposes.
     */
    function _hasSchedulePassed(uint48 schedule) private view returns (bool) {
        return schedule < block.timestamp;
    }

    /**
     * @dev This empty reserved space is put in place to allow future versions to add new
     * variables without shifting down storage in the inheritance chain.
     * See https://docs.openzeppelin.com/contracts/4.x/upgradeable#storage_gaps
     */
    uint256[48] private __gap;
}


// --- File: contracts/PaxosTokenV2.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { BaseStorage } from "./BaseStorage.sol";
import { SupplyControl } from "./SupplyControl.sol";
import { EIP2612 } from "./lib/EIP2612.sol";
import { EIP3009 } from "./lib/EIP3009.sol";
import { EIP712 } from "./lib/EIP712.sol";
import { Roles } from "./lib/Roles.sol";
import { AccessControlDefaultAdminRulesUpgradeable } from "@openzeppelin/contracts-upgradeable/access/AccessControlDefaultAdminRulesUpgradeable.sol";

/**
 * @title PaxosTokenV2
 * @dev this contract is a Pausable ERC20 token with Burn and Mint
 * controlled by a `SupplyControl` contract.
 * NOTE: The storage defined here will actually be held in the Proxy
 * contract and all calls to this contract should be made through
 * the proxy, including admin actions done as owner or supplyController.
 * Any call to transfer against this contract should fail
 * with insufficient funds since no tokens will be issued there.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract PaxosTokenV2 is BaseStorage, EIP2612, EIP3009, AccessControlDefaultAdminRulesUpgradeable {
    /**
     * EVENTS
     */

    // ERC20 BASIC EVENTS
    event Transfer(address indexed from, address indexed to, uint256 value);

    // ERC20 EVENTS
    event Approval(address indexed owner, address indexed spender, uint256 value);

    // PAUSABLE EVENTS
    event Pause();
    event Unpause();

    // ASSET PROTECTION EVENTS
    event FrozenAddressWiped(address indexed addr);
    event FreezeAddress(address indexed addr);
    event UnfreezeAddress(address indexed addr);

    // SUPPLY CONTROL EVENTS
    event SupplyIncreased(address indexed to, uint256 value);
    event SupplyDecreased(address indexed from, uint256 value);
    event SupplyControlSet(address supplyControlAddress);

    // Event when sanction address changes.
    event SanctionedAddressListUpdate(address newSanctionedAddress);

    /**
     * ERRORS
     * NOTE: AlreadyPaused, AlreadyUnPaused inherited from PaxosBaseAbstract (via EIP2612/EIP3009)
     */
    error OnlySupplyController();
    error InsufficientFunds();
    error AddressNotFrozen();
    error ZeroValue();
    error InsufficientAllowance();
    error SupplyControllerUnchanged();
    error OnlySupplyControllerOrOwner();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * External Functions
     */

    /**
     * @notice Reclaim all tokens at the contract address
     * @dev Transfers the tokens this contract holds, to the owner of smart contract.
     * Note: This is not affected by freeze constraints.
     */
    function reclaimToken() external onlyRole(DEFAULT_ADMIN_ROLE) {
        uint256 _balance = balances[address(this)];
        address owner = owner();
        balances[address(this)] = 0;
        balances[owner] += _balance;
        emit Transfer(address(this), owner, _balance);
    }

    /**
     * @dev Update the supply control contract which controls minting and burning for this token.
     * @param supplyControlAddress Supply control contract address
     */
    function setSupplyControl(
        address supplyControlAddress
    ) external onlyRole(DEFAULT_ADMIN_ROLE) isNonZeroAddress(supplyControlAddress) {
        supplyControl = SupplyControl(supplyControlAddress);
        emit SupplyControlSet(supplyControlAddress);
    }

    /**
     * @notice Return the freeze status of an address.
     * @dev Check if whether the address is currently frozen.
     * @param addr The address to check if frozen.
     * @return A bool representing whether the given address is frozen.
     */
    function isFrozen(address addr) external view returns (bool) {
        return _isAddrFrozen(addr);
    }

    /**
     * Public Functions
     */

    /**
     * @notice Initialize the contract.
     * @dev Wrapper around {_initialize}. This is useful to get the version before
     * it is updated by {reinitializer}.
     * @param initialDelay Initial delay for changing the owner
     * @param initialOwner Address of the initial owner
     * @param pauser Address of the pauser
     * @param assetProtector Address of the asset protector
     */
    function initialize(uint48 initialDelay, address initialOwner, address pauser, address assetProtector) public {
        bool wasInitializedV1 = initializedV1;
        uint64 pastVersion = _getInitializedVersion();
        _initialize(pastVersion, initialDelay, initialOwner, pauser, assetProtector);
        if (wasInitializedV1 && pastVersion == 0) {
            _onUpgradeInitialize();
        }
    }

    /**
     * @dev Hook called during initialization only on the first upgrade from a
     * V1 contract (initializedV1 is true and OZ version was 0). Not called on
     * fresh deploys or subsequent upgrades (V2 → V3, etc.).
     */
    function _onUpgradeInitialize() internal virtual {}

    /**
     * @notice Returns the total supply of the token.
     * @return An uint256 representing the total supply of the token.
     */
    function totalSupply() public view returns (uint256) {
        return totalSupply_;
    }

    /**
     * @notice Execute a transfer
     * @dev Transfer token to the specified address from msg.sender
     * @param to The address to transfer to
     * @param value The amount to be transferred
     * @return True if successful
     */
    function transfer(address to, uint256 value) public whenNotPaused returns (bool) {
        _transfer(msg.sender, to, value);
        return true;
    }

    /**
     * @notice Gets the balance of the specified address
     * @param addr The address to query the the balance of
     * @return An uint256 representing the amount owned by the passed address
     */
    function balanceOf(address addr) public view returns (uint256) {
        return balances[addr];
    }

    /**
     * @notice Transfer tokens from one address to another
     * @param from address The address which you want to send tokens from
     * @param to address The address which you want to transfer to
     * @param value uint256 the amount of tokens to be transferred
     * @return True if successful
     */
    function transferFrom(address from, address to, uint256 value) public whenNotPaused returns (bool) {
        if (_isAddrFrozen(msg.sender)) revert AddressFrozen();
        _transferFromAllowance(from, to, value);
        return true;
    }

    /**
     * @notice Transfer tokens from one set of addresses to another in a single transaction
     * @param from addres[] The addresses which you want to send tokens from
     * @param to address[] The addresses which you want to transfer to
     * @param value uint256[] The amounts of tokens to be transferred
     * @return True if successful
     */
    function transferFromBatch(
        address[] calldata from,
        address[] calldata to,
        uint256[] calldata value
    ) public whenNotPaused returns (bool) {
        // Validate length of each parameter with "_from" argument to make sure lengths of all input arguments are the same.
        if (to.length != from.length || value.length != from.length) revert ArgumentLengthMismatch();
        if (_isAddrFrozen(msg.sender)) revert AddressFrozen();
        for (uint16 i = 0; i < from.length; i++) {
            _transferFromAllowance(from[i], to[i], value[i]);
        }
        return true;
    }

    /**
     * @notice Set allowance of spender to spend tokens on behalf of msg.sender
     * @dev Approve the passed address to spend the specified amount of tokens on behalf of msg.sender.
     * Beware that changing an allowance with this method brings the risk that someone may use both the old
     * and the new allowance by unfortunate transaction ordering. One possible solution to mitigate this
     * race condition is to first reduce the spender's allowance to 0 and set the desired value afterwards:
     * https://github.com/ethereum/EIPs/issues/20#issuecomment-263524729
     * @param spender The address which will spend the funds
     * @param value The amount of tokens to be spent
     * @return True if successful
     */
    function approve(address spender, uint256 value) public whenNotPaused isNonZeroAddress(spender) returns (bool) {
        if (_isAddrFrozen(spender) || _isAddrFrozen(msg.sender)) revert AddressFrozen();
        _approve(msg.sender, spender, value);
        return true;
    }

    /**
     * @notice Increase the allowance of spender to spend tokens on behalf of msg.sender
     * @dev Increase the amount of tokens that an owner allowed to a spender.
     * To increment allowed value is better to use this function to avoid 2 calls (and wait until the first transaction
     * is mined) instead of approve.
     * @param spender The address which will spend the funds
     * @param addedValue The amount of tokens to increase the allowance by
     * @return True if successful
     */
    function increaseApproval(address spender, uint256 addedValue) public whenNotPaused returns (bool) {
        if (_isAddrFrozen(spender) || _isAddrFrozen(msg.sender)) revert AddressFrozen();
        if (addedValue == 0) revert ZeroValue();
        allowed[msg.sender][spender] += addedValue;
        emit Approval(msg.sender, spender, allowed[msg.sender][spender]);
        return true;
    }

    /**
     * @notice Decrease the allowance of spender to spend tokens on behalf of msg.sender
     * @dev Decrease the amount of tokens that an owner allowed to a spender.
     * To decrement allowed value is better to use this function to avoid 2 calls (and wait until the first transaction
     * is mined) instead of approve.
     * @param spender The address which will spend the funds
     * @param subtractedValue The amount of tokens to decrease the allowance by
     * @return True if successful
     */
    function decreaseApproval(address spender, uint256 subtractedValue) public whenNotPaused returns (bool) {
        if (_isAddrFrozen(spender) || _isAddrFrozen(msg.sender)) revert AddressFrozen();
        if (subtractedValue == 0) revert ZeroValue();
        if (subtractedValue > allowed[msg.sender][spender]) {
            allowed[msg.sender][spender] = 0;
        } else {
            allowed[msg.sender][spender] -= subtractedValue;
        }
        emit Approval(msg.sender, spender, allowed[msg.sender][spender]);
        return true;
    }

    /**
     * @dev Get the amount of token allowance that an owner allowed to a spender
     * @param owner address The address which owns the funds
     * @param spender address The address which will spend the funds
     * @return A uint256 specifying the amount of tokens still available for the spender
     */
    function allowance(address owner, address spender) public view returns (uint256) {
        return allowed[owner][spender];
    }

    /**
     * @notice Pause the contract
     * @dev called by the owner to pause, triggers stopped state
     */
    function pause() public onlyRole(Roles.PAUSE_ROLE) {
        if (paused) revert AlreadyPaused();
        paused = true;
        emit Pause();
    }

    /**
     * @notice Unpause the contract
     * @dev called by the owner to unpause, returns to normal state
     */
    function unpause() public onlyRole(Roles.PAUSE_ROLE) {
        if (!paused) revert AlreadyUnPaused();
        paused = false;
        emit Unpause();
    }

    // ASSET PROTECTION FUNCTIONALITY
    /**
     * @notice Wipe the token balance of a frozen address
     * @dev Wipes the balance of a frozen address, and burns the tokens
     * @param addr The new frozen address to wipe
     */
    function wipeFrozenAddress(address addr) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        if (!_isAddrFrozen(addr)) revert AddressNotFrozen();
        uint256 balance = balances[addr];
        balances[addr] = 0;
        totalSupply_ -= balance;
        emit FrozenAddressWiped(addr);
        emit SupplyDecreased(addr, balance);
        emit Transfer(addr, address(0), balance);
    }

    /**
     * @dev Freezes an address balance from being transferred.
     * @param addr The address to freeze.
     */
    function freeze(address addr) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        _freeze(addr);
    }

    /**
     * @dev Freezes all addresses balance from being transferred.
     * @param addresses The addresses to freeze.
     */
    function freezeBatch(address[] calldata addresses) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        for (uint256 i = 0; i < addresses.length; ) {
            _freeze(addresses[i]);
            unchecked {
                ++i;
            }
        }
    }

    /**
     * @dev Unfreezes an address balance allowing transfer.
     * @param addr The new address to unfreeze.
     */
    function unfreeze(address addr) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        _unfreeze(addr);
    }

    /**
     * @dev Unfreezes all addresses balance from being transferred.
     * @param addresses The addresses to unfreeze.
     */
    function unfreezeBatch(address[] calldata addresses) public onlyRole(Roles.ASSET_PROTECTION_ROLE) {
        for (uint256 i = 0; i < addresses.length; ) {
            _unfreeze(addresses[i]);
            unchecked {
                ++i;
            }
        }
    }

    /**
     * @notice Increases the total supply by minting the specified number of tokens to the supply controller account.
     * Function is marked virtual to aid in testing, but is never overridden on the actual token.
     * @param value The number of tokens to add
     * @param mintToAddress Address to mint tokens to.
     * @return success A boolean that indicates if the operation was successful
     */
    function increaseSupplyToAddress(uint256 value, address mintToAddress) public virtual returns (bool success) {
        require(!_isAddrFrozen(mintToAddress), "mintToAddress frozen");
        supplyControl.canMintToAddress(mintToAddress, value, msg.sender);

        totalSupply_ += value;
        balances[mintToAddress] += value;
        emit SupplyIncreased(mintToAddress, value);
        emit Transfer(address(0), mintToAddress, value);
        return true;
    }

    /**
     * @dev Wrapper around 'increaseSupplyToAddress' to extend the API
     * @param value The number of tokens to add. 
     * @return success A boolean that indicates if the operation was successful
     */
    function increaseSupply(uint256 value) public returns (bool success) {
        return increaseSupplyToAddress(value, msg.sender);
    }

    /**
     * @dev Wrapper around `increaseSupplyToAddress` to extend the API
     * @param account Address to mint tokens to
     * @param amount The number of tokens to add
     */
    function mint(address account, uint256 amount) public {
        increaseSupplyToAddress(amount, account);
    }

    /**
     * @notice Decreases the total supply by burning the specified number of tokens.  Can only be called by a
     * supply controller. Function is marked virtual to aid in testing, but is never overridden on the actual token.
     * @param value The number of tokens to remove
     * @param burnFromAddress Address to burn tokens from.
     * @return success A boolean that indicates if the operation was successful
     */
    function decreaseSupplyFromAddress(uint256 value, address burnFromAddress) public virtual returns (bool success) {
        require(!_isAddrFrozen(burnFromAddress), "burnFromAddress frozen");
        supplyControl.canBurnFromAddress(burnFromAddress, msg.sender);
        if (value > balances[burnFromAddress]) revert InsufficientFunds();

        balances[burnFromAddress] -= value;
        totalSupply_ -= value;
        emit SupplyDecreased(burnFromAddress, value);
        emit Transfer(burnFromAddress, address(0), value);
        return true;
    }

    /**
     * @dev Wrapper around 'decreaseSupplyFromAddress' to extend the API
     * @param value The number of tokens to remove.  
     * @return success A boolean that indicates if the operation was successful
     */
    function decreaseSupply(uint256 value) public returns (bool success) {
        return decreaseSupplyFromAddress(value, msg.sender);
    }

    /**
     * @dev Wrapper around `decreaseSupply` to extend the API
     * @param amount The number of tokens to remove
     */
    function burn(uint256 amount) public {
        decreaseSupply(amount);
    }

    /**
     * Internal Functions
     */

    /**
     * @dev See {PaxosBaseAbstract-_isPaused}
     */
    function _isPaused() internal view override returns (bool) {
        return paused;
    }

    /**
     * @dev See {PaxosBaseAbstract-_isAddrFrozen}
     */
    function _isAddrFrozen(address addr) internal view virtual override returns (bool) {
        return frozen[addr];
    }

    /**
     * @dev Internal function to transfer balances from => to.
     * Internal to the contract - see transferFrom and transferFromBatch.
     * @param from address The address which you want to send tokens from
     * @param to address The address which you want to transfer to
     * @param value uint256 the amount of tokens to be transferred
     */
    function _transferFromAllowance(address from, address to, uint256 value) internal {
        if (value > allowed[from][msg.sender]) revert InsufficientAllowance();
        _transfer(from, to, value);
        allowed[from][msg.sender] -= value;
    }

    /**
     * @dev See {PaxosBaseAbstract-_approve}
     */
    function _approve(address owner, address spender, uint256 value) internal override {
        allowed[owner][spender] = value;
        emit Approval(owner, spender, value);
    }

    /**
     * @dev See {PaxosBaseAbstract-_transfer}
     */
    function _transfer(address from, address to, uint256 value) internal override isNonZeroAddress(to) {
        if (_isAddrFrozen(to) || _isAddrFrozen(from)) revert AddressFrozen();
        if (value > balances[from]) revert InsufficientFunds();

        balances[from] -= value;
        balances[to] += value;
        emit Transfer(from, to, value);
    }

    /**
     * Private Functions
     */

    /**
     * @dev Called on deployment, can only be called once. If the contract is ever upgraded,
     * the version in reinitializer will be incremented and additional initialization logic
     * can be added for the new version.
     * @param pastVersion Previous contract version
     * @param initialDelay Initial delay for changing the owner
     * @param initialOwner Address of the initial owner
     * @param pauser Address of the pauser
     * @param assetProtector Address of the asset protector
     * @custom:oz-upgrades-validate-as-initializer
     */
    function _initialize(
        uint64 pastVersion,
        uint48 initialDelay,
        address initialOwner,
        address pauser,
        address assetProtector
    ) private reinitializer(2) {
        _initializeV1(pastVersion);
        _initializeV2(initialDelay, initialOwner, pauser, assetProtector);
    }

    /**
     * @dev Called on deployment to initialize V1 state. If contract already initialized,
     * it returns immediately.
     * @param pastVersion Previous contract version
     */
    function _initializeV1(uint64 pastVersion) private {
        if (pastVersion < 1 && !initializedV1) {
            totalSupply_ = 0;
            initializedV1 = true;
        }
    }

    /**
     * @dev Called on deployment to initialize V2 state
     * @param initialDelay Initial delay for changing the owner
     * @param initialOwner Address of the initial owner
     * @param pauser Address of the pauser
     * @param assetProtector Address of the assetProtector
     */
    function _initializeV2(
        uint48 initialDelay,
        address initialOwner,
        address pauser,
        address assetProtector
    ) private isNonZeroAddress(pauser) isNonZeroAddress(assetProtector) {
        __AccessControlDefaultAdminRules_init(initialDelay, initialOwner);
        _grantRole(Roles.PAUSE_ROLE, pauser);
        _grantRole(Roles.ASSET_PROTECTION_ROLE, assetProtector);
    }

    /**
     * @dev Freezes an address balance from being transferred.
     * Virtual to allow tokens with different storage layouts (e.g., PAXG)
     * to override with storage-compatible implementations.
     * @param addr The addresses to freeze.
     */
    function _freeze(address addr) internal virtual {
        frozen[addr] = true;
        emit FreezeAddress(addr);
    }

    /**
     * @dev Unfreezes an address balance from being transferred.
     * Virtual to allow tokens with different storage layouts (e.g., PAXG)
     * to override with storage-compatible implementations.
     * @param addr The addresses to unfreeze.
     */
    function _unfreeze(address addr) internal virtual {
        delete frozen[addr];
        emit UnfreezeAddress(addr);
    }

    /**
     * @notice EIP712 Domain Separator
     * @dev Returns domain separator, always recomputed to handle chain forks
     * @return The domain separator for EIP-712 signatures
     */
    function DOMAIN_SEPARATOR() public view override returns (bytes32) {
        return EIP712._makeDomainSeparator(name(), "1");
    }
}


// --- File: @openzeppelin/contracts-v5/access/IAccessControl.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.4.0) (access/IAccessControl.sol)

pragma solidity >=0.8.4;

/**
 * @dev External interface of AccessControl declared to support ERC-165 detection.
 */
interface IAccessControl {
    /**
     * @dev The `account` is missing a role.
     */
    error AccessControlUnauthorizedAccount(address account, bytes32 neededRole);

    /**
     * @dev The caller of a function is not the expected one.
     *
     * NOTE: Don't confuse with {AccessControlUnauthorizedAccount}.
     */
    error AccessControlBadConfirmation();

    /**
     * @dev Emitted when `newAdminRole` is set as ``role``'s admin role, replacing `previousAdminRole`
     *
     * `DEFAULT_ADMIN_ROLE` is the starting admin for all roles, despite
     * {RoleAdminChanged} not being emitted to signal this.
     */
    event RoleAdminChanged(bytes32 indexed role, bytes32 indexed previousAdminRole, bytes32 indexed newAdminRole);

    /**
     * @dev Emitted when `account` is granted `role`.
     *
     * `sender` is the account that originated the contract call. This account bears the admin role (for the granted role).
     * Expected in cases where the role was granted using the internal {AccessControl-_grantRole}.
     */
    event RoleGranted(bytes32 indexed role, address indexed account, address indexed sender);

    /**
     * @dev Emitted when `account` is revoked `role`.
     *
     * `sender` is the account that originated the contract call:
     *   - if using `revokeRole`, it is the admin role bearer
     *   - if using `renounceRole`, it is the role bearer (i.e. `account`)
     */
    event RoleRevoked(bytes32 indexed role, address indexed account, address indexed sender);

    /**
     * @dev Returns `true` if `account` has been granted `role`.
     */
    function hasRole(bytes32 role, address account) external view returns (bool);

    /**
     * @dev Returns the admin role that controls `role`. See {grantRole} and
     * {revokeRole}.
     *
     * To change a role's admin, use {AccessControl-_setRoleAdmin}.
     */
    function getRoleAdmin(bytes32 role) external view returns (bytes32);

    /**
     * @dev Grants `role` to `account`.
     *
     * If `account` had not been already granted `role`, emits a {RoleGranted}
     * event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     */
    function grantRole(bytes32 role, address account) external;

    /**
     * @dev Revokes `role` from `account`.
     *
     * If `account` had been granted `role`, emits a {RoleRevoked} event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     */
    function revokeRole(bytes32 role, address account) external;

    /**
     * @dev Revokes `role` from the calling account.
     *
     * Roles are often managed via {grantRole} and {revokeRole}: this function's
     * purpose is to provide a mechanism for accounts to lose their privileges
     * if they are compromised (such as when a trusted device is misplaced).
     *
     * If the calling account had been granted `role`, emits a {RoleRevoked}
     * event.
     *
     * Requirements:
     *
     * - the caller must be `callerConfirmation`.
     */
    function renounceRole(bytes32 role, address callerConfirmation) external;
}


// --- File: @openzeppelin/contracts-v5/token/ERC721/utils/ERC721Holder.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.5.0) (token/ERC721/utils/ERC721Holder.sol)

pragma solidity ^0.8.20;

import {IERC721Receiver} from "../IERC721Receiver.sol";

/**
 * @dev Implementation of the {IERC721Receiver} interface.
 *
 * Accepts all token transfers.
 * Make sure the contract is able to use its token with {IERC721-safeTransferFrom}, {IERC721-approve} or
 * {IERC721-setApprovalForAll}.
 *
 * @custom:stateless
 */
abstract contract ERC721Holder is IERC721Receiver {
    /**
     * @dev See {IERC721Receiver-onERC721Received}.
     *
     * Always returns `IERC721Receiver.onERC721Received.selector`.
     */
    function onERC721Received(address, address, uint256, bytes memory) public virtual returns (bytes4) {
        return this.onERC721Received.selector;
    }
}


// --- File: @openzeppelin/contracts-v5/token/ERC1155/IERC1155Receiver.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.4.0) (token/ERC1155/IERC1155Receiver.sol)

pragma solidity >=0.6.2;

import {IERC165} from "../../utils/introspection/IERC165.sol";

/**
 * @dev Interface that must be implemented by smart contracts in order to receive
 * ERC-1155 token transfers.
 */
interface IERC1155Receiver is IERC165 {
    /**
     * @dev Handles the receipt of a single ERC-1155 token type. This function is
     * called at the end of a `safeTransferFrom` after the balance has been updated.
     *
     * NOTE: To accept the transfer, this must return
     * `bytes4(keccak256("onERC1155Received(address,address,uint256,uint256,bytes)"))`
     * (i.e. 0xf23a6e61, or its own function selector).
     *
     * @param operator The address which initiated the transfer (i.e. msg.sender)
     * @param from The address which previously owned the token
     * @param id The ID of the token being transferred
     * @param value The amount of tokens being transferred
     * @param data Additional data with no specified format
     * @return `bytes4(keccak256("onERC1155Received(address,address,uint256,uint256,bytes)"))` if transfer is allowed
     */
    function onERC1155Received(
        address operator,
        address from,
        uint256 id,
        uint256 value,
        bytes calldata data
    ) external returns (bytes4);

    /**
     * @dev Handles the receipt of a multiple ERC-1155 token types. This function
     * is called at the end of a `safeBatchTransferFrom` after the balances have
     * been updated.
     *
     * NOTE: To accept the transfer(s), this must return
     * `bytes4(keccak256("onERC1155BatchReceived(address,address,uint256[],uint256[],bytes)"))`
     * (i.e. 0xbc197c81, or its own function selector).
     *
     * @param operator The address which initiated the batch transfer (i.e. msg.sender)
     * @param from The address which previously owned the token
     * @param ids An array containing ids of each token being transferred (order and length must match values array)
     * @param values An array containing amounts of each token being transferred (order and length must match ids array)
     * @param data Additional data with no specified format
     * @return `bytes4(keccak256("onERC1155BatchReceived(address,address,uint256[],uint256[],bytes)"))` if transfer is allowed
     */
    function onERC1155BatchReceived(
        address operator,
        address from,
        uint256[] calldata ids,
        uint256[] calldata values,
        bytes calldata data
    ) external returns (bytes4);
}


// --- File: contracts/lib/Roles.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @title Roles
 * @notice Centralized role constants for access control across the token system
 * @dev All role identifiers are keccak256 hashes of role names
 *
 * Role Organization:
 * - Multiplier Management: Control reward calculation parameters
 * - Payout Group Management: Control reward distribution groups
 * - Claim Management: Control reward claiming operations
 * - Admin/Protection: Control token pause and freeze operations
 */
library Roles {
    // ==================== Multiplier Management Roles ====================

    /**
     * @dev Controls multiplier lifecycle (create, delete) and reward rate parameters.
     * This role manages the fundamental reward calculation mechanisms but CANNOT redirect funds.
     * Typical holder: Admin cold wallet
     * keccak256("MULT_ADMIN_ROLE")
     */
    bytes32 internal constant MULT_ADMIN_ROLE = 0xf87083816642e3d7d4c29c8bd120d38d20e635cf3accc9943b0756f540e63540;

    /**
     * @dev Schedules future rate changes for multipliers (time-delayed updates).
     * This role enables operational flexibility for rate adjustments but CANNOT redirect funds.
     * Typical holder: Hot wallet
     * keccak256("MULT_RATE_ROLE")
     */
    bytes32 internal constant MULT_RATE_ROLE = 0x14682d1851e1b102da952c0c155677821e8e89b896948538617aeba3934d06d0;

    // ==================== Payout Group Management Roles ====================

    /**
     * @dev Manages payout group lifecycle (create, delete), account registrations, and multiplier assignments.
     * This role controls which accounts earn rewards in which groups and which multiplier curve is applied,
     * but CANNOT redirect funds (claims always go to pre-configured destinations).
     * Typical holder: Hot wallet
     * keccak256("PAYOUT_GROUP_REGISTRAR_ROLE")
     */
    bytes32 internal constant PAYOUT_GROUP_REGISTRAR_ROLE = 0xf5c39a02a674f3b0c47512a808c655a0c55648b86b6692986c44c50338bc017b;

    /**
     * @dev Configures payout group parameters (claimer, manager, destination).
     * ⚠️ PRIVILEGED: This role CAN redirect funds by changing payout destinations to arbitrary addresses.
     * Must be held by a highly secure wallet due to fund redirection capability.
     * Typical holder: Cold wallet
     * keccak256("PAYOUT_GROUP_ADMIN_ROLE")
     */
    bytes32 internal constant PAYOUT_GROUP_ADMIN_ROLE = 0x2a0ee64a69dc50e5023a090c1c7c133118b1a3e330e9b8e053b6b63523a91a9d;

    // ==================== Claim Management Roles ====================

    /**
     * @dev Claims rewards for payout groups to their pre-configured destinations.
     * This role enables operational claiming but CANNOT redirect funds to arbitrary addresses
     * (destination is determined by payout group configuration).
     * Typical holder: Hot wallet
     * keccak256("CLAIM_OPERATOR_ROLE")
     */
    bytes32 internal constant CLAIM_OPERATOR_ROLE = 0x36dc7495d0ae0bc2a620bf292049e4d4e5f800043895b13c08a1977d3a3297f5;

    /**
     * @dev Claims rewards for payout groups with ability to specify custom destination addresses.
     * ⚠️ PRIVILEGED: This role CAN redirect funds by specifying arbitrary claim destinations.
     * Must be held by a highly secure wallet due to fund redirection capability.
     * Typical holder: Cold wallet
     * keccak256("CLAIM_ADMIN_ROLE")
     */
    bytes32 internal constant CLAIM_ADMIN_ROLE = 0xb552f1bea17e2734c4b1d253bbc784c04b883a78e93589442d4b5d6e6a2f73bd;

    // ==================== Admin/Protection Roles ====================

    /**
     * @dev Controls token pause/unpause functionality.
     * keccak256("PAUSE_ROLE")
     */
    bytes32 internal constant PAUSE_ROLE = 0x139c2898040ef16910dc9f44dc697df79363da767d8bc92f2e310312b816e46d;

    /**
     * @dev Controls address freeze/unfreeze and balance wipe functionality.
     * keccak256("ASSET_PROTECTION_ROLE")
     */
    bytes32 internal constant ASSET_PROTECTION_ROLE = 0xe3e4f9d7569515307c0cdec302af069a93c9e33f325269bac70e6e22465a9796;
}


// --- File: @openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (access/AccessControl.sol)

pragma solidity ^0.8.0;

import "./IAccessControlUpgradeable.sol";
import "../utils/ContextUpgradeable.sol";
import "../utils/StringsUpgradeable.sol";
import "../utils/introspection/ERC165Upgradeable.sol";
import {Initializable} from "../proxy/utils/Initializable.sol";

/**
 * @dev Contract module that allows children to implement role-based access
 * control mechanisms. This is a lightweight version that doesn't allow enumerating role
 * members except through off-chain means by accessing the contract event logs. Some
 * applications may benefit from on-chain enumerability, for those cases see
 * {AccessControlEnumerable}.
 *
 * Roles are referred to by their `bytes32` identifier. These should be exposed
 * in the external API and be unique. The best way to achieve this is by
 * using `public constant` hash digests:
 *
 * ```solidity
 * bytes32 public constant MY_ROLE = keccak256("MY_ROLE");
 * ```
 *
 * Roles can be used to represent a set of permissions. To restrict access to a
 * function call, use {hasRole}:
 *
 * ```solidity
 * function foo() public {
 *     require(hasRole(MY_ROLE, msg.sender));
 *     ...
 * }
 * ```
 *
 * Roles can be granted and revoked dynamically via the {grantRole} and
 * {revokeRole} functions. Each role has an associated admin role, and only
 * accounts that have a role's admin role can call {grantRole} and {revokeRole}.
 *
 * By default, the admin role for all roles is `DEFAULT_ADMIN_ROLE`, which means
 * that only accounts with this role will be able to grant or revoke other
 * roles. More complex role relationships can be created by using
 * {_setRoleAdmin}.
 *
 * WARNING: The `DEFAULT_ADMIN_ROLE` is also its own admin: it has permission to
 * grant and revoke this role. Extra precautions should be taken to secure
 * accounts that have been granted it. We recommend using {AccessControlDefaultAdminRules}
 * to enforce additional security measures for this role.
 */
abstract contract AccessControlUpgradeable is Initializable, ContextUpgradeable, IAccessControlUpgradeable, ERC165Upgradeable {
    struct RoleData {
        mapping(address => bool) members;
        bytes32 adminRole;
    }

    mapping(bytes32 => RoleData) private _roles;

    bytes32 public constant DEFAULT_ADMIN_ROLE = 0x00;

    /**
     * @dev Modifier that checks that an account has a specific role. Reverts
     * with a standardized message including the required role.
     *
     * The format of the revert reason is given by the following regular expression:
     *
     *  /^AccessControl: account (0x[0-9a-f]{40}) is missing role (0x[0-9a-f]{64})$/
     *
     * _Available since v4.1._
     */
    modifier onlyRole(bytes32 role) {
        _checkRole(role);
        _;
    }

    function __AccessControl_init() internal onlyInitializing {
    }

    function __AccessControl_init_unchained() internal onlyInitializing {
    }
    /**
     * @dev See {IERC165-supportsInterface}.
     */
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IAccessControlUpgradeable).interfaceId || super.supportsInterface(interfaceId);
    }

    /**
     * @dev Returns `true` if `account` has been granted `role`.
     */
    function hasRole(bytes32 role, address account) public view virtual override returns (bool) {
        return _roles[role].members[account];
    }

    /**
     * @dev Revert with a standard message if `_msgSender()` is missing `role`.
     * Overriding this function changes the behavior of the {onlyRole} modifier.
     *
     * Format of the revert message is described in {_checkRole}.
     *
     * _Available since v4.6._
     */
    function _checkRole(bytes32 role) internal view virtual {
        _checkRole(role, _msgSender());
    }

    /**
     * @dev Revert with a standard message if `account` is missing `role`.
     *
     * The format of the revert reason is given by the following regular expression:
     *
     *  /^AccessControl: account (0x[0-9a-f]{40}) is missing role (0x[0-9a-f]{64})$/
     */
    function _checkRole(bytes32 role, address account) internal view virtual {
        if (!hasRole(role, account)) {
            revert(
                string(
                    abi.encodePacked(
                        "AccessControl: account ",
                        StringsUpgradeable.toHexString(account),
                        " is missing role ",
                        StringsUpgradeable.toHexString(uint256(role), 32)
                    )
                )
            );
        }
    }

    /**
     * @dev Returns the admin role that controls `role`. See {grantRole} and
     * {revokeRole}.
     *
     * To change a role's admin, use {_setRoleAdmin}.
     */
    function getRoleAdmin(bytes32 role) public view virtual override returns (bytes32) {
        return _roles[role].adminRole;
    }

    /**
     * @dev Grants `role` to `account`.
     *
     * If `account` had not been already granted `role`, emits a {RoleGranted}
     * event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     *
     * May emit a {RoleGranted} event.
     */
    function grantRole(bytes32 role, address account) public virtual override onlyRole(getRoleAdmin(role)) {
        _grantRole(role, account);
    }

    /**
     * @dev Revokes `role` from `account`.
     *
     * If `account` had been granted `role`, emits a {RoleRevoked} event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     *
     * May emit a {RoleRevoked} event.
     */
    function revokeRole(bytes32 role, address account) public virtual override onlyRole(getRoleAdmin(role)) {
        _revokeRole(role, account);
    }

    /**
     * @dev Revokes `role` from the calling account.
     *
     * Roles are often managed via {grantRole} and {revokeRole}: this function's
     * purpose is to provide a mechanism for accounts to lose their privileges
     * if they are compromised (such as when a trusted device is misplaced).
     *
     * If the calling account had been revoked `role`, emits a {RoleRevoked}
     * event.
     *
     * Requirements:
     *
     * - the caller must be `account`.
     *
     * May emit a {RoleRevoked} event.
     */
    function renounceRole(bytes32 role, address account) public virtual override {
        require(account == _msgSender(), "AccessControl: can only renounce roles for self");

        _revokeRole(role, account);
    }

    /**
     * @dev Grants `role` to `account`.
     *
     * If `account` had not been already granted `role`, emits a {RoleGranted}
     * event. Note that unlike {grantRole}, this function doesn't perform any
     * checks on the calling account.
     *
     * May emit a {RoleGranted} event.
     *
     * [WARNING]
     * ====
     * This function should only be called from the constructor when setting
     * up the initial roles for the system.
     *
     * Using this function in any other way is effectively circumventing the admin
     * system imposed by {AccessControl}.
     * ====
     *
     * NOTE: This function is deprecated in favor of {_grantRole}.
     */
    function _setupRole(bytes32 role, address account) internal virtual {
        _grantRole(role, account);
    }

    /**
     * @dev Sets `adminRole` as ``role``'s admin role.
     *
     * Emits a {RoleAdminChanged} event.
     */
    function _setRoleAdmin(bytes32 role, bytes32 adminRole) internal virtual {
        bytes32 previousAdminRole = getRoleAdmin(role);
        _roles[role].adminRole = adminRole;
        emit RoleAdminChanged(role, previousAdminRole, adminRole);
    }

    /**
     * @dev Grants `role` to `account`.
     *
     * Internal function without access restriction.
     *
     * May emit a {RoleGranted} event.
     */
    function _grantRole(bytes32 role, address account) internal virtual {
        if (!hasRole(role, account)) {
            _roles[role].members[account] = true;
            emit RoleGranted(role, account, _msgSender());
        }
    }

    /**
     * @dev Revokes `role` from `account`.
     *
     * Internal function without access restriction.
     *
     * May emit a {RoleRevoked} event.
     */
    function _revokeRole(bytes32 role, address account) internal virtual {
        if (hasRole(role, account)) {
            _roles[role].members[account] = false;
            emit RoleRevoked(role, account, _msgSender());
        }
    }

    /**
     * @dev This empty reserved space is put in place to allow future versions to add new
     * variables without shifting down storage in the inheritance chain.
     * See https://docs.openzeppelin.com/contracts/4.x/upgradeable#storage_gaps
     */
    uint256[49] private __gap;
}


// --- File: contracts/test/MockFacet.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import { ClaimableRewardsBase } from "../ClaimableRewardsBase.sol";

/**
 * @title MockFacet
 * @dev Simple test facet for validating Diamond pattern delegation
 */
contract MockFacet is ClaimableRewardsBase {
    // Custom error for testing revert forwarding
    error MockFacetError(string message);

    /**
     * @notice Test function that modifies storage via delegatecall
     * @dev When called via fallback, should modify main contract's storage
     * @param value The value to set in totalSupply_ (uses existing storage slot)
     */
    function setTestValue(uint256 value) external {
        totalSupply_ = value; // Modify main contract storage
    }

    /**
     * @notice Test view function to read storage
     * @dev Reads from main contract's storage when delegatecalled
     * @return The current test value (totalSupply_)
     */
    function getTestValue() external view returns (uint256) {
        return totalSupply_;
    }

    /**
     * @notice Test function that returns data
     * @dev Tests that return data is properly forwarded through fallback
     * @param a First number
     * @param b Second number
     * @return sum The sum of a and b
     */
    function calculateSum(uint256 a, uint256 b) external pure returns (uint256 sum) {
        return a + b;
    }

    /**
     * @notice Test function that reverts with custom error
     * @dev Tests that revert data is properly forwarded through fallback
     * @param shouldRevert If true, reverts with custom error
     */
    function maybeRevert(bool shouldRevert) external pure {
        if (shouldRevert) {
            revert MockFacetError("Test revert message");
        }
    }

    /**
     * @notice Test function that reverts with require
     * @dev Tests that require revert messages are forwarded
     * @param condition The condition to check
     */
    function requireCheck(bool condition) external pure {
        require(condition, "Require failed in facet");
    }

    /**
     * @notice Test function with multiple return values
     * @dev Tests complex return data forwarding
     * @param value Input value
     * @return doubled The value doubled
     * @return tripled The value tripled
     * @return message A string message
     */
    function multipleReturns(uint256 value) external pure returns (
        uint256 doubled,
        uint256 tripled,
        string memory message
    ) {
        return (value * 2, value * 3, "Success");
    }
}


// --- File: contracts/lib/EIP3009Definitions.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

/**
 * @title EIP3009Definitions
 * @dev Shared constants, errors, and events for EIP-3009 (Transfer with Authorization) functionality
 * @notice This contract only defines constants, errors, and events - no storage or functions
 * @custom:security-contact smart-contract-security@paxos.com
 */
abstract contract EIP3009Definitions {
    // keccak256("TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)")
    bytes32 public constant TRANSFER_WITH_AUTHORIZATION_TYPEHASH =
        0x7c7c6cdb67a18743f49ec6fa9b35f50d52ed05cbed4cc592e13b44501c1a2267;

    // keccak256("ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)")
    bytes32 public constant RECEIVE_WITH_AUTHORIZATION_TYPEHASH =
        0xd099cc98ef71107a616c4f0f941f04c322d8e254fe26b3c6668db87aae413de8;

    // keccak256("CancelAuthorization(address authorizer,bytes32 nonce)")
    bytes32 public constant CANCEL_AUTHORIZATION_TYPEHASH =
        0x158b0a9edf7a828aad02f63cd515c68ef2f50ba807396f6d12842833a1597429;

    error CallerMustBePayee();
    error AuthorizationInvalid();
    error AuthorizationExpired();
    error BlockedAccountAuthorizer();

    event AuthorizationUsed(address indexed authorizer, bytes32 indexed nonce);
    event AuthorizationCanceled(address indexed authorizer, bytes32 indexed nonce);
    event AuthorizationAlreadyUsed(address indexed authorizer, bytes32 indexed nonce);
}


// --- File: @openzeppelin/contracts-v5/access/AccessControl.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v5.4.0) (access/AccessControl.sol)

pragma solidity ^0.8.20;

import {IAccessControl} from "./IAccessControl.sol";
import {Context} from "../utils/Context.sol";
import {IERC165, ERC165} from "../utils/introspection/ERC165.sol";

/**
 * @dev Contract module that allows children to implement role-based access
 * control mechanisms. This is a lightweight version that doesn't allow enumerating role
 * members except through off-chain means by accessing the contract event logs. Some
 * applications may benefit from on-chain enumerability, for those cases see
 * {AccessControlEnumerable}.
 *
 * Roles are referred to by their `bytes32` identifier. These should be exposed
 * in the external API and be unique. The best way to achieve this is by
 * using `public constant` hash digests:
 *
 * ```solidity
 * bytes32 public constant MY_ROLE = keccak256("MY_ROLE");
 * ```
 *
 * Roles can be used to represent a set of permissions. To restrict access to a
 * function call, use {hasRole}:
 *
 * ```solidity
 * function foo() public {
 *     require(hasRole(MY_ROLE, msg.sender));
 *     ...
 * }
 * ```
 *
 * Roles can be granted and revoked dynamically via the {grantRole} and
 * {revokeRole} functions. Each role has an associated admin role, and only
 * accounts that have a role's admin role can call {grantRole} and {revokeRole}.
 *
 * By default, the admin role for all roles is `DEFAULT_ADMIN_ROLE`, which means
 * that only accounts with this role will be able to grant or revoke other
 * roles. More complex role relationships can be created by using
 * {_setRoleAdmin}.
 *
 * WARNING: The `DEFAULT_ADMIN_ROLE` is also its own admin: it has permission to
 * grant and revoke this role. Extra precautions should be taken to secure
 * accounts that have been granted it. We recommend using {AccessControlDefaultAdminRules}
 * to enforce additional security measures for this role.
 */
abstract contract AccessControl is Context, IAccessControl, ERC165 {
    struct RoleData {
        mapping(address account => bool) hasRole;
        bytes32 adminRole;
    }

    mapping(bytes32 role => RoleData) private _roles;

    bytes32 public constant DEFAULT_ADMIN_ROLE = 0x00;

    /**
     * @dev Modifier that checks that an account has a specific role. Reverts
     * with an {AccessControlUnauthorizedAccount} error including the required role.
     */
    modifier onlyRole(bytes32 role) {
        _checkRole(role);
        _;
    }

    /// @inheritdoc IERC165
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return interfaceId == type(IAccessControl).interfaceId || super.supportsInterface(interfaceId);
    }

    /**
     * @dev Returns `true` if `account` has been granted `role`.
     */
    function hasRole(bytes32 role, address account) public view virtual returns (bool) {
        return _roles[role].hasRole[account];
    }

    /**
     * @dev Reverts with an {AccessControlUnauthorizedAccount} error if `_msgSender()`
     * is missing `role`. Overriding this function changes the behavior of the {onlyRole} modifier.
     */
    function _checkRole(bytes32 role) internal view virtual {
        _checkRole(role, _msgSender());
    }

    /**
     * @dev Reverts with an {AccessControlUnauthorizedAccount} error if `account`
     * is missing `role`.
     */
    function _checkRole(bytes32 role, address account) internal view virtual {
        if (!hasRole(role, account)) {
            revert AccessControlUnauthorizedAccount(account, role);
        }
    }

    /**
     * @dev Returns the admin role that controls `role`. See {grantRole} and
     * {revokeRole}.
     *
     * To change a role's admin, use {_setRoleAdmin}.
     */
    function getRoleAdmin(bytes32 role) public view virtual returns (bytes32) {
        return _roles[role].adminRole;
    }

    /**
     * @dev Grants `role` to `account`.
     *
     * If `account` had not been already granted `role`, emits a {RoleGranted}
     * event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     *
     * May emit a {RoleGranted} event.
     */
    function grantRole(bytes32 role, address account) public virtual onlyRole(getRoleAdmin(role)) {
        _grantRole(role, account);
    }

    /**
     * @dev Revokes `role` from `account`.
     *
     * If `account` had been granted `role`, emits a {RoleRevoked} event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     *
     * May emit a {RoleRevoked} event.
     */
    function revokeRole(bytes32 role, address account) public virtual onlyRole(getRoleAdmin(role)) {
        _revokeRole(role, account);
    }

    /**
     * @dev Revokes `role` from the calling account.
     *
     * Roles are often managed via {grantRole} and {revokeRole}: this function's
     * purpose is to provide a mechanism for accounts to lose their privileges
     * if they are compromised (such as when a trusted device is misplaced).
     *
     * If the calling account had been revoked `role`, emits a {RoleRevoked}
     * event.
     *
     * Requirements:
     *
     * - the caller must be `callerConfirmation`.
     *
     * May emit a {RoleRevoked} event.
     */
    function renounceRole(bytes32 role, address callerConfirmation) public virtual {
        if (callerConfirmation != _msgSender()) {
            revert AccessControlBadConfirmation();
        }

        _revokeRole(role, callerConfirmation);
    }

    /**
     * @dev Sets `adminRole` as ``role``'s admin role.
     *
     * Emits a {RoleAdminChanged} event.
     */
    function _setRoleAdmin(bytes32 role, bytes32 adminRole) internal virtual {
        bytes32 previousAdminRole = getRoleAdmin(role);
        _roles[role].adminRole = adminRole;
        emit RoleAdminChanged(role, previousAdminRole, adminRole);
    }

    /**
     * @dev Attempts to grant `role` to `account` and returns a boolean indicating if `role` was granted.
     *
     * Internal function without access restriction.
     *
     * May emit a {RoleGranted} event.
     */
    function _grantRole(bytes32 role, address account) internal virtual returns (bool) {
        if (!hasRole(role, account)) {
            _roles[role].hasRole[account] = true;
            emit RoleGranted(role, account, _msgSender());
            return true;
        } else {
            return false;
        }
    }

    /**
     * @dev Attempts to revoke `role` from `account` and returns a boolean indicating if `role` was revoked.
     *
     * Internal function without access restriction.
     *
     * May emit a {RoleRevoked} event.
     */
    function _revokeRole(bytes32 role, address account) internal virtual returns (bool) {
        if (hasRole(role, account)) {
            _roles[role].hasRole[account] = false;
            emit RoleRevoked(role, account, _msgSender());
            return true;
        } else {
            return false;
        }
    }
}


// --- File: contracts/BaseStorage.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { SupplyControl } from "./SupplyControl.sol";

/**
 * @title BaseStorage
 * @notice The BaseStorage contract is a storage abstraction contract for the PaxosToken.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract BaseStorage {
    // Check if contract is initialized until version 1.
    bool internal initializedV1;

    // ERC20 Basic data to capture balances and total supply.
    mapping(address => uint256) internal balances;
    uint256 internal totalSupply_;

    // Storage to keep track of allowances.
    mapping(address => mapping(address => uint256)) internal allowed;

    // Owner of contract: Deprecated.
    address public ownerDeprecated;

    // Represents if the contact is paused or not.
    bool public paused;

    // Asset protection data: Deprecated.
    address public assetProtectionRoleDeprecated;

    // Mapping to keep track of frozen addresses.
    mapping(address => bool) internal frozen;

    // Supply controller of the contract.
    address public supplyControllerDeprecated;

    // Proposed owner of the contract: Deprecated.
    address public proposedOwnerDeprecated;

    // Delegated transfer data: Deprecated.
    address public betaDelegateWhitelisterDeprecated;
    mapping(address => bool) internal betaDelegateWhitelistDeprecated;
    mapping(address => uint256) internal nextSeqsDeprecated;
    // Hash of the EIP712 Domain Separator data: Deprecated.
    // solhint-disable-next-line var-name-mixedcase
    bytes32 public EIP712_DOMAIN_HASH_DEPRECATED;

    // Address of the supply control contract
    SupplyControl public supplyControl;

    // Storage gap: https://docs.openzeppelin.com/upgrades-plugins/1.x/writing-upgradeable#storage-gaps
    uint256[24] __gap_BaseStorage;
}


// --- File: @openzeppelin/contracts/utils/math/SafeMath.sol ---
// SPDX-License-Identifier: MIT
// OpenZeppelin Contracts (last updated v4.9.0) (utils/math/SafeMath.sol)

pragma solidity ^0.8.0;

// CAUTION
// This version of SafeMath should only be used with Solidity 0.8 or later,
// because it relies on the compiler's built in overflow checks.

/**
 * @dev Wrappers over Solidity's arithmetic operations.
 *
 * NOTE: `SafeMath` is generally not needed starting with Solidity 0.8, since the compiler
 * now has built in overflow checking.
 */
library SafeMath {
    /**
     * @dev Returns the addition of two unsigned integers, with an overflow flag.
     *
     * _Available since v3.4._
     */
    function tryAdd(uint256 a, uint256 b) internal pure returns (bool, uint256) {
        unchecked {
            uint256 c = a + b;
            if (c < a) return (false, 0);
            return (true, c);
        }
    }

    /**
     * @dev Returns the subtraction of two unsigned integers, with an overflow flag.
     *
     * _Available since v3.4._
     */
    function trySub(uint256 a, uint256 b) internal pure returns (bool, uint256) {
        unchecked {
            if (b > a) return (false, 0);
            return (true, a - b);
        }
    }

    /**
     * @dev Returns the multiplication of two unsigned integers, with an overflow flag.
     *
     * _Available since v3.4._
     */
    function tryMul(uint256 a, uint256 b) internal pure returns (bool, uint256) {
        unchecked {
            // Gas optimization: this is cheaper than requiring 'a' not being zero, but the
            // benefit is lost if 'b' is also tested.
            // See: https://github.com/OpenZeppelin/openzeppelin-contracts/pull/522
            if (a == 0) return (true, 0);
            uint256 c = a * b;
            if (c / a != b) return (false, 0);
            return (true, c);
        }
    }

    /**
     * @dev Returns the division of two unsigned integers, with a division by zero flag.
     *
     * _Available since v3.4._
     */
    function tryDiv(uint256 a, uint256 b) internal pure returns (bool, uint256) {
        unchecked {
            if (b == 0) return (false, 0);
            return (true, a / b);
        }
    }

    /**
     * @dev Returns the remainder of dividing two unsigned integers, with a division by zero flag.
     *
     * _Available since v3.4._
     */
    function tryMod(uint256 a, uint256 b) internal pure returns (bool, uint256) {
        unchecked {
            if (b == 0) return (false, 0);
            return (true, a % b);
        }
    }

    /**
     * @dev Returns the addition of two unsigned integers, reverting on
     * overflow.
     *
     * Counterpart to Solidity's `+` operator.
     *
     * Requirements:
     *
     * - Addition cannot overflow.
     */
    function add(uint256 a, uint256 b) internal pure returns (uint256) {
        return a + b;
    }

    /**
     * @dev Returns the subtraction of two unsigned integers, reverting on
     * overflow (when the result is negative).
     *
     * Counterpart to Solidity's `-` operator.
     *
     * Requirements:
     *
     * - Subtraction cannot overflow.
     */
    function sub(uint256 a, uint256 b) internal pure returns (uint256) {
        return a - b;
    }

    /**
     * @dev Returns the multiplication of two unsigned integers, reverting on
     * overflow.
     *
     * Counterpart to Solidity's `*` operator.
     *
     * Requirements:
     *
     * - Multiplication cannot overflow.
     */
    function mul(uint256 a, uint256 b) internal pure returns (uint256) {
        return a * b;
    }

    /**
     * @dev Returns the integer division of two unsigned integers, reverting on
     * division by zero. The result is rounded towards zero.
     *
     * Counterpart to Solidity's `/` operator.
     *
     * Requirements:
     *
     * - The divisor cannot be zero.
     */
    function div(uint256 a, uint256 b) internal pure returns (uint256) {
        return a / b;
    }

    /**
     * @dev Returns the remainder of dividing two unsigned integers. (unsigned integer modulo),
     * reverting when dividing by zero.
     *
     * Counterpart to Solidity's `%` operator. This function uses a `revert`
     * opcode (which leaves remaining gas untouched) while Solidity uses an
     * invalid opcode to revert (consuming all remaining gas).
     *
     * Requirements:
     *
     * - The divisor cannot be zero.
     */
    function mod(uint256 a, uint256 b) internal pure returns (uint256) {
        return a % b;
    }

    /**
     * @dev Returns the subtraction of two unsigned integers, reverting with custom message on
     * overflow (when the result is negative).
     *
     * CAUTION: This function is deprecated because it requires allocating memory for the error
     * message unnecessarily. For custom revert reasons use {trySub}.
     *
     * Counterpart to Solidity's `-` operator.
     *
     * Requirements:
     *
     * - Subtraction cannot overflow.
     */
    function sub(uint256 a, uint256 b, string memory errorMessage) internal pure returns (uint256) {
        unchecked {
            require(b <= a, errorMessage);
            return a - b;
        }
    }

    /**
     * @dev Returns the integer division of two unsigned integers, reverting with custom message on
     * division by zero. The result is rounded towards zero.
     *
     * Counterpart to Solidity's `/` operator. Note: this function uses a
     * `revert` opcode (which leaves remaining gas untouched) while Solidity
     * uses an invalid opcode to revert (consuming all remaining gas).
     *
     * Requirements:
     *
     * - The divisor cannot be zero.
     */
    function div(uint256 a, uint256 b, string memory errorMessage) internal pure returns (uint256) {
        unchecked {
            require(b > 0, errorMessage);
            return a / b;
        }
    }

    /**
     * @dev Returns the remainder of dividing two unsigned integers. (unsigned integer modulo),
     * reverting with custom message when dividing by zero.
     *
     * CAUTION: This function is deprecated because it requires allocating memory for the error
     * message unnecessarily. For custom revert reasons use {tryMod}.
     *
     * Counterpart to Solidity's `%` operator. This function uses a `revert`
     * opcode (which leaves remaining gas untouched) while Solidity uses an
     * invalid opcode to revert (consuming all remaining gas).
     *
     * Requirements:
     *
     * - The divisor cannot be zero.
     */
    function mod(uint256 a, uint256 b, string memory errorMessage) internal pure returns (uint256) {
        unchecked {
            require(b > 0, errorMessage);
            return a % b;
        }
    }
}


// --- File: contracts/test/MockERC1271Wallet.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import { IERC1271 } from "@openzeppelin/contracts/interfaces/IERC1271.sol";
import { ECDSA } from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

/**
 * @title MockERC1271Wallet
 * @dev A mock smart contract wallet implementing EIP-1271 for testing purposes
 * @notice This contract simulates a smart contract wallet that can validate signatures
 * on behalf of itself, allowing testing of EIP-1271 signature verification.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract MockERC1271Wallet is IERC1271 {
    using ECDSA for bytes32;

    // EIP-1271 magic value to return on successful signature validation
    bytes4 private constant MAGICVALUE = 0x1626ba7e;

    // The owner of this wallet who can sign on behalf of the contract
    address public owner;

    // Mapping to track which signatures should be considered valid
    mapping(bytes32 => bool) public validSignatures;

    /**
     * @dev Constructor sets the owner of the wallet
     * @param _owner The address that can sign on behalf of this contract
     */
    constructor(address _owner) {
        owner = _owner;
    }

    /**
     * @notice EIP-1271 signature validation function
     * @dev Validates signatures by checking if they were signed by the owner
     * or if the signature hash has been pre-approved
     * @param hash The hash of the data that was signed
     * @param signature The signature bytes to validate
     * @return magicValue The EIP-1271 magic value if valid, otherwise 0xffffffff
     */
    function isValidSignature(
        bytes32 hash,
        bytes memory signature
    ) external view override returns (bytes4 magicValue) {
        // Check if this specific signature has been pre-approved
        if (validSignatures[keccak256(abi.encodePacked(hash, signature))]) {
            return MAGICVALUE;
        }

        // Try to recover the signer from the signature
        // Use tryRecover to handle malformed signatures gracefully
        (address recovered, ECDSA.RecoverError error) = hash.tryRecover(signature);

        // If recovery failed or signer doesn't match owner, signature is invalid
        if (error != ECDSA.RecoverError.NoError || recovered != owner) {
            return 0xffffffff;
        }

        // Valid signature
        return MAGICVALUE;
    }

    /**
     * @notice Pre-approve a signature for testing edge cases
     * @dev Allows testing scenarios where a signature is valid even if ECDSA recovery fails
     * @param hash The hash of the data
     * @param signature The signature to approve
     */
    function approveSignature(bytes32 hash, bytes memory signature) external {
        require(msg.sender == owner, "Only owner can approve signatures");
        validSignatures[keccak256(abi.encodePacked(hash, signature))] = true;
    }

    /**
     * @notice Revoke a pre-approved signature
     * @param hash The hash of the data
     * @param signature The signature to revoke
     */
    function revokeSignature(bytes32 hash, bytes memory signature) external {
        require(msg.sender == owner, "Only owner can revoke signatures");
        validSignatures[keccak256(abi.encodePacked(hash, signature))] = false;
    }

    /**
     * @notice Change the owner of the wallet
     * @dev Useful for testing owner changes
     * @param newOwner The new owner address
     */
    function changeOwner(address newOwner) external {
        require(msg.sender == owner, "Only owner can change owner");
        owner = newOwner;
    }

    /**
     * @notice Receive function to accept native ETH transfers
     */
    receive() external payable {}
}


// --- File: contracts/zeppelin/AdminUpgradeabilityProxy.sol ---
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import './UpgradeabilityProxy.sol';

/**
 * @title AdminUpgradeabilityProxy
 * @dev This contract combines an upgradeability proxy with an authorization
 * mechanism for administrative tasks.
 * All external functions in this contract must be guarded by the
 * `ifAdmin` modifier. See ethereum/solidity#3864 for a Solidity
 * feature proposal that would enable this to be done automatically.
 * @custom:security-contact smart-contract-security@paxos.com
 */
contract AdminUpgradeabilityProxy is UpgradeabilityProxy {
    /**
     * @dev Emitted when the administration has been transferred.
     * @param previousAdmin Address of the previous admin.
     * @param newAdmin Address of the new admin.
     */
    event AdminChanged(address previousAdmin, address newAdmin);

    /**
     * @dev Storage slot with the admin of the contract.
     * This is the keccak-256 hash of "org.zeppelinos.proxy.admin", and is
     * validated in the constructor.
     */
    bytes32 private constant ADMIN_SLOT = 0x10d6a54a4754c8869d6886b5f5d7fbfa5b4522237ea5c60d11bc4e7a1ff9390b;

    /**
     * @dev Modifier to check whether the `msg.sender` is the admin.
     * If check is false, revert.
     */
    modifier ifAdmin() {
        require(msg.sender == _admin(), "Caller is not the contract admin.");
        _;
    }

    /**
     * Contract constructor.
     * It sets the `msg.sender` as the proxy administrator.
     * @param _implementation address of the initial implementation.
     */
    constructor(address _implementation) UpgradeabilityProxy(_implementation) {
        assert(ADMIN_SLOT == keccak256("org.zeppelinos.proxy.admin"));

        _setAdmin(msg.sender);
    }

    /**
     * @return value The address of the proxy admin.
     */
    function admin() external view ifAdmin returns (address value) {
        value = _admin();
        return value;
    }

    /**
     * @return The address of the implementation.
     */
    function implementation() external view ifAdmin returns (address) {
        return _implementation();
    }

    /**
     * @dev Changes the admin of the proxy.
     * Only the current admin can call this function.
     * @param newAdmin Address to transfer proxy administration to.
     */
    function changeAdmin(address newAdmin) external ifAdmin {
        require(newAdmin != address(0), "Cannot change the admin of a proxy to the zero address");
        emit AdminChanged(_admin(), newAdmin);
        _setAdmin(newAdmin);
    }

    /**
     * @dev Upgrade the backing implementation of the proxy.
     * Only the admin can call this function.
     * @param newImplementation Address of the new implementation.
     */
    function upgradeTo(address newImplementation) external ifAdmin {
        _upgradeTo(newImplementation);
    }

    /**
     * @dev Upgrade the backing implementation of the proxy and call a function
     * on the new implementation.
     * This is useful to initialize the proxied contract.
     * @param newImplementation Address of the new implementation.
     * @param data Data to send as msg.data in the low level call.
     * It should include the signature and the parameters of the function to be
     * called, as described in
     * https://solidity.readthedocs.io/en/develop/abi-spec.html#function-selector-and-argument-encoding.
     */
    function upgradeToAndCall(address newImplementation, bytes memory data) payable external ifAdmin{
        _upgradeTo(newImplementation);
        (bool success,) = address(this).call{value: msg.value}(data);
        require(success, "upgrade failed");
    }

    /**
     * @return adm The admin slot.
     */
    function _admin() internal view returns (address adm) {
        bytes32 slot = ADMIN_SLOT;
        assembly {
            adm := sload(slot)
        }
    }

    /**
     * @dev Sets the address of the proxy admin.
     * @param newAdmin Address of the new proxy admin.
     */
    function _setAdmin(address newAdmin) internal {
        bytes32 slot = ADMIN_SLOT;

        assembly {
            sstore(slot, newAdmin)
        }
    }

    /**
     * @dev Only fall back when the sender is not the admin.
     */
    function _willFallback() internal override {
        require(msg.sender != _admin(), "Cannot call fallback function from the proxy admin");
        super._willFallback();
    }
}
