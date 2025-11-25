## Overview

This pull request adds the initial smart contract implementation for the Education-Microgrants system. It introduces a donation-backed treasury and a validator-driven achievement registry while keeping the two contracts independent (no cross-contract calls).

## Changes

- Added `contracts/grant-treasury.clar`
  - Manages a shared STX donation pool.
  - Registers students and tracks aggregate grant amounts.
  - Allows the admin to define milestone-based microgrants per student.
  - Disburses STX for achieved milestones to a student or vendor.
- Added `contracts/achievement-validator.clar`
  - Maintains a registry of trusted validators.
  - Records student enrollments and program completion.
  - Stores hashed spending receipts linked to students and vendors.
- Updated `Clarinet.toml` with contract entries for both new contracts.
- Extended `package.json` with a `check` script that runs `clarinet check`.

## How it works

- Donors send STX into the treasury by calling `donate` on `grant-treasury`.
- The program admin:
  - Sets the contract admin once using `set-admin`.
  - Registers students and defines milestones with associated grant amounts.
  - Marks milestones as achieved and disburses funds when appropriate.
- Validators in `achievement-validator`:
  - Are added and removed by the admin.
  - Record student enrollments and completions for specific programs.
  - Attach hashed receipts for purchases made with approved vendors.
- Off-chain tooling or governance can:
  - Read achievement data from `achievement-validator`.
  - Decide when to call `mark-milestone-achieved` and `disburse-milestone` in `grant-treasury`.

## Testing

From the project root:

```bash
clarinet check
```

or, using the NPM script:

```bash
npm run check
```

Both contracts currently pass `clarinet check` (with informational warnings about unchecked inputs that can be tightened later if needed).

## Follow-ups

- Add unit tests for both contracts using the existing Vitest + Clarinet SDK setup.
- Refine access control and validation rules based on real-world program policies.
- Expand documentation with concrete usage examples and transaction flows.
