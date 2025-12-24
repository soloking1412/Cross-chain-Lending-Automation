// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {LendingVault} from "../src/LendingVault.sol";

contract DeployVault is Script {
    function run() external {
        address asset = vm.envAddress("ASSET_ADDRESS");
        address callbackProxy = vm.envAddress("CALLBACK_PROXY_ADDRESS");
        uint256 deployerPrivateKey = vm.envUint("SEPOLIA_PRIVATE_KEY");

        console.log("Deploying LendingVault...");
        console.log("Asset:", asset);
        console.log("Callback Proxy:", callbackProxy);

        vm.startBroadcast(deployerPrivateKey);
        LendingVault vault = new LendingVault(asset, callbackProxy);
        vm.stopBroadcast();

        console.log("Deployed at:", address(vault));
    }
}
