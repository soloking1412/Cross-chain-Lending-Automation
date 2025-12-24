// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {LendingVault} from "../src/LendingVault.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor() ERC20("Mock USDC", "USDC") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MockLendingPool {
    IERC20 public asset;
    mapping(address => uint256) public deposits;

    struct ReserveData {
        uint256 configuration;
        uint128 liquidityIndex;
        uint128 currentLiquidityRate;
        uint128 variableBorrowIndex;
        uint128 currentVariableBorrowRate;
        uint128 currentStableBorrowRate;
        uint40 lastUpdateTimestamp;
        uint16 id;
        address aTokenAddress;
        address stableDebtTokenAddress;
        address variableDebtTokenAddress;
        address interestRateStrategyAddress;
        uint128 accruedToTreasury;
        uint128 unbacked;
        uint128 isolationModeTotalDebt;
    }

    constructor(address _asset, address _aToken) {
        asset = IERC20(_asset);
        reserveData.aTokenAddress = _aToken;
    }

    ReserveData public reserveData;

    function supply(
        address _asset,
        uint256 amount,
        address onBehalfOf,
        uint16
    ) external {
        require(_asset == address(asset), "Invalid asset");
        asset.transferFrom(msg.sender, address(this), amount);
        deposits[onBehalfOf] += amount;
    }

    function withdraw(
        address _asset,
        uint256 amount,
        address to
    ) external returns (uint256) {
        require(_asset == address(asset), "Invalid asset");
        deposits[msg.sender] -= amount;
        asset.transfer(to, amount);
        return amount;
    }

    function getReserveData(address) external view returns (ReserveData memory) {
        return reserveData;
    }
}

contract MockAToken is ERC20 {
    constructor() ERC20("Mock aToken", "aUSDC") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract LendingVaultTest is Test {
    LendingVault public vault;
    MockERC20 public asset;
    MockLendingPool public poolA;
    MockLendingPool public poolB;
    MockAToken public aTokenA;
    MockAToken public aTokenB;

    address public owner;
    address public user1;
    address public user2;
    address public callbackProxy;
    address public reactiveContract;

    function setUp() public {
        owner = address(this);
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        callbackProxy = makeAddr("callbackProxy");
        reactiveContract = makeAddr("reactiveContract");

        // Deploy mock tokens
        asset = new MockERC20();
        aTokenA = new MockAToken();
        aTokenB = new MockAToken();

        // Deploy mock lending pools
        poolA = new MockLendingPool(address(asset), address(aTokenA));
        poolB = new MockLendingPool(address(asset), address(aTokenB));

        // Deploy vault
        vault = new LendingVault(address(asset), callbackProxy);

        // Configure vault
        vault.addPool(address(poolA));
        vault.addPool(address(poolB));
        vault.setReactiveContract(reactiveContract);

        // Mint tokens to users
        asset.mint(user1, 10000e6);
        asset.mint(user2, 10000e6);
    }

    function testDeposit() public {
        uint256 depositAmount = 1000e6;

        vm.startPrank(user1);
        asset.approve(address(vault), depositAmount);
        uint256 shares = vault.deposit(depositAmount);
        vm.stopPrank();

        assertEq(shares, depositAmount, "Should receive 1:1 shares initially");
        assertEq(vault.shares(user1), depositAmount, "User shares should match");
        assertEq(vault.totalAssets(), depositAmount, "Total assets should match");
        assertEq(vault.totalShares(), depositAmount, "Total shares should match");
    }

    function testWithdraw() public {
        uint256 depositAmount = 1000e6;

        // User deposits
        vm.startPrank(user1);
        asset.approve(address(vault), depositAmount);
        uint256 shares = vault.deposit(depositAmount);

        // User withdraws
        uint256 assetsReturned = vault.withdraw(shares);
        vm.stopPrank();

        assertEq(assetsReturned, depositAmount, "Should receive all assets back");
        assertEq(vault.shares(user1), 0, "User shares should be zero");
        assertEq(vault.totalAssets(), 0, "Total assets should be zero");
    }

    function testMultipleDepositors() public {
        uint256 depositAmount1 = 1000e6;
        uint256 depositAmount2 = 2000e6;

        // User 1 deposits
        vm.startPrank(user1);
        asset.approve(address(vault), depositAmount1);
        vault.deposit(depositAmount1);
        vm.stopPrank();

        // User 2 deposits
        vm.startPrank(user2);
        asset.approve(address(vault), depositAmount2);
        vault.deposit(depositAmount2);
        vm.stopPrank();

        assertEq(vault.totalAssets(), depositAmount1 + depositAmount2, "Total assets should match");
        assertEq(vault.shareValue(user1), depositAmount1, "User1 share value should match");
        assertEq(vault.shareValue(user2), depositAmount2, "User2 share value should match");
    }

    function testRebalanceOnlyAuthorized() public {
        // Should revert for unauthorized caller
        vm.expectRevert("Not authorized");
        vm.prank(user1);
        vault.rebalance(0, 1, 100e6);
    }

    function testRebalanceAsOwner() public {
        uint256 depositAmount = 1000e6;

        // Give vault tokens
        asset.mint(address(vault), depositAmount);

        vm.startPrank(address(vault));
        asset.approve(address(poolA), depositAmount);
        poolA.supply(address(asset), depositAmount, address(vault), 0);
        vm.stopPrank();

        // Update allocation manually for testing (simulate that vault tracked this)
        vm.store(
            address(vault),
            bytes32(uint256(keccak256(abi.encode(uint256(0), uint256(1)))) + 2),
            bytes32(depositAmount)
        );

        // Rebalance as owner
        vault.rebalance(0, 1, 500e6);

        // Verify pool allocations changed
        uint256 allocationA = vault.getPoolAllocation(0);
        uint256 allocationB = vault.getPoolAllocation(1);

        assertEq(allocationA, 500e6, "Pool A allocation should be reduced");
        assertEq(allocationB, 500e6, "Pool B allocation should be increased");
    }

    function testCallbackFromProxy() public {
        uint256 depositAmount = 1000e6;

        // Give vault tokens
        asset.mint(address(vault), depositAmount);

        vm.startPrank(address(vault));
        asset.approve(address(poolA), depositAmount);
        vm.stopPrank();

        // Supply to pool A
        vm.prank(address(vault));
        poolA.supply(address(asset), depositAmount, address(vault), 0);

        // Update allocation manually
        vm.store(
            address(vault),
            bytes32(uint256(keccak256(abi.encode(uint256(0), uint256(1)))) + 2),
            bytes32(depositAmount)
        );

        // Encode rebalance payload
        bytes memory payload = abi.encode(uint256(0), uint256(1), uint256(500e6));

        // Call from callback proxy
        vm.prank(callbackProxy);
        vault.callback(payload);

        uint256 allocationA = vault.getPoolAllocation(0);
        uint256 allocationB = vault.getPoolAllocation(1);

        assertEq(allocationA, 500e6, "Pool A allocation should be reduced");
        assertEq(allocationB, 500e6, "Pool B allocation should be increased");
    }

    function testCannotDepositZero() public {
        vm.expectRevert("Cannot deposit 0");
        vm.prank(user1);
        vault.deposit(0);
    }

    function testCannotWithdrawZero() public {
        vm.expectRevert("Cannot withdraw 0");
        vm.prank(user1);
        vault.withdraw(0);
    }

    function testCannotWithdrawMoreThanOwned() public {
        vm.expectRevert("Insufficient shares");
        vm.prank(user1);
        vault.withdraw(100e6);
    }
}
