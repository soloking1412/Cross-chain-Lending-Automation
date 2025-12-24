// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {LendingMonitor} from "../src/LendingMonitor.sol";
import {IReactive} from "../src/interfaces/IReactive.sol";

contract MockReactiveService {
    struct Subscription {
        uint256 chainId;
        address contractAddress;
        uint256 topic0;
    }

    Subscription[] public subscriptions;

    function subscribe(
        uint256 chainId,
        address contractAddress,
        uint256 topic0,
        uint256,
        uint256,
        uint256
    ) external {
        subscriptions.push(Subscription(chainId, contractAddress, topic0));
    }

    function unsubscribe(
        uint256,
        address,
        uint256,
        uint256,
        uint256,
        uint256
    ) external {}

    function getSubscriptionCount() external view returns (uint256) {
        return subscriptions.length;
    }
}

contract LendingMonitorProductionTest is Test {
    LendingMonitor public monitor;
    MockReactiveService public service;

    address public owner;
    address public poolA;
    address public poolB;
    address public assetAddress;
    address public vaultAddress;

    uint256 constant SEPOLIA_CHAIN_ID = 11155111;
    uint256 constant YIELD_THRESHOLD = 200;

    function setUp() public {
        owner = address(this);
        poolA = makeAddr("poolA");
        poolB = makeAddr("poolB");
        assetAddress = makeAddr("asset");
        vaultAddress = makeAddr("vault");

        service = new MockReactiveService();

        monitor = new LendingMonitor(
            address(service),
            SEPOLIA_CHAIN_ID,
            YIELD_THRESHOLD
        );

        monitor.setVaultAddress(vaultAddress);
    }

    function testInitialConfiguration() public view {
        assertEq(monitor.originChainId(), SEPOLIA_CHAIN_ID);
        assertEq(monitor.vaultAddress(), vaultAddress);

        (uint256 threshold, uint256 minAmount, uint256 interval) = monitor.config();
        assertEq(threshold, YIELD_THRESHOLD);
        assertEq(minAmount, 1000e6);
        assertEq(interval, 100);
    }

    function testAddPoolMonitor() public {
        monitor.addPoolMonitor(poolA, assetAddress);

        (uint256 chainId, address pool, address asset, bool isActive) = monitor.pools(0);

        assertEq(chainId, SEPOLIA_CHAIN_ID);
        assertEq(pool, poolA);
        assertEq(asset, assetAddress);
        assertTrue(isActive);
        assertEq(monitor.poolCount(), 1);
    }

    function testExtractYieldFromEventData() public {
        monitor.addPoolMonitor(poolA, assetAddress);
        monitor.addPoolMonitor(poolB, assetAddress);

        // Simulate Aave ReserveDataUpdated event
        // liquidityRate = 3% APY in ray (1e27 basis)
        uint256 liquidityRate3Percent = 30000000000000000000000000; // 3% in ray
        bytes memory eventData = abi.encode(liquidityRate3Percent);

        // Create log with real event data
        IReactive.LogRecord memory log = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolA,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: eventData,
            block_number: block.number + 200,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.roll(block.number + 200);

        address reactiveSystem = 0x0000000000000000000000000000000000fffFfF;
        vm.prank(reactiveSystem);
        monitor.react(log);

        // Verify yield was extracted and stored
        uint128 storedYield = monitor.lastKnownYield(0);
        assertEq(storedYield, uint128(liquidityRate3Percent));
    }

    function testRebalancingWithRealYieldData() public {
        monitor.addPoolMonitor(poolA, assetAddress);
        monitor.addPoolMonitor(poolB, assetAddress);

        // Pool A: 3% APY
        uint256 yieldPoolA = 30000000000000000000000000;
        bytes memory eventDataA = abi.encode(yieldPoolA);

        IReactive.LogRecord memory logA = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolA,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: eventDataA,
            block_number: block.number + 200,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.roll(block.number + 200);
        address reactiveSystem = 0x0000000000000000000000000000000000fffFfF;
        vm.prank(reactiveSystem);
        monitor.react(logA);

        // Pool B: 5% APY (67% higher than pool A)
        uint256 yieldPoolB = 50000000000000000000000000;
        bytes memory eventDataB = abi.encode(yieldPoolB);

        IReactive.LogRecord memory logB = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolB,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: eventDataB,
            block_number: block.number + 400,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.roll(block.number + 400);
        vm.prank(reactiveSystem);
        monitor.react(logB);

        // Check simulation shows rebalancing should occur
        (
            bool shouldRebalance,
            uint256 fromPoolId,
            uint256 toPoolId,
            uint256 amount
        ) = monitor.simulateRebalance();

        assertTrue(shouldRebalance, "Should trigger rebalancing with 67% yield difference");
        assertEq(fromPoolId, 0, "Should move from pool A (lower yield)");
        assertEq(toPoolId, 1, "Should move to pool B (higher yield)");
        assertEq(amount, 1000e6, "Should move minimum amount");
    }

    function testNoRebalancingBelowThreshold() public {
        monitor.addPoolMonitor(poolA, assetAddress);
        monitor.addPoolMonitor(poolB, assetAddress);

        // Pool A: 4.0% APY
        uint256 yieldPoolA = 40000000000000000000000000;
        bytes memory eventDataA = abi.encode(yieldPoolA);

        IReactive.LogRecord memory logA = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolA,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: eventDataA,
            block_number: block.number + 200,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.roll(block.number + 200);
        address reactiveSystem = 0x0000000000000000000000000000000000fffFfF;
        vm.prank(reactiveSystem);
        monitor.react(logA);

        // Pool B: 4.05% APY (only 1.25% difference - below 2% threshold)
        uint256 yieldPoolB = 40500000000000000000000000;
        bytes memory eventDataB = abi.encode(yieldPoolB);

        IReactive.LogRecord memory logB = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolB,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: eventDataB,
            block_number: block.number + 400,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.roll(block.number + 400);
        vm.prank(reactiveSystem);
        monitor.react(logB);

        (bool shouldRebalance,,,) = monitor.simulateRebalance();

        assertFalse(shouldRebalance, "Should not rebalance with <2% yield difference");
    }

    function testGetPoolYield() public {
        monitor.addPoolMonitor(poolA, assetAddress);

        // Initially should be zero
        assertEq(monitor.getPoolYield(0), 0);

        // After event, should have real yield
        uint256 yieldValue = 35000000000000000000000000; // 3.5%
        bytes memory eventData = abi.encode(yieldValue);

        IReactive.LogRecord memory log = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolA,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: eventData,
            block_number: block.number + 200,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.roll(block.number + 200);
        address reactiveSystem = 0x0000000000000000000000000000000000fffFfF;
        vm.prank(reactiveSystem);
        monitor.react(log);

        assertEq(monitor.getPoolYield(0), uint128(yieldValue));
    }

    function testUpdateConfig() public {
        monitor.updateConfig(300, 2000e6, 200);

        (uint256 threshold, uint256 minAmount, uint256 interval) = monitor.config();
        assertEq(threshold, 300);
        assertEq(minAmount, 2000e6);
        assertEq(interval, 200);
    }

    function testRemovePoolMonitor() public {
        monitor.addPoolMonitor(poolA, assetAddress);
        monitor.removePoolMonitor(0);

        (,, , bool isActive) = monitor.pools(0);
        assertFalse(isActive);
    }

    function testCannotAddInvalidPool() public {
        vm.expectRevert("Invalid pool address");
        monitor.addPoolMonitor(address(0), assetAddress);

        vm.expectRevert("Invalid asset address");
        monitor.addPoolMonitor(poolA, address(0));
    }

    function testCannotSetInvalidVault() public {
        vm.expectRevert("Invalid vault address");
        monitor.setVaultAddress(address(0));
    }

    function testOnlyOwnerCanAddPool() public {
        address attacker = makeAddr("attacker");

        vm.expectRevert();
        vm.prank(attacker);
        monitor.addPoolMonitor(poolA, assetAddress);
    }

    function testOnlyOwnerCanUpdateConfig() public {
        address attacker = makeAddr("attacker");

        vm.expectRevert();
        vm.prank(attacker);
        monitor.updateConfig(300, 2000e6, 200);
    }

    function testReactOnlyFromReactiveNetwork() public {
        IReactive.LogRecord memory log = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolA,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: "",
            block_number: block.number,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.expectRevert("Caller is not Reactive Network");
        monitor.react(log);
    }

    function testYieldUpdateEvent() public {
        monitor.addPoolMonitor(poolA, assetAddress);

        uint256 yieldValue = 42000000000000000000000000;
        bytes memory eventData = abi.encode(yieldValue);

        IReactive.LogRecord memory log = IReactive.LogRecord({
            chain_id: SEPOLIA_CHAIN_ID,
            _contract: poolA,
            topic_0: 0,
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: eventData,
            block_number: block.number + 200,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        vm.roll(block.number + 200);

        address reactiveSystem = 0x0000000000000000000000000000000000fffFfF;
        vm.prank(reactiveSystem);
        monitor.react(log);

        // Verify yield was updated
        assertEq(monitor.getPoolYield(0), uint128(yieldValue));
    }
}
