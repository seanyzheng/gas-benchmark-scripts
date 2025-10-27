// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "forge-std/console2.sol";
import {CoinbaseSmartWalletFCLOnly as CoinbaseSmartWallet} from "../src/modified-wallet/CoinbaseSmartWalletFCLOnly.sol";
import {CoinbaseSmartWalletFactoryFCLOnly as CoinbaseSmartWalletFactory} from "../src/modified-wallet/CoinbaseSmartWalletFactoryFCLOnly.sol";
import {UserOperation} from "../lib/account-abstraction/contracts/interfaces/UserOperation.sol";
import {IEntryPoint} from "../lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";
import {WebAuthn} from "../lib/smart-wallet/lib/webauthn-sol/src/WebAuthn.sol";
import {Utils, WebAuthnInfo} from "../lib/smart-wallet/lib/webauthn-sol/test/Utils.sol";

/**
 * @title Benchmark4337R1FCLReplayable
 * @notice Broadcasts replayable UserOperations with R1/P256 signatures using FCL ONLY (no precompile)
 * @dev Run with: forge script script/Benchmark4337R1FCLReplayable.s.sol --rpc-url base-sepolia --broadcast
 *
 * This script benchmarks REPLAYABLE operations using R1 signatures with ONLY FreshCryptoLib (FCL).
 * The RIP-7212 precompile is intentionally skipped to measure pure FCL verification cost.
 * Uses executeWithoutChainIdValidation() with REPLAYABLE_NONCE_KEY (8453).
 * The same signature can be replayed on any chain.
 *
 * This script will:
 * 1. Deploy modified Smart Wallet implementation and factory (FCL-only version)
 * 2. Create a smart account with R1 passkey owner
 * 3. Fund the account and deposit to EntryPoint
 * 4. Add new owner via replayable UserOperation (R1 signature, FCL verification)
 *
 * After running, view transactions on Basescan:
 * https://sepolia.basescan.org/tx/<tx_hash>
 */
contract Benchmark4337R1FCLReplayable is Script {
    // EntryPoint v0.6 (deployed on all chains)
    IEntryPoint public constant ENTRYPOINT = IEntryPoint(0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789);

    // Replayable nonce key (reserved for cross-chain operations)
    uint256 public constant REPLAYABLE_NONCE_KEY = 8453;

    // New owner to add (for testing)
    address public constant NEW_OWNER = 0x5D5Fa40D364c5dC67FC40D3aBA461Ff9856E0823;

    // Test R1 keypair (from Coinbase Smart Wallet tests)
    uint256 constant PASSKEY_PRIVATE_KEY = 0x03d99692017473e2d631945a812607b23269d85721e0f370b8d3e7d29a874fd2;
    bytes constant PASSKEY_PUBLIC_KEY = hex"1c05286fe694493eae33312f2d2e0d0abeda8db76238b7a204be1fb87f54ce4228fef61ef4ac300f631657635c28e59bfb2fe71bce1634c81c65642042f6dc4d";

    function run() public {
        // Get deployer from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console2.log("R1 (P-256) with FCL Only (No Precompile) Replayable");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy infrastructure (FCL-only version)
        CoinbaseSmartWallet implementation = new CoinbaseSmartWallet();
        CoinbaseSmartWalletFactory factory = new CoinbaseSmartWalletFactory(address(implementation));

        // Create and fund smart account with R1 owner
        bytes[] memory owners = new bytes[](1);
        owners[0] = PASSKEY_PUBLIC_KEY;
        CoinbaseSmartWallet account = factory.createAccount(owners, 0);
        ENTRYPOINT.depositTo{value: 0.002 ether}(address(account));

        // Get replayable nonce
        uint256 nonce = ENTRYPOINT.getNonce(address(account), uint192(REPLAYABLE_NONCE_KEY));

        // Create bytes[] array of calls for executeWithoutChainIdValidation
        bytes[] memory calls = new bytes[](1);
        calls[0] = abi.encodeWithSelector(
            bytes4(0x0f0f3f24), // addOwnerAddress selector
            NEW_OWNER
        );

        // Create calldata for replayable execution
        bytes memory replayableCallData = abi.encodeWithSelector(
            bytes4(0x2c2abd1e), // executeWithoutChainIdValidation(bytes[]) selector
            calls
        );

        // Create UserOperation for add owner
        UserOperation memory addOwnerOp = UserOperation({
            sender: address(account),
            nonce: (REPLAYABLE_NONCE_KEY << 64) | nonce,
            initCode: "",
            callData: replayableCallData,
            callGasLimit: 450000,
            verificationGasLimit: 600000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        // Sign the UserOperation with R1 (without chain ID for replayability)
        bytes32 userOpHash = account.getUserOpHashWithoutChainId(addOwnerOp);
        bytes memory r1Signature = _signR1(userOpHash);
        addOwnerOp.signature = r1Signature;

        // Submit UserOperation
        UserOperation[] memory ops = new UserOperation[](1);
        ops[0] = addOwnerOp;
        ENTRYPOINT.handleOps{gas: 3000000}(ops, payable(deployer));

        vm.stopBroadcast();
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
