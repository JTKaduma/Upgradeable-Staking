// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {LibDiamond} from "../libraries/LibDiamond.sol";
import {IRecieptToken, IRewardToken, IStakingERC20, LibStakingStorage} from "../libraries/LibStakingStorage.sol";

contract StakingContract {
    using LibStakingStorage for LibStakingStorage.Layout;

    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);
    event EmergencyWithdraw(address indexed user, uint256 amount);

    modifier onlyOwner() {
        LibDiamond.enforceIsContractOwner();
        _;
    }

    modifier nonReentrant() {
        LibStakingStorage.Layout storage l = LibStakingStorage.layout();
        require(!l.locked, "Reentrancy blocked");
        l.locked = true;
        _;
        l.locked = false;
    }

    modifier poolExists(uint256 poolId) {
        require(
            poolId < LibStakingStorage.layout().poolCount,
            "Invalid pool id"
        );
        _;
    }

    function stakeToken() external view returns (address) {
        return address(LibStakingStorage.layout().stakeToken);
    }

    function rewardToken() external view returns (address) {
        return address(LibStakingStorage.layout().rewardToken);
    }

    function recieptToken() external view returns (address) {
        return address(LibStakingStorage.layout().recieptToken);
    }

    function poolCount() external view returns (uint256) {
        return LibStakingStorage.layout().poolCount;
    }

    function poolTotalStaked(uint256 poolId) external view returns (uint256) {
        return LibStakingStorage.layout().poolTotalStaked[poolId];
    }

    function poolsRewardRate(uint256 poolId) external view returns (uint256) {
        return LibStakingStorage.layout().poolsRewardRate[poolId];
    }

    function poolsLockDuration(uint256 poolId) external view returns (uint256) {
        return LibStakingStorage.layout().poolsLockDuration[poolId];
    }

    function stakeCount(
        uint256 poolId,
        address user
    ) external view returns (uint256) {
        return LibStakingStorage.layout().stakeCount[poolId][user];
    }

    function userStakes(
        uint256 poolId,
        address user,
        uint256 stakeId
    )
        external
        view
        returns (
            uint256 amount,
            uint256 startTime,
            uint256 unlockTime,
            uint256 rewardRate,
            uint256 lastUpdateTime,
            uint256 rewardAccrued,
            bool active
        )
    {
        LibStakingStorage.Stake storage userStake = LibStakingStorage
            .layout()
            .userStakes[poolId][user][stakeId];

        return (
            userStake.amount,
            userStake.startTime,
            userStake.unlockTime,
            userStake.rewardRate,
            userStake.lastUpdateTime,
            userStake.rewardAccrued,
            userStake.active
        );
    }

    // this is a helper function that looks at how long a user has been staking and how much they staked,
    // then returns how many rewards they've earned since the last time the rewards were updated
    function calculateReward(
        uint256 poolId,
        address user,
        uint256 stakeId
    ) internal view returns (uint256) {
        LibStakingStorage.Stake storage userStake = LibStakingStorage
            .layout()
            .userStakes[poolId][user][stakeId];

        if (userStake.amount == 0) return 0;
        uint256 timeElapsed = block.timestamp - userStake.lastUpdateTime;

        uint256 rewards = (userStake.amount *
            userStake.rewardRate *
            timeElapsed) / 1e18;
        return rewards;
    }

    // this view function returns user staked balance
    function getPoolTotalStaked(
        uint256 poolId
    ) external view returns (uint256) {
        return LibStakingStorage.layout().poolTotalStaked[poolId];
    }

    function getPendingReward(
        uint256 poolId,
        uint256 stakeId
    ) external view poolExists(poolId) returns (uint256) {
        LibStakingStorage.Stake storage userStake = LibStakingStorage
            .layout()
            .userStakes[poolId][msg.sender][stakeId];
        return
            userStake.rewardAccrued +
            calculateReward(poolId, msg.sender, stakeId);
    }

    function stake(
        uint256 poolId,
        uint256 _amount
    ) external poolExists(poolId) nonReentrant {
        LibStakingStorage.Layout storage l = LibStakingStorage.layout();
        require(_amount > 0, "Must Stake Token greater than Zero");

        uint256 stakeId = l.stakeCount[poolId][msg.sender];
        uint256 balanceBefore = l.stakeToken.balanceOf(address(this));
        bool success = l.stakeToken.transferFrom(
            msg.sender,
            address(this),
            _amount
        );
        require(success, "Transfer Failed");
        uint256 actualReceived = l.stakeToken.balanceOf(address(this)) -
            balanceBefore;
        require(actualReceived > 0, "No tokens received");

        l.userStakes[poolId][msg.sender][stakeId] = LibStakingStorage.Stake({
            amount: actualReceived,
            startTime: block.timestamp,
            unlockTime: block.timestamp + l.poolsLockDuration[poolId],
            rewardRate: l.poolsRewardRate[poolId],
            lastUpdateTime: block.timestamp,
            rewardAccrued: 0,
            active: true
        });

        l.poolTotalStaked[poolId] += actualReceived;
        bool receiptMinted = l.recieptToken.mint(msg.sender, actualReceived);
        require(receiptMinted, "Receipt mint failed");
        l.stakeCount[poolId][msg.sender]++;

        emit Staked(msg.sender, actualReceived);
    }

    function withdraw(
        uint256 poolId,
        uint256 stakeId
    ) external poolExists(poolId) nonReentrant {
        LibStakingStorage.Layout storage l = LibStakingStorage.layout();
        LibStakingStorage.Stake storage stakeStruct = l.userStakes[poolId][
            msg.sender
        ][stakeId];
        require(stakeStruct.active, "pool not active");
        require(block.timestamp >= stakeStruct.unlockTime, "Pool still locked");

        uint256 totalReward = stakeStruct.rewardAccrued +
            calculateReward(poolId, msg.sender, stakeId);
        uint256 stakedAmount = stakeStruct.amount;

        stakeStruct.active = false;
        stakeStruct.amount = 0;
        stakeStruct.rewardAccrued = 0;
        stakeStruct.lastUpdateTime = block.timestamp;
        l.poolTotalStaked[poolId] -= stakedAmount;

        l.recieptToken.burn(msg.sender, stakedAmount);

        bool success = l.stakeToken.transfer(msg.sender, stakedAmount);
        require(success, "Transfer failed");

        if (totalReward > 0) {
            bool success2 = l.rewardToken.mint(msg.sender, totalReward);
            require(success2, "Transfer failed");
        }

        emit Withdrawn(msg.sender, stakedAmount);
    }

    function claimRewards(
        uint256 poolId,
        uint256 stakeId
    ) external poolExists(poolId) nonReentrant {
        LibStakingStorage.Layout storage l = LibStakingStorage.layout();
        LibStakingStorage.Stake storage stakeStruct = l.userStakes[poolId][
            msg.sender
        ][stakeId];
        require(stakeStruct.active, "pool not active");

        uint256 rewards = stakeStruct.rewardAccrued +
            calculateReward(poolId, msg.sender, stakeId);
        require(rewards > 0, "Insufficient reward");

        stakeStruct.rewardAccrued = 0;
        stakeStruct.lastUpdateTime = block.timestamp;

        bool success = l.rewardToken.mint(msg.sender, rewards);
        require(success, "Transfer failed");

        emit RewardsClaimed(msg.sender, rewards);
    }

    function emergencyWithdraw(
        uint256 poolId,
        uint256 stakeId
    ) external poolExists(poolId) nonReentrant {
        LibStakingStorage.Layout storage l = LibStakingStorage.layout();
        LibStakingStorage.Stake storage userStruct = l.userStakes[poolId][
            msg.sender
        ][stakeId];
        uint256 amount = userStruct.amount;

        require(userStruct.active, "pool not active");
        require(amount > 0, "must be greater than zero");

        uint256 penalty = (amount * 10) / 100;
        uint256 amountAfterPenalty = amount - penalty;

        userStruct.active = false;
        userStruct.amount = 0;
        userStruct.rewardAccrued = 0;
        userStruct.lastUpdateTime = block.timestamp;
        l.poolTotalStaked[poolId] -= amount;

        l.recieptToken.burn(msg.sender, amount);

        bool success1 = l.stakeToken.transfer(msg.sender, amountAfterPenalty);
        require(success1, "Transfer failed");

        bool success2 = l.stakeToken.transfer(
            LibDiamond.contractOwner(),
            penalty
        );
        require(success2, "Transfer failed");

        emit EmergencyWithdraw(msg.sender, amount);
    }

    // Real Defi Protocol don't set rewards rate forever at deployment.
    // Market condition changes. Token prices change.
    // This function gives the owner the ability to increase reward to attract more stakers,
    // and also to decrease reward to protcect the reward token supply
    function updateRewardRate(
        uint256 poolId,
        uint256 newRate
    ) external onlyOwner poolExists(poolId) {
        LibStakingStorage.layout().poolsRewardRate[poolId] = newRate;
    }
}
