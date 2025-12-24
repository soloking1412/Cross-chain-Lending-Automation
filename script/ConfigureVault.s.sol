// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {LendingVault} from "../src/LendingVault.sol";

contract ConfigureVault is Script {
    function run() external {
        address vaultAddress = vm.envAddress("VAULT_ADDRESS");
        address poolA = vm.envAddress("POOL_A_ADDRESS");
        address poolB = vm.envAddress("POOL_B_ADDRESS");
        address monitorAddress = vm.envAddress("MONITOR_ADDRESS");
        uint256 deployerPrivateKey = vm.envUint("SEPOLIA_PRIVATE_KEY");

        console.log("Configuring vault:", vaultAddress);

        vm.startBroadcast(deployerPrivateKey);
        LendingVault vault = LendingVault(vaultAddress);

        vault.addPool(poolA);
        vault.addPool(poolB);
        vault.setReactiveContract(monitorAddress);

        vm.stopBroadcast();

        console.log("Configuration complete");
    }
}
