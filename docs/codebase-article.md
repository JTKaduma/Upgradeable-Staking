# A Simple Guide to This Diamond Codebase

This repository is a small example of the Diamond Standard, also called EIP-2535. It uses both Foundry and Hardhat, and it shows how one smart contract can be split into many smaller contracts called facets.

If that sounds abstract, here is the short version:

- Users interact with one main contract: the Diamond.
- The Diamond does not hold all the logic itself.
- Instead, it forwards function calls to facet contracts.
- New facets can be added later without redeploying the whole system.

This article explains how that works in this codebase using simple language, short code snippets, and examples.

## 1. What Problem Does a Diamond Solve?

In a normal Solidity project, one contract may contain all the functions.

Example:

```solidity
contract App {
    function buy() external {}
    function sell() external {}
    function withdraw() external {}
}
```

That is fine for small projects. But larger systems often run into problems:

- The contract gets too big.
- Upgrades become harder to manage.
- Related features become mixed together.

The Diamond pattern solves this by splitting logic into smaller pieces.

Instead of one large contract, you get:

- one main contract (`Diamond.sol`)
- several feature contracts called facets
- one shared storage system

So the shape becomes more like this:

```text
User
  |
  v
Diamond
  |----> DiamondCutFacet
  |----> DiamondLoupeFacet
  |----> OwnershipFacet
  |----> IncreaseCount
```

The user still talks to one address, but the logic can come from many contracts.

## 2. The Main Contract: `Diamond.sol`

The main contract in this repo is [Diamond.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/Diamond.sol).

Its job is simple:

- store the owner
- install the first upgrade function
- route calls to the correct facet

The constructor sets up the Diamond with the `diamondCut` function:

```solidity
constructor(address _contractOwner, address _diamondCutFacet) payable {
    LibDiamond.setContractOwner(_contractOwner);

    IDiamondCut.FacetCut[] memory cut = new IDiamondCut.FacetCut[](1);
    bytes4[] memory functionSelectors = new bytes4[](1);

    functionSelectors[0] = IDiamondCut.diamondCut.selector;

    cut[0] = IDiamondCut.FacetCut({
        facetAddress: _diamondCutFacet,
        action: IDiamondCut.FacetCutAction.Add,
        functionSelectors: functionSelectors
    });

    LibDiamond.diamondCut(cut, address(0), "");
}
```

### What this means in plain English

When the Diamond is deployed:

1. it sets the contract owner
2. it installs the `diamondCut` function
3. that allows future facets to be added, replaced, or removed

So the Diamond starts with just enough logic to upgrade itself.

## 3. How Calls Reach a Facet

The most important part of `Diamond.sol` is the `fallback()` function.

Here is the key idea:

```solidity
address facet = ds.selectorToFacetAndPosition[msg.sig].facetAddress;
require(facet != address(0), "Diamond: Function does not exist");

assembly {
    calldatacopy(0, 0, calldatasize())
    let result := delegatecall(gas(), facet, 0, calldatasize(), 0, 0)
    returndatacopy(0, 0, returndatasize())
    switch result
    case 0 {
        revert(0, returndatasize())
    }
    default {
        return(0, returndatasize())
    }
}
```

### Simple example

Suppose a user calls:

```solidity
increaseCount(5)
```

The Diamond does not execute that logic directly.

Instead it:

1. reads the function selector from `msg.sig`
2. checks which facet owns that selector
3. forwards the call with `delegatecall`

That means the code runs from the facet, but the storage used is the Diamond's storage.

This is one of the most important ideas in the whole pattern.

## 4. `LibDiamond.sol` Is the Real Engine

The core logic lives in [LibDiamond.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/libraries/LibDiamond.sol).

This file does most of the serious work:

- stores Diamond data
- tracks which selector belongs to which facet
- adds functions
- replaces functions
- removes functions
- runs initializer calls after upgrades

### The shared Diamond storage

This is the main storage struct:

```solidity
struct DiamondStorage {
    mapping(bytes4 => FacetAddressAndPosition) selectorToFacetAndPosition;
    mapping(address => FacetFunctionSelectors) facetFunctionSelectors;
    address[] facetAddresses;
    mapping(bytes4 => bool) supportedInterfaces;
    address contractOwner;
    uint count;
}
```

This struct is stored in a fixed storage slot:

```solidity
bytes32 constant DIAMOND_STORAGE_POSITION =
    keccak256("diamond.standard.diamond.storage");
```

### Why this matters

All facets need to work with the same Diamond state.

If each facet used its own normal Solidity state variables, they would not share data safely. So the Diamond pattern uses a fixed storage position and loads that storage when needed.

## 5. Adding, Replacing, and Removing Functions

The Diamond Standard revolves around one important operation: `diamondCut`.

This repo supports three actions:

- `Add`
- `Replace`
- `Remove`

In `LibDiamond.sol`, the internal `diamondCut()` loops through the requested changes:

```solidity
if (action == IDiamondCut.FacetCutAction.Add) {
    addFunctions(...);
} else if (action == IDiamondCut.FacetCutAction.Replace) {
    replaceFunctions(...);
} else if (action == IDiamondCut.FacetCutAction.Remove) {
    removeFunctions(...);
}
```

### Real-world example

Imagine your app already has a `transfer()` function, but you found a bug in it.

With a Diamond, you can:

1. deploy a new facet with the fixed `transfer()`
2. call `diamondCut`
3. replace the old selector with the new facet's selector

You keep the same Diamond address, but the logic behind it changes.

## 6. The Upgrade Facet: `DiamondCutFacet.sol`

[DiamondCutFacet.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/facets/DiamondCutFacet.sol) exposes the external upgrade function.

Its code is intentionally small:

```solidity
function diamondCut(
    FacetCut[] calldata _diamondCut,
    address _init,
    bytes calldata _calldata
) external override {
    LibDiamond.enforceIsContractOwner();
    LibDiamond.diamondCut(_diamondCut, _init, _calldata);
}
```

### Why keep this small?

Because the real logic already lives in `LibDiamond`.

This facet mainly does two things:

- checks that only the owner can upgrade
- forwards the request to the library

That keeps the code easy to reason about.

## 7. The Inspection Facet: `DiamondLoupeFacet.sol`

[DiamondLoupeFacet.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/facets/DiamondLoupeFacet.sol) helps tools and users inspect the Diamond.

It answers questions like:

- Which facets are installed?
- Which selectors belong to a facet?
- Which facet handles a specific selector?

Example:

```solidity
function facetAddresses() external override view returns (address[] memory facetAddresses_) {
    LibDiamond.DiamondStorage storage ds = LibDiamond.diamondStorage();
    facetAddresses_ = ds.facetAddresses;
}
```

### Why is this useful?

Because a Diamond is dynamic.

Unlike a regular contract, its behavior can change over time. Loupe functions let wallets, explorers, scripts, and developers inspect what is currently installed.

## 8. Ownership: `OwnershipFacet.sol`

[OwnershipFacet.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/facets/OwnershipFacet.sol) adds standard ownership functions:

- `owner()`
- `transferOwnership(address)`

The important detail is that ownership is stored in Diamond storage, not inside the facet itself.

Example:

```solidity
function transferOwnership(address _newOwner) external override {
    LibDiamond.enforceIsContractOwner();
    LibDiamond.setContractOwner(_newOwner);
}
```

So even though the code lives in a facet, the owner belongs to the Diamond.

## 9. Initialization: `DiamondInit.sol`

[DiamondInit.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/upgradeInitializers/DiamondInit.sol) is used during deployment or upgrade to initialize state.

In this repo, it mainly registers supported interfaces:

```solidity
ds.supportedInterfaces[type(IERC165).interfaceId] = true;
ds.supportedInterfaces[type(IDiamondCut).interfaceId] = true;
ds.supportedInterfaces[type(IDiamondLoupe).interfaceId] = true;
ds.supportedInterfaces[type(IERC173).interfaceId] = true;
```

### Practical example

After installing the Loupe facet and Ownership facet, the Diamond can truthfully say:

- "Yes, I support ERC-165."
- "Yes, I support DiamondCut."
- "Yes, I support DiamondLoupe."
- "Yes, I support ERC-173 ownership."

This is a clean way to finish setup after a cut.

## 10. The Example Feature Facet: `IncreaseCount.sol`

[IncreaseCount.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/facets/IncreaseCount.sol) is a small example facet that adds application logic.

It contains:

```solidity
function increaseCount(uint256 value) external {
    layout.count += value;
}

function getCount() external view returns (uint256) {
    return layout.count;
}
```

### What this facet is trying to show

It shows that after the Diamond is deployed, you can add new business logic later.

For example:

- today your Diamond only supports ownership and loupe functions
- tomorrow you add a counter
- later you could add staking, voting, payments, or NFTs

All without changing the main Diamond address.

### Important note

This part of the repo feels more like a learning scaffold than a final production pattern.

The project also includes [LibAppDiamond.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/contracts/libraries/LibAppDiamond.sol), which suggests the app may eventually use a dedicated storage layout for business state. That would usually be a cleaner approach than mixing app state into the core Diamond storage flow.

So the counter facet is useful for understanding the concept, but it is also a good reminder that storage design matters a lot in Diamond systems.

## 11. How Deployment Works in This Repo

The deployment flow is easiest to understand by reading [scripts/deploy.js](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/scripts/deploy.js).

The script does this:

1. deploy `DiamondCutFacet`
2. deploy `Diamond`
3. deploy `DiamondInit`
4. deploy `DiamondLoupeFacet`
5. deploy `OwnershipFacet`
6. collect selectors for those facets
7. call `diamondCut`
8. call `DiamondInit.init()` during the cut

Here is the most important part:

```javascript
const FacetNames = ['DiamondLoupeFacet', 'OwnershipFacet']
const cut = []

for (const FacetName of FacetNames) {
  const Facet = await ethers.getContractFactory(FacetName)
  const facet = await Facet.deploy()
  await facet.deployed()

  cut.push({
    facetAddress: facet.address,
    action: FacetCutAction.Add,
    functionSelectors: getSelectors(facet),
  })
}
```

Then the script performs the upgrade:

```javascript
let functionCall = diamondInit.interface.encodeFunctionData('init')
tx = await diamondCut.diamondCut(cut, diamondInit.address, functionCall)
```

### Simple reading of this flow

The script says:

"Deploy the feature contracts, collect their function selectors, add them to the Diamond, then run initialization."

That is the basic Diamond workflow in action.

## 12. How the Tests Work

This repo also includes a Foundry test in [deployDiamond.t.sol](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/test/deployDiamond.t.sol).

The test deploys the Diamond, upgrades it with facets, then later adds the `IncreaseCount` facet and checks that the count can be updated.

Example:

```solidity
IncreaseCount(address(diamond)).increaseCount(5);
uint count = IncreaseCount(address(diamond)).getCount();
assertEq(count, 5);
```

### A nice detail in this repo

The test does not hardcode selectors by hand.

Instead, it generates them using:

```solidity
bytes memory res = vm.ffi(cmd);
selectors = abi.decode(res, (bytes4[]));
```

That calls [genSelectors.js](/home/json/Desktop/Web3/BlockheaderCohort7Diamond/scripts/genSelectors.js), which reads compiled artifacts and returns the function selectors.

This is useful because it reduces manual mistakes.

## 13. A Small Example of the Full Lifecycle

Here is a simple mental model for this codebase:

### Step 1: Deploy the Diamond

At first, the Diamond only knows how to upgrade itself.

### Step 2: Add admin and inspection features

Install:

- `DiamondLoupeFacet`
- `OwnershipFacet`

Now the Diamond can:

- report its installed facets
- expose ownership functions

### Step 3: Add custom app logic

Install:

- `IncreaseCount`

Now the Diamond can do this:

```solidity
IncreaseCount(diamondAddress).increaseCount(3);
IncreaseCount(diamondAddress).increaseCount(2);
```

And later:

```solidity
uint256 total = IncreaseCount(diamondAddress).getCount();
// total should be 5
```

This is the core Diamond promise:

the system grows by adding modules instead of replacing the whole contract.

## 14. Why This Repo Is Good for Learning

This codebase is useful because it is small, but it still shows the important pieces of a Diamond project:

- proxy-style routing with `fallback()`
- shared storage through `LibDiamond`
- upgrades through `diamondCut`
- inspection through the Loupe facet
- ownership control
- initialization during upgrades
- a small custom feature facet
- both Hardhat and Foundry workflows

That makes it a good starter project for someone learning modular upgradeable contracts.

## 15. Final Thoughts

This repository is best seen as a Diamond scaffold: it already contains the main upgrade system, the standard support contracts, deployment scripts, and tests. The strongest part of the project is the upgrade infrastructure around `LibDiamond`, `DiamondCutFacet`, `DiamondLoupeFacet`, and `DiamondInit`.

The `IncreaseCount` facet then gives you a simple example of how app-specific features can be attached later.

If you are studying Diamonds for the first time, this repo is a good place to start because it answers the practical question:

"What does a Diamond project actually look like in code?"

This codebase gives a clear answer.
