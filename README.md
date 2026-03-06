# VaultFactory — Complete Beginner's Guide

A full Foundry project that deploys ERC20 token vaults using CREATE2,
mints on-chain SVG NFTs, and tests against a real Ethereum mainnet fork.

---

## Plain English Overview

### What does this project do?

Imagine a bank that creates a separate safe deposit box for every currency it accepts.
The first time you deposit US dollars, the bank builds a new box just for dollars
and gives you a certificate (an NFT) proving you opened it. If you deposit dollars
again later, or if someone else does, the money goes into that same box.
This project does exactly that — but on Ethereum, with ERC20 tokens.

### The three main contracts

**VaultFactory** — The front desk. This is the only contract users interact with
directly. When you call `deposit(tokenAddress, amount)`:

- If no vault exists for that token yet, it deploys one and mints you an NFT
- If a vault already exists, it routes your tokens there (no new NFT)

**Vault** — The safe deposit box. One Vault per ERC20 token.

- Holds the actual tokens in its own wallet address
- Tracks how much each user deposited (useful for future withdrawals)
- Only the Factory can deposit into it (security measure)

**VaultNFT** — The certificate. A hand-written ERC721 NFT contract with no external
dependencies. It stores the SVG image entirely on-chain — no IPFS, no server.

---

## Tools Used

**Foundry** is a Solidity development toolkit. It gives you:

- `forge` — compiles contracts, runs tests
- `cast` — command-line tool to read from / write to contracts
- `anvil` — a local testnet (like Hardhat's local node)
- Cheatcodes like `vm.prank` and `vm.deal` for testing

**Solidity 0.8.20** is the smart contract language. Version 0.8.x has built-in
overflow protection so you don't need SafeMath libraries.

**Mainnet Fork** — Foundry can "freeze" the state of Ethereum at a specific block
and let you run tests against it locally. This means you can interact with the real
USDC, DAI, and WETH contracts without spending any real ETH.

**CREATE2** — An EVM opcode that lets you deploy contracts to a predetermined address.
This makes vault addresses predictable: you can calculate a vault's address before
it even exists.

---

## Project Architecture

```
User Wallet
    │
    │ deposit(tokenAddress, amount)
    ▼
VaultFactory ──── CREATE2 ────► Vault (one per token)
    │                               │
    │ mint(user, vault, token, amt) │ holds ERC20 tokens
    ▼                               │ tracks user balances
VaultNFT                            │
    │                               │
    │ SVGGenerator.buildTokenURI()  │
    ▼                               │
On-chain SVG NFT           Token balance stored
(base64 JSON + SVG)        inside the Vault contract
```

### Flow for a first deposit:

1. User calls `token.approve(factory, amount)` on the ERC20 contract
2. User calls `factory.deposit(tokenAddress, amount)`
3. Factory calls `token.transferFrom(user, factory, amount)` — tokens land in Factory
4. Factory detects: no vault exists for this token
5. Factory uses CREATE2 to deploy a new Vault contract
6. Factory approves the new Vault to pull `amount` from Factory
7. Factory calls `vault.deposit(user, amount)` — tokens move Factory → Vault
8. Factory calls `nft.mint(user, vaultAddress, tokenAddress, amount)`
9. VaultNFT calls `SVGGenerator.buildTokenURI()` to generate the image
10. NFT is minted to the user with the on-chain SVG stored inside the contract

### Flow for an additional deposit:

Steps 1–3 are the same.
Step 4: Factory detects vault already exists → skips CREATE2
Steps 5–6: Same — approve vault, call vault.deposit()
Step 7: No NFT is minted (only vault creators get NFTs)

---

## Project Structure

```
vault-factory/
├── foundry.toml              ← Foundry configuration (fork URL, Solidity version)
├── .env.example              ← Copy to .env and add your RPC URL
├── .gitignore
│
├── src/
│   ├── IERC20.sol            ← Step 2: Minimal ERC20 interface
│   ├── Vault.sol             ← Step 3: Token vault (one per ERC20)
│   ├── SVGGenerator.sol      ← Step 6: On-chain SVG + base64 + tokenURI builder
│   ├── VaultNFT.sol          ← Step 5: Hand-written ERC721 NFT
│   └── VaultFactory.sol      ← Step 4/7/8: CREATE2 factory + orchestrator
│
├── test/
│   └── VaultFactory.t.sol    ← Step 9: Full test suite on a mainnet fork
│
└── script/
    └── Deploy.s.sol          ← Deployment script for real networks
```

---

## How CREATE2 Works (Explained Simply)

Normally when you deploy a contract, the address is:

```
address = keccak256(deployer_address + nonce)
```

The nonce changes every time you deploy, so the address is unpredictable.

CREATE2 replaces the nonce with a "salt" you choose yourself:

```
address = keccak256(0xff + deployer_address + salt + keccak256(bytecode))
```

Since `deployer_address`, `salt`, and `bytecode` are all known in advance,
you can calculate the address BEFORE deploying. This means:

- Each token (e.g. USDC at address `0xA0b86...`) always gets the same vault address
- No two tokens can ever deploy to the same vault address (because the salt differs)
- You can verify determinism in tests by comparing predicted vs actual addresses

In our factory, the salt is simply the token address cast to bytes32:

```solidity
bytes32 salt = bytes32(uint256(uint160(tokenAddress)));
```

---

## How the NFT and SVG Work

### SVG (Scalable Vector Graphics)

SVG is an image format written in plain text (XML). Because it's text, Solidity
can build it using string concatenation. Here's a simplified version of what
the SVG template looks like:

```xml
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 200">
  <rect width="300" height="200" fill="#0f0c29"/>
  <text x="20" y="80" font-size="36" fill="white">USDC</text>
  <text x="20" y="102" fill="#00d2ff">USD Coin</text>
  <text x="20" y="155" fill="white">1000000</text>
  <text x="20" y="186" fill="grey">vault: 0x1234...abcd</text>
</svg>
```

All of this is assembled inside `SVGGenerator.buildSVG()` using `abi.encodePacked()`.

### Base64 Encoding

Browsers can't display raw SVG text inside a JSON field. We convert the SVG
to a base64-encoded string, which can travel safely inside a `data:` URI:

```
data:image/svg+xml;base64,PHN2ZyB4bWxucz0i...
```

The `SVGGenerator.base64Encode()` function handles this conversion in pure Solidity.

### ERC721 tokenURI

The ERC721 standard defines a `tokenURI(tokenId)` function that returns a URL
pointing to the NFT's metadata JSON. Normally this URL is an IPFS or HTTPS link.

In our project, the entire JSON object is base64-encoded and returned as a data URI:

```
data:application/json;base64,eyJuYW1lIjoiVmF1bHQ...
```

When decoded, this JSON looks like:

```json
{
  "name": "Vault: USDC",
  "description": "On-chain vault NFT for USD Coin (USDC)...",
  "image": "data:image/svg+xml;base64,PHN2Zy..."
}
```

No IPFS. No server. No external calls. Everything lives on-chain forever.

---

## Setup Instructions

### Step 1: Install Foundry

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

### Step 2: Create the project

```bash
forge init vault-factory
cd vault-factory
```

### Step 3: Copy all contract files into src/, test/, script/

See the file structure above.

### Step 4: Install forge-std (test helpers)

```bash
forge install foundry-rs/forge-std
```

### Step 5: Set up your RPC URL

```bash
cp .env.example .env
# Edit .env and add your Alchemy or Infura mainnet URL
```

Get a free RPC URL from:

- https://www.alchemy.com (Alchemy — recommended)
- https://www.infura.io (Infura)

### Step 6: Run the tests on a mainnet fork

```bash
source .env
forge test --fork-url $ETH_RPC_URL --fork-block-number 19000000 -vv
```

Flags explained:

- `--fork-url` — the RPC endpoint to fork from
- `--fork-block-number` — pin to a specific block for reproducible tests
- `-vv` — verbose output (shows console.log messages)

### Step 7: Run a specific test

```bash
forge test --fork-url $ETH_RPC_URL --fork-block-number 19000000 \
  --match-test test_firstDepositCreatesVault -vvv
```

### Step 8: Build without running tests

```bash
forge build
```

---

## Understanding the Mainnet Fork

When you run tests with `--fork-url`, Foundry:

1. **Fetches state lazily** — it only downloads contract storage slots as your
   tests actually access them. It doesn't download the whole chain.

2. **Caches the fork** — subsequent runs reuse the cache (stored in `~/.foundry/cache`),
   so tests run faster after the first time.

3. **Allows cheatcodes** — `vm.prank(address)` makes the next call come from that
   address. We use this to impersonate "whale" wallets (wallets with huge token balances)
   so we can give our test users tokens to deposit.

4. **Pins a block number** — `--fork-block-number 19000000` ensures every run
   sees the same state. Without pinning, the block advances and tests might break
   if a whale's balance changes or a contract gets upgraded.

### The whale technique

Mainnet has wallets holding millions of USDC. We don't need a faucet because
we can pretend to BE that wallet for one transaction:

```solidity
vm.startPrank(USDC_WHALE);           // "become" the whale
IERC20(USDC).transfer(alice, 10_000 * 1e6); // whale sends to alice
vm.stopPrank();                       // stop being the whale
```

---

## Getting the minted NFT online

1. Run

```bash
forge test --fork-url $ETH_RPC_URL --fork-block-number 19000000 \
  --match-test test_nftMintedOnVaultCreation -vvv
```

2. Copy the result starting from `data:

```bash
data:application/json;base64,---till end
```

3. Open browser tab and paste the chunk code and hit the `return` key
   NB: This will translate the chunk code to a readable JSON code

4. Copy the JSON code and paste in another browser tab, then hit `return` key
   HINT: This will finaly reveal an online NFT image

---

## Common Questions

**Q: Why does the Factory hold tokens temporarily before sending them to the Vault?**

The ERC20 `transferFrom` pattern requires the recipient to be known at approval time.
The user approves the Factory (a known address). The Factory then approves the Vault
(which may not exist yet when the user signs). The two-step transfer is the cleanest
way to handle this without requiring users to approve an undeployed address.

**Q: Why does the Vault restrict deposits to only the Factory?**

If anyone could call `vault.deposit()` directly, the NFT minting logic in the Factory
could be bypassed. Centralizing deposit control in the Factory ensures all deposits
are properly tracked and NFTs are always minted for new vaults.

**Q: Why is there no withdrawal function?**

This project is intentionally minimal to focus on vault creation, CREATE2, and NFT minting.
Adding withdrawals would require additional access control (only the depositor can
withdraw their portion) and a mechanism to burn or update the NFT. This is left as
a natural extension exercise.

**Q: Can two users create a vault for the same token simultaneously?**

No. The second caller's `deposit()` call will find `vaults[tokenAddress] != address(0)`
(because the first call already registered the vault), so it will go down the
"add liquidity" path instead of trying to deploy a second vault.

---

## Gas Notes

- `SVGGenerator` is a library, so its functions are inlined into the calling contract
  at compile time — no external call overhead.
- `immutable` variables (like `token` and `factory` in Vault) are stored in contract
  bytecode rather than storage slots, making reads cheaper than regular `public` variables.
- `base64Encode` is the most gas-intensive operation because it loops over every byte
  of the SVG. For large SVGs, this cost grows linearly. The current SVG template is
  ~600 bytes, which is manageable.

---

## Next Steps / Extensions

Here are some ideas if you want to keep learning:

1. **Add withdrawals** — let users withdraw their proportion of the vault
2. **Update the NFT** — when liquidity is added, update the SVG to show the new total
3. **Add vault ownership** — let the vault creator transfer ownership rights
4. **Add a fee** — take a small percentage on deposits and send it to a treasury
5. **Multi-token vaults** — use CREATE2 with a different salt to allow multiple vaults per token
6. **Timelock** — prevent withdrawals for a set period after deposit
