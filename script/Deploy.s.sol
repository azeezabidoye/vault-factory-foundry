// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ============================================================
// Deployment Script
// ============================================================
// Foundry scripts use the `Script` base contract instead of `Test`.
// They are designed for deploying contracts to real networks.
//
// Run with:
//   forge script script/Deploy.s.sol --rpc-url <URL> --broadcast
// ============================================================

import "forge-std/Script.sol";
import "../src/VaultFactory.sol";

contract DeployScript is Script {
    function run() external {
        // vm.startBroadcast() tells Foundry that all transactions
        // between here and stopBroadcast() should be sent to the network.
        // The private key used comes from --private-key flag or .env file.
        vm.startBroadcast();

        // Deploy the Factory (this also deploys the NFT inside the constructor)
        VaultFactory factory = new VaultFactory();

        vm.stopBroadcast();

        // Log the deployed addresses for your records
        console.log("VaultFactory deployed at:", address(factory));
        console.log("VaultNFT deployed at:    ", address(factory.nft()));
    }
}
