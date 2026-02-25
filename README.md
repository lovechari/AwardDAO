# AwardDAO

Industry recognition protocol built on the Stacks blockchain. AwardDAO enables permissionless creation of award pools, community-driven nominations with stake-backed accountability, and on-chain voting to determine winners — with automatic prize distribution upon finalization.

---

## Features

- **Award Pool Creation** — Anyone can create a named award with configurable nomination and voting windows, plus an optional STX seed prize.
- **Stake-Backed Nominations** — Nominators lock 1 STX per nomination, returned after finalization, disincentivizing spam.
- **Proof-of-Stake Voting** — Voters must hold a minimum balance of 0.5 STX to participate. One vote per address per award.
- **Permissionless Phase Transitions** — Moving from nomination to voting, and finalizing a winner, can be triggered by any caller once the relevant deadline passes.
- **On-Chain Prize Distribution** — The full prize pool is transferred directly to the winning nominee upon finalization.
- **Stake Reclamation** — Nominators reclaim their locked stake after the award is finalized.
- **Creator Controls** — Award creators can extend nomination or voting deadlines before the respective phase closes.
- **No Self-Nominations or Self-Votes** — Enforced at the contract level.

---

## Contract Overview

### Governance Parameters

| Parameter | Value | Description |
|---|---|---|
| `MIN-NOMINATION-STAKE` | 1,000,000 microSTX | Stake locked per nomination |
| `MIN-VOTING-STAKE` | 500,000 microSTX | Minimum balance to vote |
| `MAX-NOMINATIONS-PER-AWARD` | 50 | Cap on nominations per award |
| `MIN-NOMINATION-PERIOD` | 144 blocks (~1 day) | Minimum nomination window |
| `MIN-VOTING-PERIOD` | 144 blocks (~1 day) | Minimum voting window |
| `MAX-PERIOD` | 52,560 blocks (~1 year) | Maximum window duration |

### Award States

| State | Value | Description |
|---|---|---|
| `STATE-NOMINATION-OPEN` | `u0` | Accepting nominations |
| `STATE-VOTING-OPEN` | `u1` | Accepting votes |
| `STATE-FINALIZED` | `u2` | Winner declared, prize paid |

---

## Contract Functions

### Award Management

#### `create-award`

```
(create-award name description category nom-duration vote-duration initial-prize)
```

Creates a new award pool. The nomination window opens immediately at the current block height.

| Parameter | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Award name |
| `description` | `string-ascii 256` | Award description |
| `category` | `string-ascii 32` | Industry category label |
| `nom-duration` | `uint` | Nomination window length in blocks |
| `vote-duration` | `uint` | Voting window length in blocks |
| `initial-prize` | `uint` | Optional STX seed for the prize pool in microSTX (pass `u0` for none) |

Returns `(ok award-id)`.

---

#### `contribute-to-prize`

```
(contribute-to-prize award-id amount)
```

Adds STX to an existing award's prize pool. Can be called by anyone before finalization.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Target award |
| `amount` | `uint` | microSTX to contribute |

Returns `(ok true)`.

---

### Nominations

#### `nominate`

```
(nominate award-id nominee title description)
```

Nominates a principal for an award. The caller locks `MIN-NOMINATION-STAKE` (1 STX), which is refunded after finalization. A principal may only be nominated once per award. Self-nominations are rejected.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Target award |
| `nominee` | `principal` | Address being nominated |
| `title` | `string-ascii 64` | Nomination title |
| `description` | `string-ascii 256` | Nomination rationale |

Returns `(ok nomination-id)`.

---

#### `open-voting`

```
(open-voting award-id)
```

Permissionless transition that advances the award from `NOMINATION-OPEN` to `VOTING-OPEN`. Callable by anyone once the nomination deadline has passed and at least one nomination exists.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Target award |

Returns `(ok true)`.

---

### Voting

#### `vote`

```
(vote award-id nomination-id)
```

Casts a vote for a nomination. Requires the voter to hold at least `MIN-VOTING-STAKE` (0.5 STX), verified via a round-trip transfer. Each address may vote once per award. Voters cannot vote for their own nomination.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Target award |
| `nomination-id` | `uint` | Nomination to vote for |

Returns `(ok true)`.

---

### Finalization

#### `finalize-award`

```
(finalize-award award-id claimed-winner-id)
```

Permissionless finalization. Callable by anyone after the voting window closes. The caller supplies the nomination ID with the highest vote count (determined off-chain). The contract verifies the nomination belongs to the award, marks the award finalized, and transfers the full prize pool to the winning nominee.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Target award |
| `claimed-winner-id` | `uint` | Nomination ID of the claimed winner |

Returns `(ok claimed-winner-id)`.

---

#### `reclaim-stake`

```
(reclaim-stake award-id)
```

Returns the locked nomination stake to the calling nominator. Only callable after the award is finalized. Each nominator may reclaim exactly once.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Finalized award |

Returns `(ok amount)` where `amount` is the microSTX returned.

---

### Creator Admin

#### `extend-nomination-period`

```
(extend-nomination-period award-id extra-blocks)
```

Extends the nomination deadline. Only the award creator may call this, and only while the award is still in `NOMINATION-OPEN` state.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Target award |
| `extra-blocks` | `uint` | Additional blocks to add |

Returns `(ok true)`.

---

#### `extend-voting-period`

```
(extend-voting-period award-id extra-blocks)
```

Extends the voting deadline. Only the award creator may call this, and only while the award is in `VOTING-OPEN` state.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | Target award |
| `extra-blocks` | `uint` | Additional blocks to add |

Returns `(ok true)`.

---

### Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-award` | `award-id` | Full award record or `none` |
| `get-nomination` | `nomination-id` | Full nomination record or `none` |
| `get-nomination-by-nominee` | `award-id, nominee` | Nomination record by nominee address or `none` |
| `get-voter-vote` | `award-id, voter` | Vote record for a voter or `none` |
| `get-contribution` | `award-id, contributor` | Contribution record or `none` |
| `get-nominator-stake` | `award-id, nominator` | Stake record or `none` |
| `get-award-count` | — | Total awards created |
| `get-nomination-count-global` | — | Total nominations created |
| `get-award-state` | `award-id` | `"nomination-open"`, `"voting-open"`, or `"finalized"` |
| `get-prize-pool` | `award-id` | Prize pool in microSTX |
| `get-vote-count` | `nomination-id` | Vote count for a nomination |
| `get-winner` | `award-id` | Winning nomination record for a finalized award or `none` |
| `is-nomination-open` | `award-id` | `true` if nomination window is currently active |
| `is-voting-open` | `award-id` | `true` if voting window is currently active |
| `has-voted` | `award-id, voter` | `true` if the address has already voted |
| `is-nominated` | `award-id, nominee` | `true` if the address is already nominated |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller is not permitted to perform this action |
| `u101` | `ERR-AWARD-NOT-FOUND` | No award exists with the given ID |
| `u102` | `ERR-AWARD-ALREADY-EXISTS` | Award ID conflict |
| `u103` | `ERR-NOMINATION-NOT-FOUND` | No nomination exists with the given ID |
| `u104` | `ERR-ALREADY-NOMINATED` | Nominee is already nominated in this award |
| `u105` | `ERR-ALREADY-VOTED` | Caller has already voted in this award |
| `u106` | `ERR-VOTING-CLOSED` | Voting is not currently open |
| `u107` | `ERR-VOTING-OPEN` | Action requires voting to be closed |
| `u108` | `ERR-NOMINATIONS-CLOSED` | Nomination window is not currently open |
| `u109` | `ERR-NOMINATIONS-OPEN` | Action requires nominations to be closed |
| `u110` | `ERR-INVALID-PERIOD` | Duration is below minimum or above maximum |
| `u111` | `ERR-WINNER-ALREADY-SET` | Award has already been finalized |
| `u112` | `ERR-NO-NOMINATIONS` | Cannot open voting with zero nominations |
| `u113` | `ERR-INSUFFICIENT-STAKE` | Caller does not hold required stake |
| `u114` | `ERR-SELF-NOMINATION` | Cannot nominate yourself |
| `u115` | `ERR-SELF-VOTE` | Cannot vote for yourself |
| `u116` | `ERR-AWARD-FINALIZED` | Award is already finalized |
| `u117` | `ERR-INVALID-STRING` | String input validation failure |
| `u118` | `ERR-MAX-NOMINATIONS` | Award has reached the nomination cap |
| `u119` | `ERR-NOT-NOMINEE` | Claimed winner does not belong to this award |
| `u120` | `ERR-TRANSFER-FAILED` | STX transfer failed or stake already reclaimed |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for test scripts)
- A [Hiro Wallet](https://wallet.hiro.so/) funded with STX for mainnet or testnet deployment

### Install Clarinet

```bash
# macOS
brew install clarinet

# Linux / WSL
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Set Up the Project

```bash
git clone <your-repo-url>
cd award-dao
clarinet check
```

`clarinet check` validates the Clarity contract syntax and types.

---

## Running Tests

```bash
clarinet test
```

To run tests with a full execution trace:

```bash
clarinet test --coverage
```

---

## Local Development with the Console

Launch an interactive Clarinet console to call functions against a local simulated chain:

```bash
clarinet console
```

Example session:

```clarity
;; Create an award with a 200-block nomination window and 200-block voting window
(contract-call? .award-dao create-award
  "Best DeFi Protocol 2026"
  "Recognizing outstanding innovation in decentralized finance"
  "DeFi"
  u200
  u200
  u5000000
)

;; Nominate a principal
(contract-call? .award-dao nominate
  u0
  'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG
  "Innovative AMM Design"
  "Pioneered a capital-efficient automated market maker with novel fee mechanics"
)

;; Check award state
(contract-call? .award-dao get-award-state u0)
```

---

## Deployment

### Testnet

1. Configure your testnet account in `settings/Testnet.toml`:

```toml
[network]
name = "testnet"

[accounts.deployer]
mnemonic = "your testnet wallet mnemonic here"
```

2. Deploy using Clarinet:

```bash
clarinet deployments apply --testnet
```

3. Verify the deployment on the [Stacks Testnet Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet

1. Configure your mainnet account in `settings/Mainnet.toml`:

```toml
[network]
name = "mainnet"

[accounts.deployer]
mnemonic = "your mainnet wallet mnemonic here"
```

2. Deploy:

```bash
clarinet deployments apply --mainnet
```

3. Verify the deployment on the [Stacks Explorer](https://explorer.hiro.so/).

---

## Typical Award Lifecycle

```
create-award
     |
     v
[NOMINATION-OPEN] <-- extend-nomination-period (creator only)
     |
     | (after nomination-end block, at least 1 nomination)
     v
open-voting  (permissionless)
     |
     v
[VOTING-OPEN] <-- extend-voting-period (creator only)
     |
     | (after voting-end block)
     v
finalize-award  (permissionless, caller supplies winning nomination-id)
     |
     v
[FINALIZED]
     |
     | (prize transferred to winner automatically)
     |
     v
reclaim-stake  (each nominator reclaims their 1 STX)
```

---

## Security Considerations

- **Permissionless finalization** relies on off-chain tallying to identify the highest-voted nomination. There is no on-chain iteration over all nominations to find the maximum. Callers are expected to read nomination vote counts via `get-vote-count` before submitting `finalize-award`. If an incorrect winner is submitted, the contract only checks that the nomination belongs to the award — it does not verify it has the most votes. Deploy with appropriate community coordination processes.
- **Stake round-trip for voting** uses a STX transfer to the contract and back as a balance check. This is an approximation; it confirms the voter holds the required balance at vote time but does not lock or burn any STX.
- **Checks-Effects-Interactions** pattern is applied in `reclaim-stake`: the refunded flag is set before the STX transfer to prevent reentrancy-style double reclaims.
- The `CONTRACT-OWNER` constant is set to `tx-sender` at deploy time and is not currently used for any privileged operations in the public interface. All admin functions are scoped to the individual award creator.

---

## License

MIT