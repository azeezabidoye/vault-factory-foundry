// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ============================================================
// STEP 4 & 7 & 8: Factory Contract with CREATE2
// ============================================================
// The Factory is the central controller of this project.
//
// Responsibilities:
//   1. Accept ERC20 token deposits from users
//   2. Deploy a new Vault using CREATE2 if none exists for that token
//   3. Route tokens into the correct Vault
//   4. Mint an NFT to the depositor when a new vault is created
//   5. Allow additional deposits (adding liquidity) to existing vaults
//
// What is CREATE2?
//   Normally, when you deploy a contract, the address it gets is
//   determined by your address and your nonce (a counter). This means
//   you can't know the address before deploying.
//
//   CREATE2 is different: the address is determined by:
//     - A "salt" (a bytes32 value you choose)
//     - The bytecode of the contract being deployed
//     - The address of the deployer (this Factory)
//
//   This means you can CALCULATE the vault address for any token
//   BEFORE it is deployed. This is very powerful for:
//     - Letting users send tokens to a vault before it exists
//     - Ensuring each token only ever has one vault
//     - Building predictable systems
//
// CREATE2 Formula:
//   address = keccak256(0xff ++ deployerAddress ++ salt ++ keccak256(bytecode))
// ============================================================

import "./Vault.sol";
import "./VaultNFT.sol";
import "./IERC20.sol";

contract VaultFactory {
    // --------------------------------------------------------
    // State Variables
    // --------------------------------------------------------

    // Reference to our NFT contract.
    // We call nft.mint() whenever a new vault is created.
    VaultNFT public immutable nft;

    // Maps each ERC20 token address → its deployed Vault address.
    // If the vault hasn't been created yet, the value is address(0).
    mapping(address => address) public vaults;

    // --------------------------------------------------------
    // Events
    // --------------------------------------------------------

    // Emitted when a brand new vault is deployed for a token.
    // Includes the vault address, token, creator, initial deposit, and NFT id.
    event VaultCreated(
        address indexed vaultAddress,
        address indexed token,
        address indexed creator,
        uint256 initialDeposit,
        uint256 nftTokenId
    );

    // Emitted when tokens are added to an existing vault.
    event LiquidityAdded(
        address indexed vaultAddress,
        address indexed token,
        address indexed depositor,
        uint256 amount
    );

    // --------------------------------------------------------
    // Constructor
    // --------------------------------------------------------

    // When the Factory is deployed, it immediately deploys the NFT
    // contract and stores a reference to it.
    //
    // We pass `address(this)` to VaultNFT so it knows only THIS
    // factory is allowed to mint.
    constructor() {
        nft = new VaultNFT(address(this));
    }

    // --------------------------------------------------------
    // Step 8: Deposit Function (Create or Add Liquidity)
    // --------------------------------------------------------
    // This is the main entry point for users.
    //
    // If no vault exists for the given token → deploy one + mint NFT.
    // If a vault already exists → just deposit more tokens into it.
    //
    // Before calling this, users must call:
    //   token.approve(factoryAddress, amount)
    // on the ERC20 contract, so the Factory can pull their tokens.
    function deposit(address tokenAddress, uint256 amount) external {
        // Make sure the user isn't trying to deposit a zero-address token
        require(tokenAddress != address(0), "Factory: invalid token address");

        // Make sure the deposit amount is positive
        require(amount > 0, "Factory: amount must be > 0");

        // Wrap the raw address in our IERC20 interface so we can call
        // ERC20 functions like transferFrom()
        IERC20 token = IERC20(tokenAddress);

        // Pull the tokens from the user's wallet into THIS factory contract.
        // This works because the user approved us to spend their tokens.
        // After this call, the Factory holds the tokens temporarily.
        bool pulled = token.transferFrom(msg.sender, address(this), amount);
        require(pulled, "Factory: failed to pull tokens from user");

        // Now approve the Vault to pull those tokens from us.
        // We do this BEFORE depositing so the Vault's transferFrom works.
        // (We'll approve the correct vault address — either existing or about to be created)

        // Check if a vault already exists for this token
        address existingVault = vaults[tokenAddress];

        if (existingVault == address(0)) {
            // ------------------------------------------------
            // No vault exists yet → deploy one using CREATE2
            // ------------------------------------------------
            _createVaultAndMintNFT(tokenAddress, amount);
        } else {
            // ------------------------------------------------
            // Vault already exists → add liquidity to it
            // ------------------------------------------------
            _addLiquidity(tokenAddress, existingVault, amount);
        }
    }

    // --------------------------------------------------------
    // Internal: Create Vault + Mint NFT (Step 4 & 7)
    // --------------------------------------------------------
    // This function:
    //   1. Computes the CREATE2 salt from the token address
    //   2. Deploys a new Vault using CREATE2
    //   3. Approves the vault to pull tokens from the Factory
    //   4. Calls vault.deposit() to move the tokens in
    //   5. Mints an NFT to the user
    //   6. Records the vault in our mapping
    function _createVaultAndMintNFT(address tokenAddress, uint256 amount) internal {
        // --- CREATE2 Salt ---
        // The salt is a bytes32 value that, combined with the bytecode,
        // determines the vault's address. We use the token address as the
        // salt. This means each token always maps to the same vault address.
        bytes32 salt = bytes32(uint256(uint160(tokenAddress)));

        // --- Deploy with CREATE2 ---
        // We encode the constructor arguments with the bytecode.
        // type(Vault).creationCode is the raw bytecode of the Vault contract.
        bytes memory bytecode = abi.encodePacked(
            type(Vault).creationCode,
            abi.encode(tokenAddress, address(this))
        );

        // This is the CREATE2 assembly.
        // We call the low-level `create2` opcode directly.
        // Parameters:
        //   value    = 0 (no ETH sent to the new contract)
        //   offset   = start of bytecode in memory
        //   size     = length of bytecode
        //   salt     = our deterministic salt
        address vaultAddress;
        assembly {
            vaultAddress := create2(
                0,                // value (ETH to send): 0
                add(bytecode, 32),// memory offset: skip the length prefix
                mload(bytecode),  // bytecode length
                salt              // our salt
            )
        }

        // create2 returns address(0) if deployment failed
        require(vaultAddress != address(0), "Factory: CREATE2 deployment failed");

        // --- Approve and Deposit ---
        // Allow the new Vault to pull `amount` tokens from this Factory.
        // The Vault will call token.transferFrom(factory, vault, amount)
        IERC20(tokenAddress).approve(vaultAddress, amount);

        // Now call deposit on the Vault. This moves tokens from Factory → Vault
        // and records the user's balance inside the Vault.
        Vault(vaultAddress).deposit(msg.sender, amount);

        // --- Mint NFT ---
        // Mint an NFT to the user who created this vault.
        // The NFT contains an on-chain SVG showing the vault details.
        uint256 tokenId = nft.mint(msg.sender, vaultAddress, tokenAddress, amount);

        // --- Record the vault ---
        // Store the vault address so future deposits can find it.
        vaults[tokenAddress] = vaultAddress;

        // Emit an event so this creation can be tracked off-chain
        emit VaultCreated(vaultAddress, tokenAddress, msg.sender, amount, tokenId);
    }

    // --------------------------------------------------------
    // Internal: Add Liquidity to Existing Vault (Step 8)
    // --------------------------------------------------------
    // The vault already exists. We just:
    //   1. Approve the vault to pull from Factory
    //   2. Call vault.deposit()
    function _addLiquidity(address tokenAddress, address vaultAddress, uint256 amount) internal {
        // Approve the vault to pull the tokens from this Factory
        IERC20(tokenAddress).approve(vaultAddress, amount);

        // Deposit into the existing vault
        // The vault will record this as a deposit from msg.sender
        Vault(vaultAddress).deposit(msg.sender, amount);

        emit LiquidityAdded(vaultAddress, tokenAddress, msg.sender, amount);
    }

    // --------------------------------------------------------
    // Utility: Compute Vault Address Before Deployment
    // --------------------------------------------------------
    // Because we use CREATE2, we can predict EXACTLY what address a
    // vault will have for any given token — even before deploying it.
    //
    // This is useful for:
    //   - Front-ends that want to show users their vault address in advance
    //   - Tests that want to verify the deployed address matches the prediction
    //
    // This mirrors the calculation the EVM performs internally during CREATE2.
    function computeVaultAddress(address tokenAddress) external view returns (address) {
        bytes32 salt = bytes32(uint256(uint160(tokenAddress)));

        bytes memory bytecode = abi.encodePacked(
            type(Vault).creationCode,
            abi.encode(tokenAddress, address(this))
        );

        // keccak256 of the bytecode
        bytes32 bytecodeHash = keccak256(bytecode);

        // The CREATE2 address formula:
        // address = last 20 bytes of keccak256(0xff ++ deployer ++ salt ++ keccak256(bytecode))
        bytes32 hash = keccak256(
            abi.encodePacked(
                bytes1(0xff),      // CREATE2 prefix — always 0xff
                address(this),     // deployer address (this Factory)
                salt,              // our salt
                bytecodeHash       // hash of the contract bytecode
            )
        );

        // Take the last 20 bytes of the hash and cast to address
        return address(uint160(uint256(hash)));
    }
}
