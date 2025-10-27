// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "forge-std/console2.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title BenchmarkEOA
 * @notice Broadcasts real EOA transactions to Base Sepolia for gas benchmarking
 * @dev Run with: forge script script/BenchmarkEOA.s.sol --rpc-url base-sepolia --broadcast
 *
 * After running, copy transaction hashes and view on Basescan:
 * https://sepolia.basescan.org/tx/<tx_hash>
 */
contract BenchmarkEOA is Script {
    // USDC on Base Sepolia
    IERC20 public constant USDC = IERC20(0x036CbD53842c5426634e7929541eC2318f3dCF7e);

    // Recipient address (you can change this)
    address public constant RECIPIENT = 0x5D5Fa40D364c5dC67FC40D3aBA461Ff9856E0823;

    function run() public {
        // Get deployer from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        console2.log("EOA Benchmark");

        vm.startBroadcast(deployerPrivateKey);

        (bool nativeSuccess, ) = RECIPIENT.call{value: 0.00001 ether}("");
        require(nativeSuccess, "ETH transfer failed");

        bool usdcSuccess = USDC.transfer(RECIPIENT, 1e4);
        require(usdcSuccess, "USDC transfer failed");

        vm.stopBroadcast();
    }
}
