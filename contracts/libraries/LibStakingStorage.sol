// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

interface IStakingERC20 {
    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool);

    function transfer(address to, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

    function approve(address spender, uint256 amount) external returns (bool);
}

interface IRewardToken {
    function mint(address to, uint256 amount) external returns (bool);

    function balanceOf(address account) external view returns (uint256);

    function approve(address spender, uint256 amount) external returns (bool);
}

interface IRecieptToken {
    function mint(address to, uint256 amount) external returns (bool);

    function burn(address from, uint256 amount) external;

    function balanceOf(address account) external view returns (uint256);
}

library LibStakingStorage {
    bytes32 internal constant STAKING_STORAGE_POSITION =
        keccak256("blockheadercohort7diamond.staking.storage");

    struct Stake {
        uint256 amount;
        uint256 startTime;
        uint256 unlockTime;
        uint256 rewardRate;
        uint256 lastUpdateTime;
        uint256 rewardAccrued;
        bool active;
    }

    struct Layout {
        IStakingERC20 stakeToken;
        IRewardToken rewardToken;
        IRecieptToken recieptToken;
        uint256 poolCount;
        mapping(uint256 poolId => uint256) poolTotalStaked;
        mapping(uint256 poolId => uint256 rate) poolsRewardRate;
        mapping(uint256 poolId => uint256 lockDuration) poolsLockDuration;
        mapping(uint256 poolId => mapping(address user => mapping(uint256 stakeId => Stake))) userStakes;
        mapping(uint256 poolId => mapping(address user => uint256 count)) stakeCount;
        bool locked;
        bool initialized;
    }

    function layout() internal pure returns (Layout storage l) {
        bytes32 position = STAKING_STORAGE_POSITION;
        assembly {
            l.slot := position
        }
    }

    function createPool(
        Layout storage l,
        uint256 lockDuration,
        uint256 rewardRate
    ) internal {
        l.poolsRewardRate[l.poolCount] = rewardRate;
        l.poolsLockDuration[l.poolCount] = lockDuration;
        l.poolCount++;
    }
}
