// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {AbstractCallback} from './abstract/AbstractCallback.sol';
import {ILendingPool, IAToken} from './interfaces/ILendingPool.sol';

/**
 * @title LendingVault
 * @notice Vault contract that accepts user deposits and manages lending pool allocations
 * @dev Deployed on origin chain (Sepolia), receives rebalancing instructions from reactive contract
 */
contract LendingVault is Ownable, ReentrancyGuard, AbstractCallback {
    using SafeERC20 for IERC20;

    struct PoolInfo {
        address poolAddress;
        address aTokenAddress;
        uint256 allocation; // Amount allocated to this pool
        bool isActive;
    }

    IERC20 public immutable asset;

    mapping(uint256 => PoolInfo) public pools; // poolId => PoolInfo
    uint256 public poolCount;

    uint256 public totalAssets;
    uint256 public totalShares;
    mapping(address => uint256) public shares;

    address public reactiveContract;

    event Deposited(address indexed user, uint256 assets, uint256 shares);
    event Withdrawn(address indexed user, uint256 assets, uint256 shares);
    event PoolAdded(uint256 indexed poolId, address poolAddress, address aTokenAddress);
    event PoolRemoved(uint256 indexed poolId);
    event Rebalanced(uint256 fromPoolId, uint256 toPoolId, uint256 amount);
    event ReactiveContractSet(address indexed reactiveContract);

    /**
     * @param _asset The underlying asset (e.g., USDC)
     * @param _callbackSender The Reactive Network callback proxy address
     */
    constructor(
        address _asset,
        address _callbackSender
    ) Ownable(msg.sender) AbstractCallback(_callbackSender) {
        require(_asset != address(0), "Invalid asset");
        asset = IERC20(_asset);
    }

    /**
     * @notice Set the reactive contract address
     * @param _reactiveContract The reactive contract address
     */
    function setReactiveContract(address _reactiveContract) external onlyOwner {
        require(_reactiveContract != address(0), "Invalid address");
        reactiveContract = _reactiveContract;
        emit ReactiveContractSet(_reactiveContract);
    }

    /**
     * @notice Add a new lending pool
     * @param poolAddress The lending pool address
     */
    function addPool(address poolAddress) external onlyOwner {
        require(poolAddress != address(0), "Invalid pool address");

        ILendingPool pool = ILendingPool(poolAddress);
        ILendingPool.ReserveData memory reserveData = pool.getReserveData(address(asset));
        address aTokenAddress = reserveData.aTokenAddress;

        require(aTokenAddress != address(0), "Invalid aToken");

        uint256 poolId = poolCount++;
        pools[poolId] = PoolInfo({
            poolAddress: poolAddress,
            aTokenAddress: aTokenAddress,
            allocation: 0,
            isActive: true
        });

        emit PoolAdded(poolId, poolAddress, aTokenAddress);
    }

    /**
     * @notice Remove a lending pool
     * @param poolId The pool ID to remove
     */
    function removePool(uint256 poolId) external onlyOwner {
        require(pools[poolId].isActive, "Pool not active");
        require(pools[poolId].allocation == 0, "Pool has allocation");

        pools[poolId].isActive = false;
        emit PoolRemoved(poolId);
    }

    /**
     * @notice Deposit assets into the vault
     * @param assets Amount of assets to deposit
     * @return sharesIssued The amount of shares issued
     */
    function deposit(uint256 assets) external nonReentrant returns (uint256 sharesIssued) {
        require(assets > 0, "Cannot deposit 0");

        // Calculate shares to issue
        if (totalShares == 0) {
            sharesIssued = assets;
        } else {
            sharesIssued = (assets * totalShares) / totalAssets;
        }

        // Transfer assets from user
        asset.safeTransferFrom(msg.sender, address(this), assets);

        // Update state
        shares[msg.sender] += sharesIssued;
        totalShares += sharesIssued;
        totalAssets += assets;

        emit Deposited(msg.sender, assets, sharesIssued);
    }

    /**
     * @notice Withdraw assets from the vault
     * @param sharesToRedeem Amount of shares to redeem
     * @return assetsReturned The amount of assets returned
     */
    function withdraw(uint256 sharesToRedeem) external nonReentrant returns (uint256 assetsReturned) {
        require(sharesToRedeem > 0, "Cannot withdraw 0");
        require(shares[msg.sender] >= sharesToRedeem, "Insufficient shares");

        // Calculate assets to return
        assetsReturned = (sharesToRedeem * totalAssets) / totalShares;

        // Withdraw from pools if needed
        _ensureLiquidity(assetsReturned);

        // Update state
        shares[msg.sender] -= sharesToRedeem;
        totalShares -= sharesToRedeem;
        totalAssets -= assetsReturned;

        // Transfer assets to user
        asset.safeTransfer(msg.sender, assetsReturned);

        emit Withdrawn(msg.sender, assetsReturned, sharesToRedeem);
    }

    /**
     * @notice Rebalance funds between pools
     * @param fromPoolId Source pool ID
     * @param toPoolId Destination pool ID
     * @param amount Amount to move
     */
    function rebalance(
        uint256 fromPoolId,
        uint256 toPoolId,
        uint256 amount
    ) external nonReentrant {
        require(
            msg.sender == reactiveContract || msg.sender == owner(),
            "Not authorized"
        );
        _rebalance(fromPoolId, toPoolId, amount);
    }

    /**
     * @notice Internal rebalancing logic
     * @param fromPoolId Source pool ID
     * @param toPoolId Destination pool ID
     * @param amount Amount to move
     */
    function _rebalance(
        uint256 fromPoolId,
        uint256 toPoolId,
        uint256 amount
    ) internal {
        require(pools[fromPoolId].isActive, "From pool not active");
        require(pools[toPoolId].isActive, "To pool not active");
        require(amount > 0, "Invalid amount");
        require(pools[fromPoolId].allocation >= amount, "Insufficient allocation");

        PoolInfo storage fromPool = pools[fromPoolId];
        PoolInfo storage toPool = pools[toPoolId];

        // Withdraw from source pool
        ILendingPool(fromPool.poolAddress).withdraw(
            address(asset),
            amount,
            address(this)
        );
        fromPool.allocation -= amount;

        // Deposit to destination pool
        asset.safeIncreaseAllowance(toPool.poolAddress, amount);
        ILendingPool(toPool.poolAddress).supply(
            address(asset),
            amount,
            address(this),
            0
        );
        toPool.allocation += amount;

        emit Rebalanced(fromPoolId, toPoolId, amount);
    }

    /**
     * @notice Handle callback from Reactive Network
     * @param payload Encoded rebalancing instruction
     */
    function _handleCallback(bytes calldata payload) internal override {
        (uint256 fromPoolId, uint256 toPoolId, uint256 amount) = abi.decode(
            payload,
            (uint256, uint256, uint256)
        );

        _rebalance(fromPoolId, toPoolId, amount);
    }

    /**
     * @notice Get the value of user's shares
     * @param user The user address
     * @return The value in assets
     */
    function shareValue(address user) external view returns (uint256) {
        if (totalShares == 0) return 0;
        return (shares[user] * totalAssets) / totalShares;
    }

    /**
     * @notice Get pool allocation
     * @param poolId The pool ID
     * @return The current allocation
     */
    function getPoolAllocation(uint256 poolId) external view returns (uint256) {
        return pools[poolId].allocation;
    }

    /**
     * @notice Ensure sufficient liquidity for withdrawal
     * @param amount Required liquidity
     */
    function _ensureLiquidity(uint256 amount) internal {
        uint256 balance = asset.balanceOf(address(this));

        if (balance >= amount) {
            return;
        }

        uint256 needed = amount - balance;

        // Withdraw from pools (simple strategy: withdraw from first active pool)
        for (uint256 i = 0; i < poolCount; i++) {
            if (pools[i].isActive && pools[i].allocation > 0) {
                uint256 toWithdraw = pools[i].allocation > needed ? needed : pools[i].allocation;

                ILendingPool(pools[i].poolAddress).withdraw(
                    address(asset),
                    toWithdraw,
                    address(this)
                );

                pools[i].allocation -= toWithdraw;
                needed -= toWithdraw;

                if (needed == 0) break;
            }
        }

        require(needed == 0, "Insufficient liquidity");
    }
}
