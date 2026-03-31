const hre = require("hardhat");

const POOL_ABI = [
  "function rewardRate() view returns (uint256)",
  "function lockPeriod() view returns (uint256)",
  "function penaltyRate() view returns (uint256)",
  "function totalStaked() view returns (uint256)",
  "function rewardPerTokenStored() view returns (uint256)",
  "function setRewardRate(uint256 newRate)",
  "function setLockPeriod(uint256 newPeriod)",
  "function setPenaltyRate(uint256 newRate)"
];

const FACTORY_ABI = [
  "function createPool(address stakingToken,address rewardToken,uint256 rewardRate,uint256 lockPeriod,uint256 penaltyRate) returns (uint256 poolId,address poolAddress)"
];

async function logDebug(payload) {
  // #region agent log
  await fetch("http://127.0.0.1:7267/ingest/d6830468-a0ad-4f5c-9228-f5f3113fadc0", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-Debug-Session-Id": "189e3a"
    },
    body: JSON.stringify({
      sessionId: "189e3a",
      runId: "pre-fix",
      ...payload,
      timestamp: Date.now()
    })
  }).catch(() => {});
  // #endregion
}

async function main() {
  const signers = await hre.ethers.getSigners();
  const owner = signers[0];
  const attacker = signers[1] || signers[0];
  let poolAddress = process.env.POOL_ADDRESS;
  if (!poolAddress) {
    const Factory = await hre.ethers.getContractFactory("StakingFactory");
    const factory = await Factory.connect(owner).deploy();
    await factory.deployed();
    await logDebug({
      hypothesisId: "H5",
      location: "scripts/debug-staking-security.js:44",
      message: "Deployed local factory for runtime evidence",
      data: { factory: factory.address }
    });

    const createTx = await factory.createPool(
      owner.address,
      owner.address,
      1000,
      3600,
      500
    );
    const receipt = await createTx.wait();
    const event = receipt.events.find((e) => e.event === "PoolCreated");
    poolAddress = event.args.poolAddress;
  }
  const pool = await hre.ethers.getContractAt(POOL_ABI, poolAddress);

  await logDebug({
    hypothesisId: "H1",
    location: "scripts/debug-staking-security.js:42",
    message: "Loaded pool and actors",
    data: {
      poolAddress,
      owner: owner.address,
      attacker: attacker.address
    }
  });

  const before = {
    rewardRate: (await pool.rewardRate()).toString(),
    lockPeriod: (await pool.lockPeriod()).toString(),
    penaltyRate: (await pool.penaltyRate()).toString(),
    totalStaked: (await pool.totalStaked()).toString(),
    rewardPerTokenStored: (await pool.rewardPerTokenStored()).toString()
  };

  await logDebug({
    hypothesisId: "H3",
    location: "scripts/debug-staking-security.js:62",
    message: "Pool state before unauthorized updates",
    data: before
  });

  let penaltyUpdateSucceeded = false;
  try {
    const tx = await pool.connect(attacker).setPenaltyRate(9999);
    await tx.wait();
    penaltyUpdateSucceeded = true;
  } catch (_) {}

  await logDebug({
    hypothesisId: "H1",
    location: "scripts/debug-staking-security.js:76",
    message: "Unauthorized penalty update attempt",
    data: { penaltyUpdateSucceeded }
  });

  let rewardUpdateSucceeded = false;
  try {
    const tx = await pool.connect(attacker).setRewardRate(123456789);
    await tx.wait();
    rewardUpdateSucceeded = true;
  } catch (_) {}

  await logDebug({
    hypothesisId: "H2",
    location: "scripts/debug-staking-security.js:90",
    message: "Unauthorized reward update attempt",
    data: { rewardUpdateSucceeded }
  });

  const after = {
    rewardRate: (await pool.rewardRate()).toString(),
    lockPeriod: (await pool.lockPeriod()).toString(),
    penaltyRate: (await pool.penaltyRate()).toString(),
    totalStaked: (await pool.totalStaked()).toString(),
    rewardPerTokenStored: (await pool.rewardPerTokenStored()).toString()
  };

  await logDebug({
    hypothesisId: "H4",
    location: "scripts/debug-staking-security.js:105",
    message: "Pool state after unauthorized updates",
    data: after
  });
}

main().catch(async (err) => {
  await logDebug({
    hypothesisId: "H5",
    location: "scripts/debug-staking-security.js:114",
    message: "Debug script error",
    data: { error: err.message }
  });
  process.exitCode = 1;
});
