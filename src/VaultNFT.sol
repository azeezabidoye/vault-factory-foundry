// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ============================================================
// STEP 5: NFT Contract (ERC721)
// ============================================================
// This contract implements a minimal ERC721 NFT (non-fungible token).
//
// Each NFT represents one vault creation event. The NFT is minted
// by the Factory when a new Vault is deployed.
//
// Why a custom ERC721 instead of importing OpenZeppelin?
//   To keep this project beginner-friendly and dependency-free.
//   Understanding a hand-written ERC721 teaches you more than
//   inheriting from a library. This implementation is minimal
//   but fully functional.
//
// What does this contract store?
//   - Who owns each NFT (tokenId → owner)
//   - Which vault each NFT represents (tokenId → vault address)
//   - The on-chain SVG metadata for each NFT (tokenId → tokenURI)
// ============================================================

import "./SVGGenerator.sol";
import "./IERC20.sol";

contract VaultNFT {
    using SVGGenerator for *;

    // --------------------------------------------------------
    // ERC721 Standard Events
    // --------------------------------------------------------
    // These events are required by the ERC721 standard.
    // Wallets and marketplaces listen for Transfer events to track ownership.

    // Emitted whenever an NFT is transferred (including minting)
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);

    // Emitted when an owner approves someone to transfer their NFT
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);

    // --------------------------------------------------------
    // State Variables
    // --------------------------------------------------------

    // Human-readable name for this NFT collection
    string public name = "VaultFactory NFT";

    // Short ticker for this NFT collection
    string public symbol = "VNFT";

    // The Factory contract that is allowed to mint NFTs.
    // Only the Factory calls mint() — everyone else is blocked.
    address public immutable factory;

    // Counter for generating unique token IDs.
    // Starts at 0, increments by 1 with each mint.
    uint256 public nextTokenId;

    // Maps each tokenId to its owner's address
    mapping(uint256 => address) private _owners;

    // Maps each owner to how many NFTs they hold
    mapping(address => uint256) private _balances;

    // Maps each tokenId to an approved spender (for marketplace transfers)
    mapping(uint256 => address) private _tokenApprovals;

    // Stores the full on-chain tokenURI (JSON + SVG) for each token
    // This means no external server is ever needed to display the NFT
    mapping(uint256 => string) private _tokenURIs;

    // --------------------------------------------------------
    // Constructor
    // --------------------------------------------------------

    // We record the Factory address so only it can mint NFTs.
    constructor(address _factory) {
        factory = _factory;
    }

    // --------------------------------------------------------
    // Minting (Step 7: Vault Creation + NFT Minting)
    // --------------------------------------------------------

    // Called by the Factory when a new vault is deployed.
    // Generates the on-chain SVG, builds the tokenURI, and
    // assigns the NFT to the user who created the vault.
    //
    // Parameters:
    //   to           - the user who gets the NFT
    //   vaultAddress - the address of the newly deployed Vault
    //   tokenAddress - the ERC20 token the vault holds
    //   amount       - how much was deposited at vault creation
    function mint(
        address to,
        address vaultAddress,
        address tokenAddress,
        uint256 amount
    ) external returns (uint256) {
        // Restrict minting to the Factory only
        require(msg.sender == factory, "VaultNFT: only factory can mint");

        // Read the token's name and symbol directly from the ERC20 contract.
        // This is why we need the IERC20 interface — to call .name() and .symbol()
        string memory tokenName = IERC20(tokenAddress).name();
        string memory tokenSymbol = IERC20(tokenAddress).symbol();

        // Build the full on-chain tokenURI (JSON wrapping a base64-encoded SVG)
        // This single string contains everything needed to display the NFT
        string memory uri = SVGGenerator.buildTokenURI(
            tokenName,
            tokenSymbol,
            amount,
            vaultAddress
        );

        // Assign the current nextTokenId to the recipient
        uint256 tokenId = nextTokenId;

        // Record ownership
        _owners[tokenId] = to;

        // Increase the owner's balance count
        _balances[to] += 1;

        // Store the generated tokenURI for this tokenId
        _tokenURIs[tokenId] = uri;

        // Increment the counter so the next mint gets a unique ID
        nextTokenId += 1;

        // Emit the Transfer event from address(0) to signal a mint
        // ERC721 standard: minting is a transfer FROM the zero address
        emit Transfer(address(0), to, tokenId);

        return tokenId;
    }

    // --------------------------------------------------------
    // ERC721 Standard View Functions
    // --------------------------------------------------------

    // Returns the number of NFTs owned by `owner`
    function balanceOf(address owner) external view returns (uint256) {
        require(owner != address(0), "VaultNFT: zero address");
        return _balances[owner];
    }

    // Returns who owns a given tokenId
    function ownerOf(uint256 tokenId) external view returns (address) {
        address owner = _owners[tokenId];
        require(owner != address(0), "VaultNFT: token does not exist");
        return owner;
    }

    // Returns the on-chain tokenURI for a given tokenId.
    // This is what OpenSea, MetaMask, and other wallets call
    // to display the NFT image and metadata.
    function tokenURI(uint256 tokenId) external view returns (string memory) {
        require(_owners[tokenId] != address(0), "VaultNFT: token does not exist");
        return _tokenURIs[tokenId];
    }

    // --------------------------------------------------------
    // ERC721 Transfer Functions (minimal implementation)
    // --------------------------------------------------------

    // Approve `to` to transfer `tokenId` on your behalf
    function approve(address to, uint256 tokenId) external {
        address owner = _owners[tokenId];
        require(msg.sender == owner, "VaultNFT: not the owner");
        _tokenApprovals[tokenId] = to;
        emit Approval(owner, to, tokenId);
    }

    // Transfer an NFT from `from` to `to`
    function transferFrom(address from, address to, uint256 tokenId) external {
        require(_owners[tokenId] == from, "VaultNFT: wrong owner");
        require(
            msg.sender == from || msg.sender == _tokenApprovals[tokenId],
            "VaultNFT: not approved"
        );
        require(to != address(0), "VaultNFT: transfer to zero address");

        // Clear previous approval
        delete _tokenApprovals[tokenId];

        // Update ownership
        _balances[from] -= 1;
        _balances[to] += 1;
        _owners[tokenId] = to;

        emit Transfer(from, to, tokenId);
    }

    // ERC165 interface detection — tells other contracts what interfaces we support
    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return
            interfaceId == 0x80ac58cd || // ERC721
            interfaceId == 0x5b5e139f || // ERC721Metadata
            interfaceId == 0x01ffc9a7;   // ERC165
    }
}
