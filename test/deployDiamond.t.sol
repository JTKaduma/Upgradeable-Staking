// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.28;

import "../contracts/Diamond.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/IncreaseCount.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/StakingContract.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/libraries/LibDiamond.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "forge-std/Test.sol";

contract MockStakeToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external returns (bool) {
        balanceOf[to] += amount;
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "insufficient balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(balanceOf[from] >= amount, "insufficient balance");
        require(allowance[from][msg.sender] >= amount, "insufficient allowance");
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract MockRewardToken {
    mapping(address => uint256) public balanceOf;

    function mint(address to, uint256 amount) external returns (bool) {
        balanceOf[to] += amount;
        return true;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }
}

contract MockRecieptToken {
    mapping(address => uint256) public balanceOf;

    function mint(address to, uint256 amount) external returns (bool) {
        balanceOf[to] += amount;
        return true;
    }

    function burn(address from, uint256 amount) external {
        require(balanceOf[from] >= amount, "insufficient balance");
        balanceOf[from] -= amount;
    }
}

contract DiamondDeployer is Test, IDiamondCut {
    address internal constant USER = address(0xBEEF);

    Diamond internal diamond;
    DiamondCutFacet internal dCutFacet;
    DiamondLoupeFacet internal dLoupe;
    OwnershipFacet internal ownerF;
    IncreaseCount internal incCount;
    StakingContract internal stakingFacet;
    DiamondInit internal diamondInit;

    MockStakeToken internal stakeTokenContract;
    MockRewardToken internal rewardTokenContract;
    MockRecieptToken internal recieptTokenContract;

    function setUp() public {
        dCutFacet = new DiamondCutFacet();
        diamond = new Diamond(address(this), address(dCutFacet));
        dLoupe = new DiamondLoupeFacet();
        ownerF = new OwnershipFacet();
        stakingFacet = new StakingContract();
        diamondInit = new DiamondInit();

        stakeTokenContract = new MockStakeToken();
        rewardTokenContract = new MockRewardToken();
        recieptTokenContract = new MockRecieptToken();

        stakeTokenContract.mint(USER, 1_000 ether);

        FacetCut[] memory cut = new FacetCut[](3);
        cut[0] = FacetCut({
            facetAddress: address(dLoupe),
            action: FacetCutAction.Add,
            functionSelectors: generateSelectors("DiamondLoupeFacet")
        });
        cut[1] = FacetCut({
            facetAddress: address(ownerF),
            action: FacetCutAction.Add,
            functionSelectors: generateSelectors("OwnershipFacet")
        });
        cut[2] = FacetCut({
            facetAddress: address(stakingFacet),
            action: FacetCutAction.Add,
            functionSelectors: generateSelectors("StakingContract")
        });

        IDiamondCut(address(diamond))
            .diamondCut(
                cut,
                address(diamondInit),
                abi.encodeWithSelector(
                    DiamondInit.init.selector,
                    address(stakeTokenContract),
                    address(rewardTokenContract),
                    address(recieptTokenContract)
                )
            );

        DiamondLoupeFacet(address(diamond)).facetAddresses();
    }

    function testIncreaseCountFacetCanBeAdded() public {
        incCount = new IncreaseCount();

        FacetCut[] memory cut = new FacetCut[](1);
        cut[0] = FacetCut({
            facetAddress: address(incCount),
            action: FacetCutAction.Add,
            functionSelectors: generateSelectors("IncreaseCount")
        });

        IDiamondCut(address(diamond)).diamondCut(cut, address(0), "");

        IncreaseCount(address(diamond)).increaseCount(5);

        uint256 count = IncreaseCount(address(diamond)).getCount();
        assertEq(count, 5);
    }

    function testStakingFacetIsIntegrated() public view {
        DiamondLoupeFacet loupe = DiamondLoupeFacet(address(diamond));
        StakingContract staking = StakingContract(address(diamond));

        assertEq(loupe.facetAddress(StakingContract.stake.selector), address(stakingFacet));
        assertEq(staking.stakeToken(), address(stakeTokenContract));
        assertEq(staking.rewardToken(), address(rewardTokenContract));
        assertEq(staking.recieptToken(), address(recieptTokenContract));
        assertEq(staking.poolCount(), 4);
    }

    function testStakeUpdatesDiamondStorage() public {
        StakingContract staking = StakingContract(address(diamond));

        vm.startPrank(USER);
        stakeTokenContract.approve(address(diamond), 100 ether);
        staking.stake(0, 100 ether);
        vm.stopPrank();

        assertEq(stakeTokenContract.balanceOf(address(diamond)), 100 ether);
        assertEq(recieptTokenContract.balanceOf(USER), 100 ether);
        assertEq(staking.poolTotalStaked(0), 100 ether);
        assertEq(staking.stakeCount(0, USER), 1);

        (
            uint256 amount,
            uint256 startTime,
            uint256 unlockTime,
            uint256 rewardRate,
            uint256 lastUpdateTime,
            uint256 rewardAccrued,
            bool active
        ) = staking.userStakes(0, USER, 0);

        assertEq(amount, 100 ether);
        assertEq(startTime, block.timestamp);
        assertEq(unlockTime, block.timestamp + 300);
        assertEq(rewardRate, 3170979198);
        assertEq(lastUpdateTime, block.timestamp);
        assertEq(rewardAccrued, 0);
        assertTrue(active);
    }

    function testClaimRewardsAndWithdraw() public {
        StakingContract staking = StakingContract(address(diamond));

        vm.startPrank(USER);
        stakeTokenContract.approve(address(diamond), 100 ether);
        staking.stake(0, 100 ether);
        vm.warp(block.timestamp + 10);

        uint256 claimable = staking.getPendingReward(0, 0);
        assertGt(claimable, 0);

        staking.claimRewards(0, 0);
        assertEq(rewardTokenContract.balanceOf(USER), claimable);

        vm.warp(block.timestamp + 290);
        uint256 withdrawReward = staking.getPendingReward(0, 0);
        staking.withdraw(0, 0);
        vm.stopPrank();

        assertEq(stakeTokenContract.balanceOf(USER), 1_000 ether);
        assertEq(recieptTokenContract.balanceOf(USER), 0);
        assertEq(staking.poolTotalStaked(0), 0);
        assertEq(rewardTokenContract.balanceOf(USER), claimable + withdrawReward);

        (uint256 amount,,,, uint256 lastUpdateTime, uint256 rewardAccrued, bool active) = staking.userStakes(0, USER, 0);
        assertEq(amount, 0);
        assertEq(lastUpdateTime, block.timestamp);
        assertEq(rewardAccrued, 0);
        assertFalse(active);
    }

    function testEmergencyWithdrawAppliesPenalty() public {
        StakingContract staking = StakingContract(address(diamond));

        vm.startPrank(USER);
        stakeTokenContract.approve(address(diamond), 100 ether);
        staking.stake(0, 100 ether);
        staking.emergencyWithdraw(0, 0);
        vm.stopPrank();

        assertEq(stakeTokenContract.balanceOf(USER), 990 ether);
        assertEq(stakeTokenContract.balanceOf(address(this)), 10 ether);
        assertEq(stakeTokenContract.balanceOf(address(diamond)), 0);
        assertEq(recieptTokenContract.balanceOf(USER), 0);
        assertEq(staking.poolTotalStaked(0), 0);
    }

    function testOwnerChecksInvalidPoolsAndReinitialization() public {
        StakingContract staking = StakingContract(address(diamond));

        vm.prank(USER);
        vm.expectRevert(LibDiamond.NotDiamondOwner.selector);
        staking.updateRewardRate(0, 123);

        vm.expectRevert(bytes("Invalid pool id"));
        staking.getPendingReward(99, 0);

        FacetCut[] memory emptyCut = new FacetCut[](0);
        vm.expectRevert(bytes("Staking already initialized"));
        IDiamondCut(address(diamond))
            .diamondCut(
                emptyCut,
                address(diamondInit),
                abi.encodeWithSelector(
                    DiamondInit.init.selector,
                    address(stakeTokenContract),
                    address(rewardTokenContract),
                    address(recieptTokenContract)
                )
            );
    }

    function generateSelectors(string memory _facetName) internal returns (bytes4[] memory selectors) {
        string[] memory cmd = new string[](3);
        cmd[0] = "node";
        cmd[1] = "scripts/genSelectors.js";
        cmd[2] = _facetName;
        bytes memory res = vm.ffi(cmd);
        selectors = abi.decode(res, (bytes4[]));
    }

    function diamondCut(FacetCut[] calldata, address, bytes calldata) external pure override {}
}
