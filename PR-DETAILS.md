## Description

This PR introduces a complete stormwater retention credit trading system built on the Stacks blockchain. The implementation enables property owners to earn tradable credits based on verified rooftop detention performance during actual storm events.

## Smart Contracts Implemented

### 1. Asset Registry (`asset-registry.clar`)
- Registers blue/green roofs with design specifications
- Tracks storage capacity, outlet configuration, and physical characteristics
- Manages maintenance records and asset verification
- Supports ownership transfers and operator authorization
- 262 lines of Clarity code

### 2. Rainfall Oracle (`rainfall-oracle.clar`)
- Ingests precipitation data from authorized reporters
- Records storm events with intensity and duration metrics
- Maintains gauge location registry
- Links storm events to geographic locations
- 268 lines of Clarity code

### 3. Detention Metrics (`detention-metrics.clar`)
- Calculates performance metrics per storm event
- Computes peak flow reduction and time-to-peak delay
- Compares actual vs. design performance targets
- Maintains performance history for each asset
- 261 lines of Clarity code

### 4. Credit Issuance (`credit-issuance.clar`)
- Mints retention credits based on verified performance
- Manages credit balances and transfers
- Supports credit retirement for regulatory compliance
- Tracks total issuance and circulating supply
- 284 lines of Clarity code

### 5. Operations Bounties (`operations-bounties.clar`)
- Posts bounties for inspections and maintenance
- Manages claim submissions with evidence
- Verifies claims and distributes rewards
- Incentivizes proper system maintenance
- 327 lines of Clarity code

## Key Features

**Performance-Based Verification**
- Credits only issued for actual storm event performance
- Integration with real-world precipitation data
- Transparent on-chain performance history

**Market Infrastructure**
- Credit transfer and trading capabilities
- Retirement mechanism for regulatory use
- Price tracking and market data

**Maintenance Incentives**
- Bounty system rewards upkeep activities
- Evidence-based claim verification
- Worker reputation tracking

**Access Control**
- Role-based authorization (operators, calculators, verifiers, reporters)
- Owner-controlled asset management
- Contract owner administrative functions

## Technical Highlights

- **No cross-contract calls**: Each contract operates independently
- **Clean data structures**: Efficient map designs with proper indexing
- **Authorization patterns**: Secure role-based access control
- **Performance tracking**: Complete audit trail for all metrics
- **Scalability**: List-based aggregation for multi-asset tracking

## Testing Approach

All contracts pass `clarinet check` with clean syntax validation. The implementation includes:
- Comprehensive read-only functions for data access
- Input validation on all public functions
- Error handling with descriptive error codes
- State management through data maps and variables

## Business Logic

1. Property owner registers roof asset with design specs
2. Authorized reporters submit storm event data
3. Calculator evaluates actual detention performance
4. Credits minted proportional to volume detained and performance score
5. Credits tradable between parties or retired for compliance
6. Maintenance bounties ensure long-term system health

## Future Enhancements

- Integration with municipal stormwater utilities
- Advanced performance scoring algorithms
- Multi-jurisdiction credit recognition
- API for external data feeds
- Dashboard for asset owners and regulators

## Deployment Notes

Contracts are ready for testnet deployment. Each contract maintains independent state with clear interfaces for interaction. Recommended deployment sequence: asset-registry → rainfall-oracle → detention-metrics → credit-issuance → operations-bounties.
