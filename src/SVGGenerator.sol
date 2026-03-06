// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ============================================================
// STEP 6: On-Chain SVG Generation
// ============================================================
// SVG (Scalable Vector Graphics) is an XML-based image format.
// Because SVG is just text, we can build it entirely inside Solidity
// using string concatenation — no off-chain server needed.
//
// This library is responsible for:
//   - Building the SVG image as a string
//   - Encoding it as a base64 data URI (so browsers can display it)
//   - Wrapping it in ERC721 metadata JSON
//
// Why a library?
//   Libraries are like helper contracts. They contain reusable logic
//   that other contracts can call without duplicating code. Using a
//   library here keeps the NFT contract clean and focused.
// ============================================================

library SVGGenerator {
    // --------------------------------------------------------
    // uint256 to string conversion
    // --------------------------------------------------------
    // Solidity cannot directly convert a number to a string.
    // This helper function does it manually using ASCII arithmetic.
    // Example: 12345 → "12345"
    function uint2str(uint256 value) internal pure returns (string memory) {
        // Special case: if the value is 0, just return "0"
        if (value == 0) {
            return "0";
        }

        // Count how many digits are in the number
        uint256 temp = value;
        uint256 digits;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }

        // Build the string character by character, right to left
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits -= 1;
            // 48 is the ASCII code for '0'. Adding the remainder gives
            // us the correct digit character.
            buffer[digits] = bytes1(uint8(48 + uint256(value % 10)));
            value /= 10;
        }

        return string(buffer);
    }

    // --------------------------------------------------------
    // Address to string conversion
    // --------------------------------------------------------
    // Converts a raw address (20 bytes) into a readable hex string
    // like "0x1234...abcd". We show the first 6 and last 4 characters
    // to keep the SVG clean and not too wide.
    function addressToString(
        address addr
    ) internal pure returns (string memory) {
        bytes memory data = abi.encodePacked(addr);
        bytes memory alphabet = "0123456789abcdef";

        // Each byte becomes 2 hex characters, plus "0x" prefix = 42 chars total
        bytes memory str = new bytes(42);
        str[0] = "0";
        str[1] = "x";

        for (uint256 i = 0; i < 20; i++) {
            str[2 + i * 2] = alphabet[uint8(data[i] >> 4)];
            str[3 + i * 2] = alphabet[uint8(data[i] & 0x0f)];
        }

        // Return shortened version: first 8 chars + "..." + last 6 chars
        // This avoids the address overflowing the SVG card width
        return
            string(
                abi.encodePacked(
                    string(slice(str, 0, 8)), // "0x1234ab"
                    "...",
                    string(slice(str, 36, 42)) // last 4 hex bytes
                )
            );
    }

    // Helper: extract a substring from bytes
    function slice(
        bytes memory data,
        uint256 start,
        uint256 end
    ) internal pure returns (bytes memory) {
        bytes memory result = new bytes(end - start);
        for (uint256 i = start; i < end; i++) {
            result[i - start] = data[i];
        }
        return result;
    }

    // --------------------------------------------------------
    // Base64 Encoding
    // --------------------------------------------------------
    // Browsers and JSON parsers cannot handle raw binary SVG text
    // embedded in a URL. Base64 encoding converts the SVG string
    // into a safe ASCII representation that can travel inside a
    // data URI like: data:image/svg+xml;base64,PHN2ZyB...
    function base64Encode(
        bytes memory data
    ) internal pure returns (string memory) {
        string
            memory TABLE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        bytes memory table = bytes(TABLE);

        // Output length is always a multiple of 4
        uint256 encodedLen = 4 * ((data.length + 2) / 3);
        bytes memory result = new bytes(encodedLen);

        uint256 i = 0;
        uint256 j = 0;

        // Process 3 input bytes at a time, producing 4 base64 characters
        for (; i + 2 < data.length; i += 3) {
            result[j] = table[(uint8(data[i]) >> 2) & 0x3F];
            result[j + 1] = table[
                ((uint8(data[i]) & 0x03) << 4) |
                    ((uint8(data[i + 1]) & 0xF0) >> 4)
            ];
            result[j + 2] = table[
                ((uint8(data[i + 1]) & 0x0F) << 2) |
                    ((uint8(data[i + 2]) & 0xC0) >> 6)
            ];
            result[j + 3] = table[uint8(data[i + 2]) & 0x3F];
            j += 4;
        }

        // Handle remaining 1 or 2 bytes with padding
        if (i + 1 == data.length) {
            result[j] = table[(uint8(data[i]) >> 2) & 0x3F];
            result[j + 1] = table[(uint8(data[i]) & 0x03) << 4];
            result[j + 2] = "=";
            result[j + 3] = "=";
        } else if (i + 2 == data.length) {
            result[j] = table[(uint8(data[i]) >> 2) & 0x3F];
            result[j + 1] = table[
                ((uint8(data[i]) & 0x03) << 4) |
                    ((uint8(data[i + 1]) & 0xF0) >> 4)
            ];
            result[j + 2] = table[(uint8(data[i + 1]) & 0x0F) << 2];
            result[j + 3] = "=";
        }

        return string(result);
    }

    // --------------------------------------------------------
    // SVG Image Builder
    // --------------------------------------------------------
    // Builds the raw SVG XML string from the vault details.
    // The SVG is a dark-themed card showing:
    //   - A gradient background
    //   - Token symbol in large text
    //   - Token name in smaller text
    //   - Amount deposited
    //   - Vault address (shortened)
    //   - A decorative top accent bar
    function buildSVG(
        string memory tokenName,
        string memory tokenSymbol,
        uint256 amountDeposited,
        address vaultAddress
    ) internal pure returns (string memory) {
        // We build the SVG in parts to keep each string short.
        // abi.encodePacked() concatenates strings efficiently.

        // Part 1: SVG header and background
        string memory part1 = string(
            abi.encodePacked(
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 200" width="300" height="200">',
                "<defs>",
                '<linearGradient id="bg" x1="0%" y1="0%" x2="100%" y2="100%">',
                '<stop offset="0%" style="stop-color:#0f0c29"/>',
                '<stop offset="50%" style="stop-color:#302b63"/>',
                '<stop offset="100%" style="stop-color:#24243e"/>',
                "</linearGradient>",
                "</defs>",
                // Dark gradient background rectangle
                '<rect width="300" height="200" rx="12" fill="url(#bg)"/>',
                // Teal accent bar at the top
                '<rect width="300" height="5" rx="2" fill="#00d2ff"/>',
                // Subtle inner border for depth
                '<rect x="1" y="1" width="298" height="198" rx="11" fill="none" stroke="rgba(255,255,255,0.08)" stroke-width="1"/>'
            )
        );

        // Part 2: Token symbol (large) and token name (smaller)
        string memory part2 = string(
            abi.encodePacked(
                // "VAULT" label in small grey text
                '<text x="20" y="35" font-family="monospace" font-size="9" fill="rgba(255,255,255,0.4)" letter-spacing="3">VAULT</text>',
                // Token symbol in large white bold text
                '<text x="20" y="80" font-family="monospace" font-size="36" font-weight="bold" fill="#ffffff">',
                tokenSymbol,
                "</text>",
                // Token full name in medium cyan text
                '<text x="20" y="102" font-family="monospace" font-size="13" fill="#00d2ff">',
                tokenName,
                "</text>"
            )
        );

        // Part 3: Amount deposited
        string memory part3 = string(
            abi.encodePacked(
                // Divider line
                '<line x1="20" y1="118" x2="280" y2="118" stroke="rgba(255,255,255,0.12)" stroke-width="1"/>',
                // "DEPOSITED" label
                '<text x="20" y="138" font-family="monospace" font-size="8" fill="rgba(255,255,255,0.4)" letter-spacing="2">DEPOSITED</text>',
                // Actual amount in white
                '<text x="20" y="155" font-family="monospace" font-size="16" fill="#ffffff">',
                uint2str(amountDeposited / 10 ** 6),
                "</text>",
                // Units label
                '<text x="20" y="168" font-family="monospace" font-size="9" fill="rgba(255,255,255,0.4)">base units (no decimals applied)</text>'
            )
        );

        // Part 4: Vault address at the bottom
        string memory part4 = string(
            abi.encodePacked(
                // Vault address label
                '<text x="20" y="186" font-family="monospace" font-size="8" fill="rgba(255,255,255,0.35)">',
                "vault: ",
                addressToString(vaultAddress),
                "</text>",
                "</svg>"
            )
        );

        // Combine all four parts into the final SVG string
        return string(abi.encodePacked(part1, part2, part3, part4));
    }

    // --------------------------------------------------------
    // Full Token URI Builder
    // --------------------------------------------------------
    // ERC721 NFTs use a tokenURI() function to return metadata.
    // OpenSea and other platforms read this to display the NFT.
    //
    // The format is a base64-encoded JSON string containing:
    //   - name: the NFT's display name
    //   - description: a text description
    //   - image: a base64-encoded SVG data URI
    //
    // Everything is on-chain — no IPFS, no server, no external calls.
    function buildTokenURI(
        string memory tokenName,
        string memory tokenSymbol,
        uint256 amountDeposited,
        address vaultAddress
    ) internal pure returns (string memory) {
        // Build the SVG image first
        string memory svg = buildSVG(
            tokenName,
            tokenSymbol,
            amountDeposited,
            vaultAddress
        );

        // Base64-encode the SVG so it can be embedded in a data URI
        string memory svgBase64 = base64Encode(bytes(svg));

        // Build the JSON metadata object as a string
        string memory json = string(
            abi.encodePacked(
                "{",
                '"name": "Vault: ',
                tokenSymbol,
                '",',
                '"description": "On-chain vault NFT for ',
                tokenName,
                " (",
                tokenSymbol,
                ') created via VaultFactory.",',
                '"image": "data:image/svg+xml;base64,',
                svgBase64,
                '"',
                "}"
            )
        );

        // Base64-encode the JSON so it can be used as a data URI
        string memory jsonBase64 = base64Encode(bytes(json));

        // Return the final tokenURI as a data URI
        // Wallets like MetaMask and OpenSea parse this automatically
        return
            string(
                abi.encodePacked("data:application/json;base64,", jsonBase64)
            );
    }
}
