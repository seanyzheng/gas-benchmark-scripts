// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "forge-std/console2.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";
import {CoinbaseSmartWalletFCLOnly as CoinbaseSmartWallet} from "../src/modified-wallet/CoinbaseSmartWalletFCLOnly.sol";
import {CoinbaseSmartWalletFactoryFCLOnly as CoinbaseSmartWalletFactory} from "../src/modified-wallet/CoinbaseSmartWalletFactoryFCLOnly.sol";
import {UserOperation} from "../lib/account-abstraction/contracts/interfaces/UserOperation.sol";
import {IEntryPoint} from "../lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";
import {WebAuthn} from "../lib/smart-wallet/lib/webauthn-sol/src/WebAuthn.sol";
import {Utils, WebAuthnInfo} from "../lib/smart-wallet/lib/webauthn-sol/test/Utils.sol";

// V4 types - defined locally to avoid version conflicts with CoinbaseSmartWallet (=0.8.23) vs v4-core (^0.8.24)
type Currency is address;

library CurrencyLib {
    function wrap(address addr) internal pure returns (Currency) {
        return Currency.wrap(addr);
    }
}

struct PoolKey {
    Currency currency0;
    Currency currency1;
    uint24 fee;
    int24 tickSpacing;
    address hooks; // IHooks - using address to avoid import
}

struct SwapParams {
    bool zeroForOne;
    int256 amountSpecified;
    uint160 sqrtPriceLimitX96;
}

// PoolSwapTest interface
interface IPoolSwapTest {
    struct TestSettings {
        bool takeClaims;
        bool settleUsingBurn;
    }

    function swap(
        PoolKey memory key,
        SwapParams memory params,
        TestSettings memory testSettings,
        bytes memory hookData
    ) external payable;
}

/**
 * @title Benchmark4337R1FCLV4Swap
 * @notice Broadcasts ERC-4337 UserOperation performing Uniswap V4 swap with R1/P256 signatures using FCL ONLY (no precompile)
 * @dev Run with: forge script script/Benchmark4337R1FCLV4Swap.s.sol --rpc-url base-sepolia --broadcast
 *
 * This script benchmarks R1 (secp256r1) signatures using ONLY FreshCryptoLib (FCL)
 * for signature verification. The RIP-7212 precompile is intentionally skipped to
 * measure the gas cost of pure FCL verification for V4 swaps.
 *
 * This script will:
 * 1. Deploy modified Smart Wallet implementation and factory (FCL-only version)
 * 2. Create a smart account with R1 passkey owner
 * 3. Fund the account with USDC and deposit to EntryPoint
 * 4. Approve PoolSwapTest to spend USDC via UserOperation
 * 5. Execute V4 swap via UserOperation (R1 signature, FCL verification)
 *
 * After running, view transactions on Basescan:
 * https://sepolia.basescan.org/tx/<tx_hash>
 */
contract Benchmark4337R1FCLV4Swap is Script {
    // USDC on Base Sepolia
    IERC20 public constant USDC = IERC20(0x036CbD53842c5426634e7929541eC2318f3dCF7e);

    // WETH on Base Sepolia
    address public constant WETH = 0x4200000000000000000000000000000000000006;

    // Uniswap V4 PoolSwapTest on Base Sepolia
    address public constant POOL_SWAP_TEST = 0x8B5bcC363ddE2614281aD875bad385E0A785D3B9;

    // EntryPoint v0.6 (deployed on all chains)
    IEntryPoint public constant ENTRYPOINT = IEntryPoint(0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789);

    // Test R1 keypair (from Coinbase Smart Wallet tests)
    uint256 constant PASSKEY_PRIVATE_KEY = 0x03d99692017473e2d631945a812607b23269d85721e0f370b8d3e7d29a874fd2;
    bytes constant PASSKEY_PUBLIC_KEY = hex"1c05286fe694493eae33312f2d2e0d0abeda8db76238b7a204be1fb87f54ce4228fef61ef4ac300f631657635c28e59bfb2fe71bce1634c81c65642042f6dc4d";

    function run() public {
        // Get deployer from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console2.log("=== 4337 R1 (P-256) FCL V4 Swap Benchmark ===");
        console2.log("Swapping 0.01 USDC for WETH on Uniswap V4 via 4337 smart wallet (FCL-only verification)");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy FCL-only infrastructure
        CoinbaseSmartWallet implementation = new CoinbaseSmartWallet();
        CoinbaseSmartWalletFactory factory = new CoinbaseSmartWalletFactory(address(implementation));

        // Create and fund smart account with R1 owner
        bytes[] memory owners = new bytes[](1);
        owners[0] = PASSKEY_PUBLIC_KEY;
        CoinbaseSmartWallet account = factory.createAccount(owners, 0);
        (bool fundSuccess,) = address(account).call{value: 0.01 ether}("");
        require(fundSuccess, "Failed to fund account");
        USDC.transfer(address(account), 1e4); // Transfer 0.01 USDC to smart wallet
        ENTRYPOINT.depositTo{value: 0.002 ether}(address(account));

        uint256 nonce = ENTRYPOINT.getNonce(address(account), 0);

        // ===== UserOp 1: Approve USDC =====
        bytes memory approveData = abi.encodeWithSelector(
            IERC20.approve.selector,
            POOL_SWAP_TEST,
            1e4 // Approve 0.01 USDC
        );

        bytes memory approveCallData = abi.encodeWithSelector(
            CoinbaseSmartWallet.execute.selector,
            address(USDC),
            0,
            approveData
        );

        UserOperation memory approveUserOp = UserOperation({
            sender: address(account),
            nonce: nonce,
            initCode: "",
            callData: approveCallData,
            callGasLimit: 450000,
            verificationGasLimit: 500000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        bytes32 approveUserOpHash = ENTRYPOINT.getUserOpHash(approveUserOp);
        bytes memory approveR1Signature = _signR1(approveUserOpHash);
        approveUserOp.signature = approveR1Signature;

        UserOperation[] memory approveOps = new UserOperation[](1);
        approveOps[0] = approveUserOp;
        ENTRYPOINT.handleOps{gas: 3000000}(approveOps, payable(deployer));

        console2.log("USDC approval complete");

        // Increment nonce for V4 swap UserOp
        nonce = nonce + 1;

        // ===== UserOp 2: V4 Swap =====
        // Define the pool (USDC/WETH 0.3%)
        PoolKey memory key = PoolKey({
            currency0: CurrencyLib.wrap(address(USDC)),
            currency1: CurrencyLib.wrap(WETH),
            fee: 3000,
            tickSpacing: 60,
            hooks: address(0)
        });

        // Swap params: swap 0.01 USDC for WETH
        SwapParams memory params = SwapParams({
            zeroForOne: true,
            amountSpecified: -1e4, // Exact input: 0.01 USDC
            sqrtPriceLimitX96: 4295128740 // MIN_SQRT_PRICE + 1
        });

        IPoolSwapTest.TestSettings memory settings = IPoolSwapTest.TestSettings({
            takeClaims: false,
            settleUsingBurn: false
        });

        // Encode the swap call
        bytes memory swapData = abi.encodeWithSelector(
            IPoolSwapTest.swap.selector,
            key,
            params,
            settings,
            "" // hookData
        );

        bytes memory swapCallData = abi.encodeWithSelector(
            CoinbaseSmartWallet.execute.selector,
            POOL_SWAP_TEST,
            0,
            swapData
        );

        UserOperation memory swapUserOp = UserOperation({
            sender: address(account),
            nonce: nonce,
            initCode: "",
            callData: swapCallData,
            callGasLimit: 600000, // Higher gas limit for V4 swap
            verificationGasLimit: 500000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        bytes32 swapUserOpHash = ENTRYPOINT.getUserOpHash(swapUserOp);
        bytes memory swapR1Signature = _signR1(swapUserOpHash);
        swapUserOp.signature = swapR1Signature;

        UserOperation[] memory swapOps = new UserOperation[](1);
        swapOps[0] = swapUserOp;
        ENTRYPOINT.handleOps{gas: 3000000}(swapOps, payable(deployer));

        vm.stopBroadcast();

        console2.log("V4 swap UserOperation broadcasted!");
        console2.log("Check Basescan for gas usage");
    }

    /**
     * @notice Sign a message hash with R1 (secp256r1) and format as WebAuthn signature
     * @param messageHash The hash to sign (userOpHash from EntryPoint)
     * @return signature The complete signature wrapper for Coinbase Smart Wallet
     */
    function _signR1(bytes32 messageHash) internal returns (bytes memory) {
        // Generate WebAuthn structure from the message hash
        WebAuthnInfo memory webAuthn = Utils.getWebAuthnStruct(messageHash);

        // Sign with P256 (R1)
        (bytes32 r, bytes32 s) = vm.signP256(PASSKEY_PRIVATE_KEY, webAuthn.messageHash);

        // Normalize s to prevent signature malleability
        s = bytes32(Utils.normalizeS(uint256(s)));

        // Create WebAuthn signature
        bytes memory signatureData = abi.encode(
            WebAuthn.WebAuthnAuth({
                authenticatorData: webAuthn.authenticatorData,
                clientDataJSON: webAuthn.clientDataJSON,
                typeIndex: 1,
                challengeIndex: 23,
                r: uint256(r),
                s: uint256(s)
            })
        );

        // Wrap in Coinbase Smart Wallet signature wrapper
        return abi.encode(
            CoinbaseSmartWallet.SignatureWrapper({
                ownerIndex: 0,  // First owner (R1 public key)
                signatureData: signatureData
            })
        );
    }
}
