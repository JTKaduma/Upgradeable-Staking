// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "../libraries/LibAppDiamond.sol";

contract IncreaseCount {
    function increaseCount(uint256 value) external {
        LibAppStorage.Layout storage layout = LibAppStorage.layout();
        layout.count += value;
    }

    function getCount() external view returns (uint256) {
        LibAppStorage.Layout storage layout = LibAppStorage.layout();
        return layout.count;
    }
}
