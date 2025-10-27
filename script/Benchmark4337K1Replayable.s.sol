// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "forge-std/console2.sol";
import {CoinbaseSmartWallet} from "../lib/smart-wallet/src/CoinbaseSmartWallet.sol";
import {CoinbaseSmartWalletFactory} from "../lib/smart-wallet/src/CoinbaseSmartWalletFactory.sol";
import {UserOperation} from "../lib/account-abstraction/contracts/interfaces/UserOperation.sol";
import {IEntryPoint} from "../lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";

/**
 * @title Benchmark4337K1Replayable
 * @notice Broadcasts replayable UserOperations with K1 signatures for cross-chain owner operations
 * @dev Run with: forge script script/Benchmark4337K1Replayable.s.sol --rpc-url base-sepolia --broadcast
 *
 * This script benchmarks REPLAYABLE operations using K1 signatures.
 * Uses executeWithoutChainIdValidation() with REPLAYABLE_NONCE_KEY (8453).
 * The same signature can be replayed on any chain.
 *
 * This script will:
 * 1. Deploy Smart Wallet implementation and factory
 * 2. Create a smart account with K1 owner
 * 3. Fund the account and deposit to EntryPoint
 * 4. Add new owner via replayable UserOperation (K1 signature)
 *
 * After running, view transactions on Basescan:
 * https://sepolia.basescan.org/tx/<tx_hash>
 */
contract Benchmark4337K1Replayable is Script {
    // EntryPoint v0.6 (deployed on all chains)
    IEntryPoint public constant ENTRYPOINT = IEntryPoint(0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789);

    // Replayable nonce key (reserved for cross-chain operations)
    uint256 public constant REPLAYABLE_NONCE_KEY = 8453;

    // New owner to add (for testing)
    address public constant NEW_OWNER = 0x5D5Fa40D364c5dC67FC40D3aBA461Ff9856E0823;

    function run() public {
        // Get deployer from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console2.log("K1 (ECDSA) Replayable Benchmark");

        // Start broadcasting
        vm.startBroadcast(deployerPrivateKey);

        // Deploy infrastructure
        CoinbaseSmartWallet implementation = new CoinbaseSmartWallet();
        CoinbaseSmartWalletFactory factory = new CoinbaseSmartWalletFactory(address(implementation));

        // Create and fund smart account
        bytes[] memory owners = new bytes[](1);
        owners[0] = abi.encode(deployer);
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
            nonce: nonce,
            initCode: "",
            callData: replayableCallData,
            callGasLimit: 450000,
            verificationGasLimit: 150000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        // Sign the UserOperation (without chain ID for replayability)
        bytes32 userOpHash = account.getUserOpHashWithoutChainId(addOwnerOp);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(deployerPrivateKey, userOpHash);

        // Create signature wrapper
        addOwnerOp.signature = abi.encode(
            CoinbaseSmartWallet.SignatureWrapper({
                ownerIndex: 0,
                signatureData: abi.encodePacked(r, s, v)
            })
        );

        // Submit UserOperation
        UserOperation[] memory ops = new UserOperation[](1);
        ops[0] = addOwnerOp;
        ENTRYPOINT.handleOps{gas: 3000000}(ops, payable(deployer));

        vm.stopBroadcast();
    }
}
