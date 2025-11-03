## Overview

This PR introduces the subscription vault contract that provides secure asset management for subscription-based services with automated payment processing and privacy-preserving features.

## Changes

### Smart Contract
- **subscription-vault.clar** (300 lines)
  - Secure vault for STX deposits and withdrawals
  - Subscription creation and lifecycle management
  - Automated payment processing with platform fees
  - Provider earnings tracking and claiming
  - Time-based subscription expiration

### Key Features

**Vault Management**
- STX deposits into secure contract-controlled vault
- Balance tracking per user
- Withdrawal functionality with security checks
- Vault pause mechanism for emergencies

**Subscription System**
- Create subscriptions with custom duration and amounts
- Automatic payment deduction from vault balances
- Platform fee calculation (configurable, default 5%)
- Auto-renew capability for seamless continuity
- Subscription cancellation by subscribers

**Payment Processing**
- Payment history tracking (total paid, payment count, timestamps)
- Provider earnings accumulation
- Claim earnings functionality for service providers
- Minimum subscription amount enforcement (default 1 STX)

**Privacy Features**
- Off-chain payment details with on-chain verification
- Minimal data exposure
- Subscriber-controlled subscription management

## Technical Details

- 10 error constants for comprehensive error handling
- 5 data maps for subscriptions, balances, earnings, and tracking
- 4 configuration variables (subscription ID, pause state, minimums, fees)
- 3 private helper functions for calculations
- No external contract dependencies
- Clean separation between vault, subscription, and admin functions

## Testing

Contract passes `clarinet check` with only standard warnings for unchecked input (expected for public functions).
