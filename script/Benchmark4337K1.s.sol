// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "forge-std/Script.sol";
import "forge-std/console2.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {CoinbaseSmartWallet} from "../lib/smart-wallet/src/CoinbaseSmartWallet.sol";
import {CoinbaseSmartWalletFactory} from "../lib/smart-wallet/src/CoinbaseSmartWalletFactory.sol";
import {UserOperation} from "../lib/account-abstraction/contracts/interfaces/UserOperation.sol";
import {IEntryPoint} from "../lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";

/**
 * @title Benchmark4337K1
 * @notice Broadcasts real ERC-4337 UserOperations with K1 signatures to Base Sepolia for gas benchmarking
 * @dev Run with: forge script script/Benchmark4337K1.s.sol --rpc-url base-sepolia --broadcast
 *
 * This script will:
 * 1. Deploy Smart Wallet implementation and factory
 * 2. Create a smart account with K1 owner
 * 3. Fund the account and deposit to EntryPoint
 * 4. Send ETH transfer via UserOperation
 * 5. Send USDC transfer via UserOperation
 *
 * After running, view transactions on Basescan:
 * https://sepolia.basescan.org/tx/<tx_hash>
 */
contract Benchmark4337K1 is Script {
    // USDC on Base Sepolia
    IERC20 public constant USDC = IERC20(0x036CbD53842c5426634e7929541eC2318f3dCF7e);

    // EntryPoint v0.6 (deployed on all chains)
    IEntryPoint public constant ENTRYPOINT = IEntryPoint(0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789);

    // Recipient address (same as EOA benchmark)
    address public constant RECIPIENT = 0x5D5Fa40D364c5dC67FC40D3aBA461Ff9856E0823;

    function run() public {
        // Get deployer from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console2.log("K1 (ECDSA) Benchmark");

        // Start broadcasting
        vm.startBroadcast(deployerPrivateKey);

        // Deploy infrastructure
        CoinbaseSmartWallet implementation = new CoinbaseSmartWallet();
        CoinbaseSmartWalletFactory factory = new CoinbaseSmartWalletFactory(address(implementation));

        // Create and fund smart account
        bytes[] memory owners = new bytes[](1);
        owners[0] = abi.encode(deployer);
        CoinbaseSmartWallet account = factory.createAccount(owners, 0);
        (bool fundSuccess,) = address(account).call{value: 0.01 ether}("");
        require(fundSuccess, "Failed to fund account");
        USDC.transfer(address(account), 1e4);
        ENTRYPOINT.depositTo{value: 0.002 ether}(address(account));

        // Get current nonce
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
            verificationGasLimit: 150000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        // Sign the UserOperation
        bytes32 ethUserOpHash = ENTRYPOINT.getUserOpHash(ethUserOp);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(deployerPrivateKey, ethUserOpHash);

        // Create signature wrapper
        ethUserOp.signature = abi.encode(
            CoinbaseSmartWallet.SignatureWrapper({
                ownerIndex: 0,
                signatureData: abi.encodePacked(r, s, v)
            })
        );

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
            verificationGasLimit: 150000,
            preVerificationGas: 500000,
            maxFeePerGas: .002 gwei,
            maxPriorityFeePerGas: .002 gwei,
            paymasterAndData: "",
            signature: ""
        });

        // Sign the UserOperation
        bytes32 usdcUserOpHash = ENTRYPOINT.getUserOpHash(usdcUserOp);
        (v, r, s) = vm.sign(deployerPrivateKey, usdcUserOpHash);

        // Create signature wrapper
        usdcUserOp.signature = abi.encode(
            CoinbaseSmartWallet.SignatureWrapper({
                ownerIndex: 0,
                signatureData: abi.encodePacked(r, s, v)
            })
        );

        // Submit UserOperation
        UserOperation[] memory usdcOps = new UserOperation[](1);
        usdcOps[0] = usdcUserOp;

        ENTRYPOINT.handleOps{gas: 3000000}(usdcOps, payable(deployer));

        vm.stopBroadcast();
    }
}
