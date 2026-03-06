// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ============================================================
// STEP 2: ERC20 Interface
// ============================================================
// An interface tells Solidity what functions exist on an external
// contract, without needing to import that contract's full code.
//
// ERC20 is the standard for fungible tokens (USDC, DAI, WETH, etc.).
// We only declare the functions our contracts actually need to call.
// This keeps things minimal and beginner-friendly.
// ============================================================

interface IERC20 {
    // Returns the full name of the token, e.g. "USD Coin"
    function name() external view returns (string memory);

    // Returns the short ticker symbol, e.g. "USDC"
    function symbol() external view returns (string memory);

    // Returns how many decimal places the token uses.
    // USDC uses 6, DAI and WETH use 18.
    function decimals() external view returns (uint8);

    // Returns how many tokens a given address currently holds.
    function balanceOf(address account) external view returns (uint256);

    // Moves `amount` tokens from the caller's wallet to `to`.
    // Returns true if successful.
    function transfer(address to, uint256 amount) external returns (bool);

    // Moves tokens on behalf of someone else, as long as that person
    // has previously called approve() to give us permission.
    // This is how the Factory pulls tokens from the user's wallet.
    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool);

    // Gives `spender` permission to move up to `amount` of your tokens.
    // Users must call this on the token contract before depositing.
    function approve(address spender, uint256 amount) external returns (bool);
}
