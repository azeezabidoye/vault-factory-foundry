// // SPDX-License-Identifier: MIT
// pragma solidity ^0.8.33;

// contract NumberFactory {
//     event YYY(address indexed child);

//     function registerNumber(uint _num) external {
//         bytes32 y = keccak256(abi.encodePacked(_num));
//         NumberChildren n = new NumberChildren{salt: y}(_num);
//         emit YYY(address(n));
//     }
// }

// contract NumberChildren {
//     uint ownerNumber;

//     constructor(uint _num) {
//         ownerNumber = _num;
//     }

//     function checkHash() public view returns (bytes32 r) {
//         r = keccak256(abi.encodePacked(ownerNumber));
//     }
// }

// // SPDX-License-Identifier: MIT
// pragma solidity ^0.8.33;

// import {Test, console2} from "forge-std/Test.sol";
// import "../src/NumberFactory.sol";

// contract NumberFactoryTest is
//     Test // renamed to avoid conflict
// {
//     NumberFactory nFactory;

//     function setUp() public {
//         nFactory = new NumberFactory(); // initialize the contract
//     }

//     function testChildDep() external {
//         vm.prank(address(0xdead)); // moved inside a function
//         nFactory.registerNumber(123456);
//     }
// }
