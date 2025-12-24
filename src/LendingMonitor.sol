// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {AbstractReactive} from './abstract/AbstractReactive.sol';
import {IReactiveService} from './interfaces/IReactiveService.sol';
import {ILendingPool} from './interfaces/ILendingPool.sol';

/**
 * @title LendingMonitor
 * @notice Production-ready reactive contract that monitors real lending pool yields
 */
contract LendingMonitor is AbstractReactive, Ownable {
    struct PoolMonitor {
        uint256 chainId;
        address poolAddress;
        address assetAddress;
        bool isActive;
    }

    struct RebalanceConfig {
        uint256 yieldThresholdBps;
        uint256 minRebalanceAmount;
        uint256 checkInterval;
    }

    IReactiveService public immutable service;

    mapping(uint256 => PoolMonitor) public pools;
    uint256 public poolCount;

    RebalanceConfig public config;

    address public vaultAddress;
    uint256 public originChainId;

    mapping(uint256 => uint256) public lastCheckBlock;
    mapping(uint256 => uint128) public lastKnownYield;

    event PoolMonitorAdded(uint256 indexed poolId, uint256 chainId, address poolAddress);
    event PoolMonitorRemoved(uint256 indexed poolId);
    event RebalanceTriggered(uint256 fromPoolId, uint256 toPoolId, uint256 amount, uint256 yieldDiff);
    event ConfigUpdated(uint256 yieldThreshold, uint256 minAmount, uint256 interval);
    event VaultAddressSet(uint256 chainId, address vaultAddress);
    event YieldUpdated(uint256 indexed poolId, uint128 newYield);

    bytes32 private constant RESERVE_DATA_UPDATED = keccak256("ReserveDataUpdated(address,uint256,uint256,uint256,uint256,uint256)");

    constructor(
        address _service,
        uint256 _originChainId,
        uint256 _yieldThresholdBps
    ) Ownable(msg.sender) {
        require(_service != address(0), "Invalid service address");
        require(_originChainId > 0, "Invalid chain ID");

        service = IReactiveService(_service);
        originChainId = _originChainId;

        config = RebalanceConfig({
            yieldThresholdBps: _yieldThresholdBps,
            minRebalanceAmount: 1000e6,
            checkInterval: 100
        });
    }

    function setVaultAddress(address _vaultAddress) external onlyOwner {
        require(_vaultAddress != address(0), "Invalid vault address");
        vaultAddress = _vaultAddress;
        emit VaultAddressSet(originChainId, _vaultAddress);
    }

    function updateConfig(
        uint256 _yieldThresholdBps,
        uint256 _minRebalanceAmount,
        uint256 _checkInterval
    ) external onlyOwner {
        require(_yieldThresholdBps > 0 && _yieldThresholdBps <= 10000, "Invalid threshold");
        require(_minRebalanceAmount > 0, "Invalid min amount");
        require(_checkInterval > 0, "Invalid interval");

        config.yieldThresholdBps = _yieldThresholdBps;
        config.minRebalanceAmount = _minRebalanceAmount;
        config.checkInterval = _checkInterval;

        emit ConfigUpdated(_yieldThresholdBps, _minRebalanceAmount, _checkInterval);
    }

    function addPoolMonitor(
        address poolAddress,
        address assetAddress
    ) external onlyOwner {
        require(poolAddress != address(0), "Invalid pool address");
        require(assetAddress != address(0), "Invalid asset address");

        uint256 poolId = poolCount++;

        pools[poolId] = PoolMonitor({
            chainId: originChainId,
            poolAddress: poolAddress,
            assetAddress: assetAddress,
            isActive: true
        });

        service.subscribe(
            originChainId,
            poolAddress,
            uint256(RESERVE_DATA_UPDATED),
            REACTIVE_IGNORE,
            REACTIVE_IGNORE,
            REACTIVE_IGNORE
        );

        emit PoolMonitorAdded(poolId, originChainId, poolAddress);
    }

    function removePoolMonitor(uint256 poolId) external onlyOwner {
        require(pools[poolId].isActive, "Pool not active");

        PoolMonitor storage pool = pools[poolId];

        service.unsubscribe(
            pool.chainId,
            pool.poolAddress,
            uint256(RESERVE_DATA_UPDATED),
            REACTIVE_IGNORE,
            REACTIVE_IGNORE,
            REACTIVE_IGNORE
        );

        pool.isActive = false;

        emit PoolMonitorRemoved(poolId);
    }

    /**
     * @notice React to events from monitored pools
     * @dev PRODUCTION: Extracts real yield data from event logs
     */
    function react(LogRecord calldata log) external override onlyReactiveNetwork {
        uint256 emittingPoolId = _findPoolByAddress(log._contract);
        if (emittingPoolId == type(uint256).max) return;

        if (block.number < lastCheckBlock[emittingPoolId] + config.checkInterval) {
            return;
        }

        lastCheckBlock[emittingPoolId] = block.number;

        // PRODUCTION: Extract yield from event data
        // Event: ReserveDataUpdated(address indexed reserve, uint256 liquidityRate, ...)
        uint128 newYield = _extractYieldFromEventData(log.data);
        lastKnownYield[emittingPoolId] = newYield;

        emit YieldUpdated(emittingPoolId, newYield);

        _analyzeAndRebalance();
    }

    function manualRebalance() external onlyOwner {
        _analyzeAndRebalance();
    }

    function simulateRebalance() external view returns (
        bool shouldRebalance,
        uint256 fromPoolId,
        uint256 toPoolId,
        uint256 amount
    ) {
        return _calculateRebalancing();
    }

    /**
     * @notice Extract yield rate from event data
     * @dev PRODUCTION: Decodes actual liquidity rate from event
     */
    function _extractYieldFromEventData(bytes calldata data) internal pure returns (uint128) {
        if (data.length < 32) return 0;

        // Decode liquidityRate from event data (second parameter after reserve address)
        uint256 liquidityRate = abi.decode(data[0:32], (uint256));

        // Aave rates are in ray (1e27), return as uint128
        return uint128(liquidityRate);
    }

    function _analyzeAndRebalance() internal {
        require(vaultAddress != address(0), "Vault not set");

        (
            bool shouldRebalance,
            uint256 fromPoolId,
            uint256 toPoolId,
            uint256 amount
        ) = _calculateRebalancing();

        if (shouldRebalance) {
            bytes memory payload = abi.encodeWithSignature(
                "rebalance(uint256,uint256,uint256)",
                fromPoolId,
                toPoolId,
                amount
            );

            _emitCallback(
                originChainId,
                vaultAddress,
                uint64(CALLBACK_GAS_LIMIT),
                payload
            );

            uint256 yieldDiff = _getYieldDifference(fromPoolId, toPoolId);

            emit RebalanceTriggered(fromPoolId, toPoolId, amount, yieldDiff);
        }
    }

    function _calculateRebalancing() internal view returns (
        bool shouldRebalance,
        uint256 fromPoolId,
        uint256 toPoolId,
        uint256 amount
    ) {
        if (poolCount < 2) return (false, 0, 0, 0);

        uint256 highestYieldPoolId;
        uint256 lowestYieldPoolId;
        uint128 highestYield = 0;
        uint128 lowestYield = type(uint128).max;

        for (uint256 i = 0; i < poolCount; i++) {
            if (!pools[i].isActive) continue;

            uint128 currentYield = lastKnownYield[i];
            if (currentYield == 0) continue;

            if (currentYield > highestYield) {
                highestYield = currentYield;
                highestYieldPoolId = i;
            }

            if (currentYield < lowestYield) {
                lowestYield = currentYield;
                lowestYieldPoolId = i;
            }
        }

        uint256 yieldDiffBps = 0;
        if (highestYield > lowestYield && lowestYield > 0) {
            yieldDiffBps = ((uint256(highestYield) - uint256(lowestYield)) * 10000) / uint256(lowestYield);
        }

        if (yieldDiffBps >= config.yieldThresholdBps) {
            amount = config.minRebalanceAmount;
            return (true, lowestYieldPoolId, highestYieldPoolId, amount);
        }

        return (false, 0, 0, 0);
    }

    function _getYieldDifference(uint256 fromPoolId, uint256 toPoolId) internal view returns (uint256) {
        uint128 yield1 = lastKnownYield[fromPoolId];
        uint128 yield2 = lastKnownYield[toPoolId];

        if (yield1 == 0 || yield2 == 0) return 0;

        uint256 diff = yield1 > yield2 ?
            ((uint256(yield1) - uint256(yield2)) * 10000) / uint256(yield2) :
            ((uint256(yield2) - uint256(yield1)) * 10000) / uint256(yield1);

        return diff;
    }

    function _findPoolByAddress(address contractAddress) internal view returns (uint256) {
        for (uint256 i = 0; i < poolCount; i++) {
            if (pools[i].poolAddress == contractAddress && pools[i].isActive) {
                return i;
            }
        }
        return type(uint256).max;
    }

    /**
     * @notice Get current yield for a pool
     * @param poolId The pool ID
     * @return The last known yield from events
     */
    function getPoolYield(uint256 poolId) external view returns (uint128) {
        return lastKnownYield[poolId];
    }
}
