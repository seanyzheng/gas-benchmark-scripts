// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "forge-std/console2.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PoolKey} from "@uniswap/v4-core/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/types/Currency.sol";
import {IHooks} from "@uniswap/v4-core/interfaces/IHooks.sol";
import {IPoolManager} from "@uniswap/v4-core/interfaces/IPoolManager.sol";
import {BalanceDelta} from "@uniswap/v4-core/types/BalanceDelta.sol";

// PoolSwapTest interface
interface IPoolSwapTest {
    struct TestSettings {
        bool takeClaims;
        bool settleUsingBurn;
    }

    function swap(
        PoolKey memory key,
        IPoolManager.SwapParams memory params,
        TestSettings memory testSettings,
        bytes memory hookData
    ) external payable returns (BalanceDelta);
}

/**
 * @title BenchmarkEOAV4Swap
 * @notice Broadcasts EOA transaction performing Uniswap V4 swap to Base Sepolia for gas benchmarking
 * @dev Run with: forge script script/BenchmarkEOAV4Swap.s.sol --rpc-url base-sepolia --broadcast
 *
 * After running, copy transaction hash and view on Basescan:
 * https://sepolia.basescan.org/tx/<tx_hash>
 */
contract BenchmarkEOAV4Swap is Script {
    // USDC on Base Sepolia
    IERC20 public constant USDC = IERC20(0x036CbD53842c5426634e7929541eC2318f3dCF7e);

    // WETH on Base Sepolia
    address public constant WETH = 0x4200000000000000000000000000000000000006;

    // Uniswap V4 PoolSwapTest on Base Sepolia
    address public constant POOL_SWAP_TEST = 0x8B5bcC363ddE2614281aD875bad385E0A785D3B9;

    // Accept ETH refunds from PoolSwapTest
    receive() external payable {}

    function run() public {
        // Get deployer from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        console2.log("=== EOA V4 Swap Benchmark ===");
        console2.log("Swapping 0.01 USDC for WETH on Uniswap V4");

        vm.startBroadcast(deployerPrivateKey);

        // Define the existing pool (USDC/WETH 0.3%)
        PoolKey memory key = PoolKey({
            currency0: Currency.wrap(address(USDC)),  // USDC
            currency1: Currency.wrap(WETH),            // WETH
            fee: 3000,                                 // 0.3%
            tickSpacing: 60,
            hooks: IHooks(address(0))
        });

        // Swap params: swap 0.01 USDC for WETH
        IPoolManager.SwapParams memory params = IPoolManager.SwapParams({
            zeroForOne: true,                           // USDC -> WETH
            amountSpecified: -1e4,                      // Exact input: 0.01 USDC (negative = exact in)
            sqrtPriceLimitX96: 4295128740              // MIN_SQRT_PRICE + 1 (price limit for zeroForOne swaps)
        });

        IPoolSwapTest.TestSettings memory settings = IPoolSwapTest.TestSettings({
            takeClaims: false,
            settleUsingBurn: false
        });

        // Approve USDC for the swap
        USDC.approve(POOL_SWAP_TEST, 1e4);

        // Execute swap
        IPoolSwapTest(POOL_SWAP_TEST).swap(key, params, settings, "");

        vm.stopBroadcast();

        console2.log("V4 swap transaction broadcasted!");
        console2.log("Check Basescan for gas usage");
    }
}
