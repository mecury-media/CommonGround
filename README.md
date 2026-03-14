# CommonGround

**Version:** 1.0.0

CommonGround is a transparent residential-association governance layer built on the Stacks blockchain using Clarity smart contracts. It manages bylaw proposals, dues collection, and shared-amenity decisions for residential communities entirely on-chain, replacing opaque HOA processes with verifiable, trustless governance.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Getting Started](#getting-started)
- [Contract Functions](#contract-functions)
  - [Admin Management](#admin-management)
  - [Membership](#membership)
  - [Dues Governance](#dues-governance)
  - [Proposals and Voting](#proposals-and-voting)
  - [Amenity Management](#amenity-management)
  - [Configuration](#configuration)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Constants Reference](#constants-reference)
- [Deployment](#deployment)
- [License](#license)

---

## Overview

Residential associations (HOAs, co-ops, condominiums) typically rely on manual, paper-based governance. CommonGround moves the core operations on-chain:

- **Bylaw changes** are proposed and voted on by registered members.
- **Dues collection** flows into a contract-managed treasury with a full payment ledger.
- **Shared-amenity reservations** (pool, gym, clubhouse) are tracked transparently.

The contract owner (deployer) appoints board admins who manage day-to-day operations. Any active member can create proposals and vote. Proposal outcomes are finalized automatically once the voting window closes, and dues-related proposals auto-update the dues amount upon passage.

---

## Features

- **Role-based access control** -- Contract owner, board admins, and community members each have distinct permissions.
- **On-chain proposal lifecycle** -- Create, vote, and finalize proposals across three categories: bylaws, dues, and amenities.
- **Automated dues governance** -- Passed dues proposals automatically update the association's dues amount.
- **Treasury management** -- Dues payments accumulate in a contract-held treasury with admin-controlled withdrawals.
- **Payment ledger** -- Every dues payment is recorded with a per-member payment history and count.
- **Amenity reservation system** -- Members can reserve shared amenities for a specified block duration, with automatic expiration.
- **Configurable voting period** -- Admins can adjust the voting window (default ~7 days at 10 min/block).

---

## Architecture

```
Contract Owner (deployer)
    |
    +-- Board Admins (appointed by owner)
    |       |-- Add/deactivate members
    |       |-- Set dues amount
    |       |-- Register amenities
    |       |-- Withdraw from treasury
    |       |-- Configure voting period
    |
    +-- Community Members (registered by admins)
            |-- Pay dues
            |-- Create proposals
            |-- Vote on proposals
            |-- Reserve amenities
```

**Data maps:**

| Map | Key | Purpose |
|---|---|---|
| `admins` | `principal` | Board administrator registry |
| `members` | `principal` | Member profiles (join date, dues status, active flag) |
| `proposals` | `uint` | Governance proposals with vote tallies |
| `votes` | `{proposal-id, voter}` | Per-member vote record |
| `amenities` | `uint` | Shared amenity registry with reservation state |
| `payment-history` | `{payer, payment-id}` | Individual payment amounts |
| `payment-count` | `principal` | Total payments made per member |

---

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for mainnet/testnet deployment)
- Node.js 18+ (optional, for integration testing)

### Installation

1. Install Clarinet if you have not already:

```bash
curl -sL https://raw.githubusercontent.com/hirosystems/clarinet/main/install.sh | sh
```

2. Create a new Clarinet project:

```bash
clarinet new commonground
cd commonground
```

3. Place the contract source file in the `contracts/` directory:

```bash
cp path/to/commonground.clar contracts/commonground.clar
```

4. Register the contract in `Clarinet.toml` under `[contracts]`:

```toml
[contracts.commonground]
path = "contracts/commonground.clar"
clarity_version = 2
epoch = 2.5
```

5. Validate the contract syntax:

```bash
clarinet check
```

### Running Tests

Write tests in the `tests/` directory using Vitest and the Clarinet SDK:

```bash
clarinet test
```

Launch an interactive REPL to call functions manually:

```bash
clarinet console
```

---

## Contract Functions

### Admin Management

| Function | Parameters | Access | Description |
|---|---|---|---|
| `add-admin` | `new-admin: principal` | Contract owner only | Grants board admin privileges to the specified principal. |
| `remove-admin` | `admin: principal` | Contract owner only | Revokes board admin privileges from the specified principal. |

### Membership

| Function | Parameters | Access | Description |
|---|---|---|---|
| `add-member` | `new-member: principal` | Admin or owner | Registers a new community member. Sets `joined-at` and `dues-paid-through` to the current block height and marks the member as active. Increments the total member count. |
| `deactivate-member` | `member: principal` | Admin or owner | Sets a member's `is-active` flag to `false` and decrements the member count. Does not delete the member record. |

### Dues Governance

| Function | Parameters | Access | Description |
|---|---|---|---|
| `set-dues-amount` | `amount: uint` | Admin or owner | Directly sets the quarterly dues amount in microSTX. The amount must be greater than zero. |
| `pay-dues` | _(none)_ | Active member | Transfers the current dues amount from the caller to the contract treasury. Extends `dues-paid-through` by one voting period. Records the payment in the payment ledger. |
| `withdraw-treasury` | `amount: uint, recipient: principal` | Admin or owner | Transfers the specified amount of microSTX from the contract treasury to the recipient. Fails if the amount exceeds the tracked treasury balance. |

### Proposals and Voting

| Function | Parameters | Access | Description |
|---|---|---|---|
| `create-proposal` | `title: string-ascii(80), description: string-ascii(256), category: uint, new-value: uint` | Active member | Creates a new governance proposal. The `category` must be one of `CATEGORY_BYLAW (u1)`, `CATEGORY_DUES (u2)`, or `CATEGORY_AMENITY (u3)`. The `new-value` field is interpreted based on category (for example, the new dues amount for a dues proposal). The voting window extends from the current block height to `current-height + voting-period`. Returns the proposal ID. |
| `vote` | `proposal-id: uint, in-favor: bool` | Active member | Casts a vote on an open proposal. Each member may vote exactly once per proposal. The vote must be cast before the proposal's `end-height`. Updates the `votes-for` or `votes-against` tally. |
| `finalize-proposal` | `proposal-id: uint` | Anyone | Closes voting on a proposal whose voting period has ended. Sets the status to `STATUS_PASSED` or `STATUS_REJECTED` based on whether `votes-for > votes-against`. If a dues proposal passes, the contract automatically updates the dues amount to the proposal's `new-value`. Returns `true` if the proposal passed. |

### Amenity Management

| Function | Parameters | Access | Description |
|---|---|---|---|
| `register-amenity` | `name: string-ascii(40), description: string-ascii(120)` | Admin or owner | Registers a new shared amenity (pool, gym, clubhouse, etc.) and marks it as available. Returns the amenity ID. |
| `reserve-amenity` | `amenity-id: uint, duration: uint` | Active member | Reserves an amenity for the specified number of blocks. The amenity must be currently available or have an expired prior reservation. Sets `reserved-by` to the caller and `reservation-until` to `current-height + duration`. |
| `release-amenity` | `amenity-id: uint` | Admin, owner, or current reserver | Releases a reservation, marking the amenity as available again and clearing the reservation fields. |

### Configuration

| Function | Parameters | Access | Description |
|---|---|---|---|
| `set-voting-period` | `blocks: uint` | Admin or owner | Updates the voting period duration in blocks. The value must be greater than zero. Default is `u1008` (~7 days). |

### Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-proposal` | `proposal-id: uint` | `(optional {...})` | Returns full proposal details including vote tallies and status. |
| `get-member` | `member: principal` | `(optional {...})` | Returns member profile: `joined-at`, `dues-paid-through`, and `is-active`. |
| `get-amenity` | `amenity-id: uint` | `(optional {...})` | Returns amenity details including reservation state. |
| `get-dues-amount` | _(none)_ | `uint` | Returns the current quarterly dues amount in microSTX. |
| `get-treasury-balance` | _(none)_ | `uint` | Returns the current contract treasury balance in microSTX. |
| `get-member-count` | _(none)_ | `uint` | Returns the total number of active members. |
| `get-proposal-count` | _(none)_ | `uint` | Returns the total number of proposals created. |
| `get-amenity-count` | _(none)_ | `uint` | Returns the total number of registered amenities. |
| `has-voted` | `proposal-id: uint, voter: principal` | `bool` | Returns whether the given principal has voted on the specified proposal. |
| `get-voting-period` | _(none)_ | `uint` | Returns the current voting period in blocks. |
| `is-board-admin` | `account: principal` | `bool` | Returns whether the given principal is a board admin. |
| `is-dues-current` | `member: principal` | `bool` | Returns whether the member's dues are paid through the current block height. |
| `get-payment-count` | `member: principal` | `uint` | Returns the total number of dues payments made by the member. |

---

## Error Codes

| Code | Constant | Meaning |
|---|---|---|
| `u1000` | `ERR_UNAUTHORIZED` | Caller lacks permission for this action. |
| `u1001` | `ERR_ALREADY_MEMBER` | The principal is already a registered member. |
| `u1002` | `ERR_NOT_MEMBER` | The principal is not a registered or active member. |
| `u1003` | `ERR_PROPOSAL_NOT_FOUND` | No proposal exists with the given ID. |
| `u1004` | `ERR_VOTING_CLOSED` | The proposal's voting period has ended or the proposal is not active. |
| `u1005` | `ERR_ALREADY_VOTED` | The caller has already cast a vote on this proposal. |
| `u1006` | `ERR_INVALID_AMOUNT` | The provided amount is zero or otherwise invalid. |
| `u1007` | `ERR_INSUFFICIENT_BALANCE` | The treasury does not hold enough STX for the requested withdrawal. |
| `u1008` | `ERR_AMENITY_NOT_FOUND` | No amenity exists with the given ID. |
| `u1009` | `ERR_AMENITY_UNAVAILABLE` | The amenity is currently reserved and the reservation has not expired. |
| `u1010` | `ERR_PROPOSAL_STILL_ACTIVE` | Cannot finalize a proposal whose voting period has not yet ended. |
| `u1011` | `ERR_ALREADY_FINALIZED` | The proposal has already been finalized. |
| `u1012` | `ERR_NOT_ADMIN` | The caller is not a board admin or contract owner. |
| `u1013` | `ERR_INVALID_INPUT` | A required input field is empty or out of the accepted range. |

---

## Constants Reference

| Constant | Value | Description |
|---|---|---|
| `STATUS_ACTIVE` | `u1` | Proposal is open for voting. |
| `STATUS_PASSED` | `u2` | Proposal passed (votes-for > votes-against). |
| `STATUS_REJECTED` | `u3` | Proposal was rejected. |
| `CATEGORY_BYLAW` | `u1` | Proposal concerns a bylaw change. |
| `CATEGORY_DUES` | `u2` | Proposal concerns a dues amount change. |
| `CATEGORY_AMENITY` | `u3` | Proposal concerns a shared-amenity decision. |

---

## Deployment

### Local Development (Devnet)

Start a local Stacks devnet with Clarinet:

```bash
clarinet devnet start
```

This launches a local Stacks node, Bitcoin node, and block explorer. The contract is automatically deployed using the accounts defined in `settings/Devnet.toml`.

### Testnet Deployment

1. Generate or import a Stacks testnet wallet:

```bash
stx make_keychain -t
```

2. Fund the wallet with testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

3. Deploy the contract:

```bash
stx deploy_contract \
  contracts/commonground.clar \
  commonground \
  0 \
  <your-testnet-private-key> \
  -t
```

4. Verify deployment on the [Stacks Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Ensure your wallet has sufficient STX to cover the deployment transaction fee.

2. Deploy the contract:

```bash
stx deploy_contract \
  contracts/commonground.clar \
  commonground \
  0 \
  <your-mainnet-private-key>
```

3. Verify deployment on the [Stacks Explorer](https://explorer.hiro.so/).

**Important:** The deploying wallet becomes the `CONTRACT_OWNER` with permanent elevated privileges (adding/removing admins). Secure this wallet accordingly.

---

## License

This project is provided as-is. Add a license file appropriate for your use case.