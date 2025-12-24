// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {LendingMonitor} from "../src/LendingMonitor.sol";

contract DeployMonitor is Script {
    function run() external {
        address reactiveService = vm.envAddress("REACTIVE_SERVICE_ADDRESS");
        uint256 originChainId = vm.envUint("ORIGIN_CHAIN_ID");
        uint256 yieldThreshold = vm.envOr("YIELD_THRESHOLD_BPS", uint256(200));
        uint256 deployerPrivateKey = vm.envUint("REACTIVE_PRIVATE_KEY");

        console.log("Deploying LendingMonitor...");
        console.log("Service:", reactiveService);
        console.log("Chain:", originChainId);
        console.log("Threshold:", yieldThreshold, "bps");

        vm.startBroadcast(deployerPrivateKey);
        LendingMonitor monitor = new LendingMonitor(reactiveService, originChainId, yieldThreshold);
        vm.stopBroadcast();

        console.log("Deployed at:", address(monitor));
    }
}
