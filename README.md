# Education-Microgrants

Education-Microgrants is a simple, on-chain microgrant system designed for students in underserved areas. Donors contribute STX into a shared treasury, and students receive small grants that are released when they meet clear learning or achievement milestones.

The system is modeled as two independent Clarity smart contracts (no cross-contract calls):

- `grant-treasury` – Manages the donation pool, student registrations, milestones, and funds disbursement.
- `achievement-validator` – Records verifiable student achievements such as enrollment, course completion, and spending receipts from approved vendors.

> Note: These contracts are designed as a reference implementation. In a production deployment you would carefully tune access control, upgrade strategies, and governance.

## High-level design

### Roles

- **Donor** – Any principal that donates STX into the treasury.
- **Student** – A principal registered to receive microgrants and have milestones tracked.
- **Validator** – A trusted principal (teacher, NGO, school) allowed to record achievements in the validator contract.
- **Admin / Program Operator** – A principal responsible for configuring the system (registering students, defining milestones, managing validators, and triggering payouts).

### Contract separation

To keep responsibilities clear and the implementation simple, we use two contracts without any cross-contract calls:

1. **`grant-treasury`**
   - Maintains the STX donation pool.
   - Tracks registered students and their awarded / redeemed amounts.
   - Stores milestone definitions per student (label, target amount, status flags).
   - Disburses STX to a student (or vendor) when a milestone is marked as achieved and unpaid.

2. **`achievement-validator`**
   - Manages a registry of trusted validators.
   - Records student enrollment, course progress, and completion.
   - Stores hashed receipts for spending with approved vendors.
   - Exposes read-only views that off-chain processes can use to decide when to mark milestones as achieved in the treasury contract.

Off-chain tools or governance processes can read both contracts and decide when to:

- Mark milestones as achieved in `grant-treasury`.
- Trigger a disbursement from `grant-treasury` to the student or a vendor.

## Key features

### grant-treasury

- Accepts STX donations into a shared pool.
- Allows an admin to:
  - Register / update student metadata.
  - Define milestones for a student with a target grant amount.
  - Mark milestones as achieved.
  - Disburse funds for achieved milestones.
- Tracks global totals:
  - `total-donated` – Total STX ever donated.
  - `total-withdrawn` – Total STX sent out to students or vendors.

### achievement-validator

- Allows an admin to register and revoke trusted validators.
- Allows validators to:
  - Record student enrollment for a given program or course.
  - Mark a course or program as completed.
  - Attach hashed receipts for purchases from approved vendors.
- Provides read-only views for:
  - Student enrollment and completion status.
  - Receipt hashes per student.

## Project layout

This project was created with [Clarinet](https://docs.hiro.so/clarinet). Important paths:

- `Clarinet.toml` – Clarinet project configuration.
- `contracts/` – Clarity smart contracts for this project.
  - `grant-treasury.clar` – Treasury and milestone-based disbursement logic.
  - `achievement-validator.clar` – Achievement and receipt recording logic.
- `tests/` – Placeholder for Clarinet tests.
- `package.json` – Node.js metadata and helper scripts (e.g. to run `clarinet check`).

## Development

### Requirements

- [Clarinet CLI](https://docs.hiro.so/clarinet) installed and available on your PATH.
- Node.js (optional, for running NPM scripts that wrap Clarinet commands).

### Install dependencies (optional)

```bash
npm install
```

Clarinet itself is installed globally; this repository does not bundle it as a dependency.

### Check contracts

From the project root:

```bash
clarinet check
```

Or via NPM script:

```bash
npm run check
```

### Project lifecycle

1. Donors call the treasury contract to deposit STX into the shared pool.
2. The program admin registers students and sets up milestones for each student in `grant-treasury`.
3. Validators record enrollments, completions, and receipts in `achievement-validator`.
4. Off-chain processes (or the program admin) review validator data and, when milestones are met, mark milestones as achieved in `grant-treasury`.
5. The admin calls a disbursement function in `grant-treasury` to send STX to the student or to a vendor on behalf of the student.

## Security notes

- This reference implementation keeps logic straightforward for readability. Access control is intentionally simple and may not be sufficient for real-world deployments.
- There are no cross-contract calls or traits; coordination between contracts is done off-chain.
- Before production use, add comprehensive tests, governance processes, and audits.
