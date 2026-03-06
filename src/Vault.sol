// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ============================================================
// STEP 3: Vault Contract
// ============================================================
// The Vault is a simple "piggy bank" for a single ERC20 token.
//
// Responsibilities:
//   - Hold deposits of one specific ERC20 token
//   - Track how much each user has deposited
//   - Allow the Factory to add more liquidity later
//   - Report the total amount ever deposited (for the NFT)
//
// Each Vault is deployed by the Factory contract using CREATE2.
// The Vault does NOT handle NFT minting — that is the Factory's job.
//
// Why separate Vault from Factory?
//   Each token gets its own isolated Vault. This means USDC deposits
//   can never mix with DAI deposits. Clean, safe, and predictable.
// ============================================================

import "./IERC20.sol";

contract Vault {
    // --------------------------------------------------------
    // State Variables
    // --------------------------------------------------------

    // The ERC20 token this vault accepts. Set once at deployment,
    // never changed. We use `immutable` so it costs less gas to read.
    IERC20 public immutable token;

    // The Factory that deployed this Vault.
    // Only the Factory is allowed to call deposit() on this Vault.
    // This prevents random wallets from bypassing the Factory logic.
    address public immutable factory;

    // Tracks how many tokens each user has deposited into this vault.
    // Key: user wallet address → Value: token amount
    mapping(address => uint256) public balances;

    // The total amount of tokens ever deposited across all users.
    // This is used by the NFT contract to display the deposit amount.
    uint256 public totalDeposited;

    // --------------------------------------------------------
    // Events
    // --------------------------------------------------------

    // Emitted every time tokens are deposited into this vault.
    // Off-chain tools (like The Graph) can listen for these events.
    event Deposited(address indexed user, uint256 amount);

    // --------------------------------------------------------
    // Constructor
    // --------------------------------------------------------

    // The constructor runs once when the Vault is first deployed.
    // We store the token address and the factory address permanently.
    //
    // Why pass factory as a parameter instead of using msg.sender?
    // Because CREATE2 deployment happens inside the Factory, so
    // msg.sender during deployment IS the factory. We store it
    // explicitly to make the relationship clear in the code.
    constructor(address _token, address _factory) {
        // Cast the raw address into our IERC20 interface so we can
        // call token functions like .name(), .symbol(), .transferFrom()
        token = IERC20(_token);

        // Remember who deployed us so we can restrict access later
        factory = _factory;
    }

    // --------------------------------------------------------
    // Deposit Function
    // --------------------------------------------------------

    // Called by the Factory when a user deposits tokens.
    // The Factory has already pulled the tokens from the user's wallet
    // into itself, so here we just pull them from the Factory.
    //
    // Why restrict to only the Factory?
    // So that all deposit logic (event emission, NFT minting) lives
    // in one place — the Factory. If anyone could call this directly,
    // we'd need to duplicate all that logic here too.
    function deposit(address user, uint256 amount) external {
        // Only the Factory contract is allowed to call this function.
        // `msg.sender` is whoever called this function right now.
        require(msg.sender == factory, "Vault: only factory can deposit");

        // Make sure the deposit is greater than zero.
        // Depositing zero tokens would just waste gas.
        require(amount > 0, "Vault: amount must be > 0");

        // Pull the tokens from the Factory into this Vault.
        // By the time this is called, the Factory already holds the tokens
        // (it pulled them from the user using transferFrom earlier).
        bool success = token.transferFrom(factory, address(this), amount);
        require(success, "Vault: token transfer failed");

        // Record how much this specific user has deposited.
        // We add to their existing balance in case they deposit multiple times.
        balances[user] += amount;

        // Add this deposit to the running total for the whole vault.
        totalDeposited += amount;

        // Emit an event so the deposit can be tracked off-chain.
        emit Deposited(user, amount);
    }

    // --------------------------------------------------------
    // View Helpers
    // --------------------------------------------------------

    // Returns the token address as a plain address (not as IERC20).
    // Useful for the Factory and NFT contract when they need the address.
    function getToken() external view returns (address) {
        return address(token);
    }

    // Returns how many tokens this vault currently holds.
    // This should always equal totalDeposited (assuming no withdrawals).
    function getVaultBalance() external view returns (uint256) {
        return token.balanceOf(address(this));
    }
}
