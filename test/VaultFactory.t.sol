// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ============================================================
// STEP 9: Testing with a Mainnet Fork
// ============================================================
// Foundry's test framework lets us fork Ethereum mainnet and interact
// with real deployed contracts (like USDC and DAI) without spending
// real ETH or waiting for transactions to confirm.
//
// How does a mainnet fork work?
//   When you run `forge test --fork-url <RPC_URL>`, Foundry:
//   1. Downloads the state of Ethereum at a specific block number
//   2. Runs your tests against that snapshot locally
//   3. Any contract calls (like USDC.balanceOf) return real mainnet data
//
// The magic trick for getting tokens:
//   We use `vm.deal` and `vm.prank` (Foundry "cheatcodes") to:
//   - Impersonate whale wallets that hold lots of USDC/DAI
//   - Transfer tokens to our test wallets
//   This lets us test without needing a faucet.
// ============================================================

// Foundry's Test base contract gives us:
//   - assertEq, assertTrue, assertGt for assertions
//   - vm.prank, vm.deal, vm.startPrank for cheatcodes
//   - console.log for debug output
import "forge-std/Test.sol";
import "forge-std/console.sol";

import "../src/VaultFactory.sol";
import "../src/Vault.sol";
import "../src/VaultNFT.sol";
import "../src/IERC20.sol";

contract VaultFactoryTest is Test {
    // --------------------------------------------------------
    // Real Mainnet Addresses
    // --------------------------------------------------------
    // These are the actual deployed addresses of tokens on Ethereum mainnet.
    // Because we're forking, these contracts are available to us.

    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant DAI = 0x6B175474E89094C44Da98b954EedeAC495271d0F;
    address constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;

    // These are real wallet addresses that hold large amounts of tokens on mainnet.
    // We'll impersonate them using vm.prank to give our test users tokens.
    address constant USDC_WHALE = 0x47ac0Fb4F2D84898e4D9E7b4DaB3C24507a6D503;
    address constant DAI_WHALE = 0x16B34Ce9A6a6F7FC2DD25Ba59bf7308E7B38E186;
    address constant WETH_WHALE = 0xf584F8728B874a6a5c7A8d4d387C9aae9172D621;

    // --------------------------------------------------------
    // Test Contracts and Users
    // --------------------------------------------------------

    VaultFactory public factory; // Our deployed Factory
    VaultNFT public nft; // The NFT contract (deployed by Factory)

    address public alice = address(0xA11CE); // Test user 1
    address public bob = address(0xB0B); // Test user 2

    // --------------------------------------------------------
    // setUp() — runs before every test function
    // --------------------------------------------------------
    // This is like a constructor for tests. It deploys our contracts
    // and sets up the environment.
    function setUp() public {
        // Deploy the Factory. The Factory deploys the NFT in its constructor.
        factory = new VaultFactory();

        // Get the NFT contract address from the factory
        nft = factory.nft();

        // Fund alice and bob with real USDC from the whale wallet
        // Step 1: Impersonate the whale (as if we ARE the whale)
        vm.startPrank(USDC_WHALE);

        // Step 2: Transfer 10,000 USDC to alice (USDC has 6 decimals)
        IERC20(USDC).transfer(alice, 10_000 * 1e6);

        // Step 3: Transfer 5,000 USDC to bob
        IERC20(USDC).transfer(bob, 5_000 * 1e6);

        // Step 4: Stop impersonating the whale
        vm.stopPrank();

        // Fund alice with DAI from the DAI whale
        vm.prank(DAI_WHALE);
        IERC20(DAI).transfer(alice, 10_000 ether); // DAI has 18 decimals

        // Fund alice with WETH from the WETH whale
        vm.prank(WETH_WHALE);
        IERC20(WETH).transfer(alice, 5 ether);

        // Confirm our setup worked
        assertGt(IERC20(USDC).balanceOf(alice), 0, "alice should have USDC");
        assertGt(IERC20(DAI).balanceOf(alice), 0, "alice should have DAI");
    }

    // --------------------------------------------------------
    // Test 1: CREATE2 Address Prediction
    // --------------------------------------------------------
    // Before deploying, we compute the expected vault address.
    // After deploying, we verify the actual address matches.
    // This proves CREATE2 determinism works correctly.
    function test_computeVaultAddress() public {
        // Ask the factory what address the USDC vault will have
        address predicted = factory.computeVaultAddress(USDC);

        // The vault doesn't exist yet
        assertEq(
            factory.vaults(USDC),
            address(0),
            "vault should not exist yet"
        );

        // Deposit USDC as alice to trigger vault creation
        vm.startPrank(alice);
        IERC20(USDC).approve(address(factory), 1000 * 1e6);
        factory.deposit(USDC, 1000 * 1e6);
        vm.stopPrank();

        // Get the actual deployed vault address
        address actual = factory.vaults(USDC);

        // They must match — this is the whole point of CREATE2
        assertEq(
            actual,
            predicted,
            "CREATE2 predicted address should match actual"
        );

        console.log("Predicted vault address:", predicted);
        console.log("Actual vault address:   ", actual);
    }

    // --------------------------------------------------------
    // Test 2: First USDC Deposit Creates a Vault
    // --------------------------------------------------------
    function test_firstDepositCreatesVault() public {
        uint256 depositAmount = 500 * 1e6; // 500 USDC

        // Before: no vault exists for USDC
        assertEq(factory.vaults(USDC), address(0));

        vm.startPrank(alice);

        // Alice approves the factory to spend her USDC
        IERC20(USDC).approve(address(factory), depositAmount);

        // Alice deposits — this should deploy a new vault
        factory.deposit(USDC, depositAmount);

        vm.stopPrank();

        // After: a vault now exists for USDC
        address vaultAddr = factory.vaults(USDC);
        assertTrue(vaultAddr != address(0), "vault should be deployed");

        // The vault should hold the deposited amount
        Vault vault = Vault(vaultAddr);
        assertEq(
            vault.totalDeposited(),
            depositAmount,
            "vault total should match deposit"
        );

        // Alice's balance in the vault should reflect her deposit
        assertEq(
            vault.balances(alice),
            depositAmount,
            "alice balance in vault should match"
        );

        console.log("USDC vault deployed at:", vaultAddr);
        console.log("Total deposited:", vault.totalDeposited());
    }

    // --------------------------------------------------------
    // Test 3: NFT Is Minted on Vault Creation
    // --------------------------------------------------------
    function test_nftMintedOnVaultCreation() public {
        // Alice had no NFTs before
        assertEq(nft.balanceOf(alice), 0);

        vm.startPrank(alice);
        IERC20(USDC).approve(address(factory), 1000 * 1e6);
        factory.deposit(USDC, 1000 * 1e6);
        vm.stopPrank();

        // Alice now owns 1 NFT
        assertEq(nft.balanceOf(alice), 1, "alice should own 1 NFT");

        // Alice owns token ID 0
        assertEq(nft.ownerOf(0), alice, "alice should be owner of token 0");

        // The tokenURI should be a non-empty data URI
        string memory uri = nft.tokenURI(0);
        assertTrue(bytes(uri).length > 0, "tokenURI should not be empty");

        // Should start with "data:application/json;base64,"
        bytes memory uriBytes = bytes(uri);
        bytes memory prefix = bytes("data:application/json;base64,");
        for (uint i = 0; i < prefix.length; i++) {
            assertEq(
                uriBytes[i],
                prefix[i],
                "tokenURI should have correct prefix"
            );
        }

        console.log("NFT minted. tokenURI length:", bytes(uri).length);
        console.log("NFT minted. tokenURI here:", uri);
    }

    // --------------------------------------------------------
    // Test 4: Second Deposit Adds Liquidity (No New Vault)
    // --------------------------------------------------------
    function test_secondDepositAddsLiquidity() public {
        uint256 first = 300 * 1e6;
        uint256 second = 200 * 1e6;

        // Alice makes first deposit → creates vault + mints NFT
        vm.startPrank(alice);
        IERC20(USDC).approve(address(factory), first + second);
        factory.deposit(USDC, first);
        vm.stopPrank();

        address vaultAddr = factory.vaults(USDC);
        assertEq(nft.balanceOf(alice), 1, "1 NFT after first deposit");

        // Bob makes a deposit into the same vault
        vm.startPrank(bob);
        IERC20(USDC).approve(address(factory), second);
        factory.deposit(USDC, second);
        vm.stopPrank();

        // Still only 1 vault for USDC
        assertEq(
            factory.vaults(USDC),
            vaultAddr,
            "vault address should not change"
        );

        // Bob should NOT get an NFT (only vault creators do)
        assertEq(
            nft.balanceOf(bob),
            0,
            "bob should not receive NFT for adding liquidity"
        );

        // Vault total should be sum of both deposits
        Vault vault = Vault(vaultAddr);
        assertEq(
            vault.totalDeposited(),
            first + second,
            "total should be sum of deposits"
        );

        // Each user's individual balance is tracked correctly
        assertEq(
            vault.balances(alice),
            first,
            "alice balance should be first deposit"
        );
        assertEq(
            vault.balances(bob),
            second,
            "bob balance should be second deposit"
        );

        console.log("Alice balance in vault:", vault.balances(alice));
        console.log("Bob balance in vault:", vault.balances(bob));
        console.log("Total in vault:", vault.totalDeposited());
    }

    // --------------------------------------------------------
    // Test 5: Multiple Tokens → Multiple Separate Vaults
    // --------------------------------------------------------
    function test_multipleTokensGetSeparateVaults() public {
        vm.startPrank(alice);

        // Deposit USDC
        IERC20(USDC).approve(address(factory), 1000 * 1e6);
        factory.deposit(USDC, 1000 * 1e6);

        // Deposit DAI
        IERC20(DAI).approve(address(factory), 1000 ether);
        factory.deposit(DAI, 1000 ether);

        // Deposit WETH
        IERC20(WETH).approve(address(factory), 1 ether);
        factory.deposit(WETH, 1 ether);

        vm.stopPrank();

        address usdcVault = factory.vaults(USDC);
        address daiVault = factory.vaults(DAI);
        address wethVault = factory.vaults(WETH);

        // All three vaults must be different addresses
        assertTrue(usdcVault != address(0), "USDC vault exists");
        assertTrue(daiVault != address(0), "DAI vault exists");
        assertTrue(wethVault != address(0), "WETH vault exists");
        assertTrue(usdcVault != daiVault, "USDC and DAI vaults are different");
        assertTrue(daiVault != wethVault, "DAI and WETH vaults are different");

        // Alice owns 3 NFTs — one per vault created
        assertEq(nft.balanceOf(alice), 3, "alice should own 3 NFTs");

        console.log("USDC vault:", usdcVault);
        console.log("DAI vault: ", daiVault);
        console.log("WETH vault:", wethVault);
    }

    // --------------------------------------------------------
    // Test 6: Direct Vault Access Is Blocked
    // --------------------------------------------------------
    // Users should never be able to call vault.deposit() directly.
    // It must always go through the Factory.
    function test_directVaultDepositReverts() public {
        // Create the vault first
        vm.startPrank(alice);
        IERC20(USDC).approve(address(factory), 1000 * 1e6);
        factory.deposit(USDC, 1000 * 1e6);
        vm.stopPrank();

        address vaultAddr = factory.vaults(USDC);
        Vault vault = Vault(vaultAddr);

        // Now try to call deposit() directly as alice — this should revert
        vm.prank(alice);
        vm.expectRevert("Vault: only factory can deposit");
        vault.deposit(alice, 500 * 1e6);
    }

    // --------------------------------------------------------
    // Test 7: Verify Vault Holds Real Token Balance
    // --------------------------------------------------------
    function test_vaultHoldsActualTokens() public {
        uint256 amount = 2000 * 1e6; // 2000 USDC

        vm.startPrank(alice);
        IERC20(USDC).approve(address(factory), amount);
        factory.deposit(USDC, amount);
        vm.stopPrank();

        address vaultAddr = factory.vaults(USDC);

        // Check the USDC contract directly — the vault should have the tokens
        uint256 vaultBalance = IERC20(USDC).balanceOf(vaultAddr);
        assertEq(vaultBalance, amount, "vault should hold deposited USDC");

        console.log("Vault USDC balance on mainnet fork:", vaultBalance);
    }

    // --------------------------------------------------------
    // Test 8: Zero Amount Deposit Reverts
    // --------------------------------------------------------
    function test_zeroDepositReverts() public {
        vm.prank(alice);
        vm.expectRevert("Factory: amount must be > 0");
        factory.deposit(USDC, 0);
    }
}
