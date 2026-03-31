// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

library LibAppStorage {
    bytes32 internal constant APP_STORAGE_POSITION =
        keccak256("blockheadercohort7diamond.app.storage");

    struct Layout {
        uint256 count;
    }

    function layout() internal pure returns (Layout storage l) {
        bytes32 position = APP_STORAGE_POSITION;
        assembly {
            l.slot := position
        }
    }
}
