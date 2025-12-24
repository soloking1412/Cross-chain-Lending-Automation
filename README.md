# Cross-Chain Lending Optimizer

Automated yield optimization vault using Reactive Network to monitor and rebalance funds across DeFi lending pools.

## Overview

Monitors multiple lending pools (Aave V3) and automatically rebalances capital when yield differentials exceed configurable thresholds. Built with Reactive Network's event-driven architecture for gas-efficient automation.

## Architecture

```
User Deposits → Vault → [Pool A | Pool B]
                            ↓
                    Reactive Monitor
                    (Yield Analysis)
                            ↓
                    Auto Rebalance
```

**Vault (Sepolia)**: User deposits, pool management, rebalancing execution
**Monitor (Reactive)**: Event subscriptions, yield tracking, callback triggers

## Quick Start

```bash
forge install
forge build
forge test
```

## Deployment

```bash
# Setup
cp .env.example .env
# Edit with your keys

# Deploy vault
forge script script/DeployVault.s.sol --rpc-url sepolia --broadcast

# Deploy monitor
forge script script/DeployMonitor.s.sol --rpc-url reactive --broadcast

# Configure
forge script script/ConfigureVault.s.sol --rpc-url sepolia --broadcast
forge script script/ConfigureMonitor.s.sol --rpc-url reactive --broadcast
```

## Usage

**Deposit:**
```solidity
IERC20(asset).approve(vault, amount);
vault.deposit(amount);
```

**Withdraw:**
```solidity
vault.withdraw(shares);
```

**Update Strategy:**
```solidity
monitor.updateConfig(
    200,      // 2% yield threshold
    1000e6,   // min amount
    100       // check interval
);
```

## Configuration

`.env` parameters:
```bash
SEPOLIA_RPC_URL=
REACTIVE_RPC_URL=https://kopli-rpc.reactive.network
SEPOLIA_PRIVATE_KEY=
REACTIVE_PRIVATE_KEY=

ASSET_ADDRESS=0x94a9D9AC8a22534E3FaCa9F4e7F2E2cf85d5E4C8  # USDC Sepolia
POOL_A_ADDRESS=0x6Ae43d3271ff6888e7Fc43Fd7321a503ff738951  # Aave V3
REACTIVE_SERVICE_ADDRESS=0x0000000000000000000000000000000000FFFFF9
```

## Testing

```bash
forge test -vv
# 23 tests covering:
# - Vault operations (deposits, withdrawals)
# - Yield extraction from events
# - Rebalancing logic
# - Access control
```

## Security

- Reentrancy protection on state changes
- Owner-only configuration
- Callback authentication
- Recommend professional audit before mainnet

## Tech Stack

- Solidity 0.8.20
- Foundry
- OpenZeppelin
- Reactive Network
- Aave V3

## License

MIT
