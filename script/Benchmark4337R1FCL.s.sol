// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "forge-std/console2.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {CoinbaseSmartWalletFCLOnly as CoinbaseSmartWallet} from "../src/modified-wallet/CoinbaseSmartWalletFCLOnly.sol";
import {CoinbaseSmartWalletFactoryFCLOnly as CoinbaseSmartWalletFactory} from "../src/modified-wallet/CoinbaseSmartWalletFactoryFCLOnly.sol";
import {UserOperation} from "../lib/account-abstraction/contracts/interfaces/UserOperation.sol";
import {IEntryPoint} from "../lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";
import {WebAuthn} from "../lib/smart-wallet/lib/webauthn-sol/src/WebAuthn.sol";
import {Utils, WebAuthnInfo} from "../lib/smart-wallet/lib/webauthn-sol/test/Utils.sol";

/**
 * @title Benchmark4337R1FCL
 * @notice Broadcasts real UserOperations with R1/P256 signatures using FCL ONLY (no precompile)
 * @dev Run with: forge script script/BenchmarkUserOp4337R1FCL.s.sol --rpc-url base-sepolia --broadcast
 *
 * This script benchmarks R1 (secp256r1) signatures using ONLY FreshCryptoLib (FCL)
 * for signature verification. The RIP-7212 precompile is intentionally skipped to
 * measure the gas cost of pure FCL verification.
 *
 * This script will:
 * 1. Deploy modified Smart Wallet implementation and factory (FCL-only version)
 * 2. Create a smart account with R1 passkey owner
 * 3. Fund the account and deposit to EntryPoint
 * 4. Send ETH transfer via UserOperation (R1 signature, FCL verification)
 * 5. Send USDC transfer via UserOperation (R1 signature, FCL verification)
 *
 * After running, view transactions on Basescan:
 * https://sepolia.basescan.org/tx/<tx_hash>
 */
contract Benchmark4337R1FCL is Script {
    // USDC on Base Sepolia
    IERC20 public constant USDC = IERC20(0x036CbD53842c5426634e7929541eC2318f3dCF7e);

    // EntryPoint v0.6 (deployed on all chains)
    IEntryPoint public constant ENTRYPOINT = IEntryPoint(0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789);

    // Recipient address (same as EOA benchmark)
    address public constant RECIPIENT = 0x5D5Fa40D364c5dC67FC40D3aBA461Ff9856E0823;

    // Test R1 keypair (from Coinbase Smart Wallet tests)
    uint256 constant PASSKEY_PRIVATE_KEY = 0x03d99692017473e2d631945a812607b23269d85721e0f370b8d3e7d29a874fd2;
    bytes constant PASSKEY_PUBLIC_KEY = hex"1c05286fe694493eae33312f2d2e0d0abeda8db76238b7a204be1fb87f54ce4228fef61ef4ac300f631657635c28e59bfb2fe71bce1634c81c65642042f6dc4d";

    function run() public {
        // Get deployer from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console2.log("R1 (P-256) with FCL Only (No Precompile)");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy infrastructure (FCL-only version)
        CoinbaseSmartWallet implementation = new CoinbaseSmartWallet();
        CoinbaseSmartWalletFactory factory = new CoinbaseSmartWalletFactory(address(implementation));

        // Create and fund smart account with R1 owner
        bytes[] memory owners = new bytes[](1);
        owners[0] = PASSKEY_PUBLIC_KEY;
        CoinbaseSmartWallet account = factory.createAccount(owners, 0);
        (bool fundSuccess,) = address(account).call{value: 0.01 ether}("");
        require(fundSuccess, "Failed to fund account");
        USDC.transfer(address(account), 1e4);
        ENTRYPOINT.depositTo{value: 0.002 ether}(address(account));

        uint256 nonce = ENTRYPOINT.getNonce(address(account), 0);

        // Create calldata for ETH transfer
        bytes memory ethCallData = abi.encodeWithSelector(
            CoinbaseSmartWallet.execute.selector,
            RECIPIENT,
            0.00001 ether,
            ""
        );

        // Create UserOperation for ETH transfer
        UserOperation memory ethUserOp = UserOperation({
            sender: address(account),
            nonce: nonce,
            initCode: "",
            callData: ethCallData,
            callGasLimit: 450000,
            verificationGasLimit: 500000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        // Sign the UserOperation with R1
        bytes32 ethUserOpHash = ENTRYPOINT.getUserOpHash(ethUserOp);
        bytes memory ethR1Signature = _signR1(ethUserOpHash);
        ethUserOp.signature = ethR1Signature;

        // Submit ETH transfer UserOperation
        UserOperation[] memory ethOps = new UserOperation[](1);
        ethOps[0] = ethUserOp;
        ENTRYPOINT.handleOps{gas: 3000000}(ethOps, payable(deployer));

        // Increment nonce for second UserOp (first UserOp consumed previous nonce)
        nonce = nonce + 1;

        // Create calldata for USDC transfer
        bytes memory usdcTransferData = abi.encodeWithSelector(
            IERC20.transfer.selector,
            RECIPIENT,
            1e4 // 0.01 USDC
        );

        bytes memory usdcCallData = abi.encodeWithSelector(
            CoinbaseSmartWallet.execute.selector,
            address(USDC),
            0,
            usdcTransferData
        );

        // Create UserOperation for USDC transfer
        UserOperation memory usdcUserOp = UserOperation({
            sender: address(account),
            nonce: nonce,
            initCode: "",
            callData: usdcCallData,
            callGasLimit: 450000,
            verificationGasLimit: 500000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        // Sign the UserOperation with R1
        bytes32 usdcUserOpHash = ENTRYPOINT.getUserOpHash(usdcUserOp);
        bytes memory usdcR1Signature = _signR1(usdcUserOpHash);
        usdcUserOp.signature = usdcR1Signature;

        // Submit USDC transfer UserOperation
        UserOperation[] memory usdcOps = new UserOperation[](1);
        usdcOps[0] = usdcUserOp;
        ENTRYPOINT.handleOps{gas: 3000000}(usdcOps, payable(deployer));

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
