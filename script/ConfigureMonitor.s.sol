// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {LendingMonitor} from "../src/LendingMonitor.sol";

contract ConfigureMonitor is Script {
    function run() external {
        address monitorAddress = vm.envAddress("MONITOR_ADDRESS");
        address vaultAddress = vm.envAddress("VAULT_ADDRESS");
        address poolA = vm.envAddress("POOL_A_ADDRESS");
        address poolB = vm.envAddress("POOL_B_ADDRESS");
        address assetAddress = vm.envAddress("ASSET_ADDRESS");
        uint256 deployerPrivateKey = vm.envUint("REACTIVE_PRIVATE_KEY");

        console.log("Configuring monitor:", monitorAddress);

        vm.startBroadcast(deployerPrivateKey);
        LendingMonitor monitor = LendingMonitor(monitorAddress);

        monitor.setVaultAddress(vaultAddress);
        monitor.addPoolMonitor(poolA, assetAddress);
        monitor.addPoolMonitor(poolB, assetAddress);

        vm.stopBroadcast();

        console.log("Configuration complete");
    }
}
