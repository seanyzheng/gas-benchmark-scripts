# Gas Benchmark Scripts

Real-world gas benchmarking for ERC-4337 Account Abstraction vs EOA transactions on Base Sepolia, including Uniswap V4 swap operations.

## Overview

This repository contains Foundry scripts to measure and compare gas costs across different transaction types and signature schemes:

- **EOA (Externally Owned Account)**: Traditional wallet transactions
- **ERC-4337 with K1 signatures**: Account abstraction with secp256k1 (ECDSA) signatures
- **ERC-4337 with R1 Precompile**: Account abstraction with secp256r1 signatures using RIP-7212 precompile
- **ERC-4337 with R1 FCL**: Account abstraction with secp256r1 signatures using pure Solidity (FreshCryptoLib)

Each approach is benchmarked across multiple operations:
- ETH transfers
- ERC20 (USDC) transfers
- Uniswap V4 swaps (USDC → WETH)

## Architecture

### Smart Contracts
- **CoinbaseSmartWallet**: ERC-4337 compliant smart contract wallet supporting both K1 and R1 signatures
- **CoinbaseSmartWalletFCLOnly**: Modified version that uses only FreshCryptoLib for R1 verification (skips precompile)
- **EntryPoint v0.6**: ERC-4337 singleton entrypoint at `0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789`
- **Uniswap V4 PoolSwapTest**: Test helper for V4 swaps at `0x8B5bcC363ddE2614281aD875bad385E0A785D3B9`

### Test Network
All benchmarks are deployed to **Base Sepolia** testnet (Chain ID: 84532).

## Prerequisites

1. **Foundry**: Install from [getfoundry.sh](https://getfoundry.sh/)
2. **Base Sepolia RPC**: Get a free RPC URL from [Alchemy](https://www.alchemy.com/) or use the public endpoint
3. **Test Funds**:
   - Base Sepolia ETH from [faucet](https://www.coinbase.com/faucets/base-ethereum-goerli-faucet)
   - Base Sepolia USDC from [Circle faucet](https://faucet.circle.com/)

## Setup

1. Clone the repository:
```bash
git clone <repo-url>
cd gas-benchmark-scripts
```

2. Install dependencies:
```bash
forge install
```

3. Create `.env` file:
```bash
cp .env.example .env
```

4. Add your private key to `.env`:
```bash
PRIVATE_KEY=0x...
```

## Running Benchmarks

### EOA Benchmarks

**Simple Transfers:**
```bash
forge script script/BenchmarkEOA.s.sol --rpc-url base-sepolia --broadcast
```
Performs ETH and USDC transfers from an EOA.

**Uniswap V4 Swap:**
```bash
forge script script/BenchmarkEOAV4Swap.s.sol --rpc-url base-sepolia --broadcast
```
Swaps 0.01 USDC for WETH using Uniswap V4 directly from an EOA.

### ERC-4337 K1 (ECDSA) Benchmarks

**Simple Transfers:**
```bash
forge script script/Benchmark4337K1.s.sol --rpc-url base-sepolia --broadcast
```

**Uniswap V4 Swap:**
```bash
forge script script/Benchmark4337K1V4Swap.s.sol --rpc-url base-sepolia --broadcast
```

### ERC-4337 R1 Precompile Benchmarks

**Simple Transfers:**
```bash
forge script script/Benchmark4337R1Precompile.s.sol --rpc-url base-sepolia --broadcast
```

**Uniswap V4 Swap:**
```bash
forge script script/Benchmark4337R1PrecompileV4Swap.s.sol --rpc-url base-sepolia --broadcast
```

### ERC-4337 R1 FCL (No Precompile) Benchmarks

**Simple Transfers:**
```bash
forge script script/Benchmark4337R1FCL.s.sol --rpc-url base-sepolia --broadcast
```

**Uniswap V4 Swap:**
```bash
forge script script/Benchmark4337R1FCLV4Swap.s.sol --rpc-url base-sepolia --broadcast
```

## Reading Results

After running a script, you'll see transaction hashes in the output. View them on [Base Sepolia Basescan](https://sepolia.basescan.org/).

### Identifying the Swap Transaction

For ERC-4337 scripts that perform swaps, two transactions are broadcast:
1. **Approve** - Lower gas (~150k-170k)
2. **Swap** - Higher gas (~220k-250k for 4337, ~130k for EOA)

To confirm which is the swap:
1. Check the **Logs** tab for a `Swap` event from PoolManager (`0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`)
2. Check **Internal Txns** for calls to PoolSwapTest (`0x8B5bcC363ddE2614281aD875bad385E0A785D3B9`)
3. Check **State** tab for USDC decrease and WETH increase

## Project Structure

```
├── script/
│   ├── BenchmarkEOA.s.sol                      # EOA transfers
│   ├── BenchmarkEOAV4Swap.s.sol               # EOA V4 swap
│   ├── Benchmark4337K1.s.sol                   # 4337 K1 transfers
│   ├── Benchmark4337K1V4Swap.s.sol            # 4337 K1 V4 swap
│   ├── Benchmark4337R1Precompile.s.sol        # 4337 R1 (precompile) transfers
│   ├── Benchmark4337R1PrecompileV4Swap.s.sol  # 4337 R1 (precompile) V4 swap
│   ├── Benchmark4337R1FCL.s.sol               # 4337 R1 (FCL only) transfers
│   └── Benchmark4337R1FCLV4Swap.s.sol         # 4337 R1 (FCL only) V4 swap
├── src/
│   └── modified-wallet/                        # FCL-only wallet implementations
├── lib/                                        # Dependencies (forge install)
├── broadcast/                                  # Deployment artifacts
└── foundry.toml                               # Foundry configuration
```

## Key Contracts & Addresses (Base Sepolia)

| Contract | Address |
|----------|---------|
| USDC | `0x036CbD53842c5426634e7929541eC2318f3dCF7e` |
| WETH | `0x4200000000000000000000000000000000000006` |
| EntryPoint v0.6 | `0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789` |
| PoolSwapTest (V4) | `0x8B5bcC363ddE2614281aD875bad385E0A785D3B9` |
| PoolManager (V4) | `0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408` |
