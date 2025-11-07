## Summary

This PR introduces two smart contracts for the Overwhelm-Load-Balancer system that helps users manage cognitive load by intelligently monitoring task intake and automatically throttling new commitments when capacity is reached.

## Contracts Added

### 1. bandwidth-meter.clar (273 lines)

Estimates and tracks mental load from calendar events and task complexity.

**Key Features:**
- User load tracking with peak load history
- Task complexity scoring (low, medium, high, critical)
- Calendar event integration with duration-based load calculation
- Configurable capacity thresholds
- Load level categorization (low/medium/high)
- Historical load snapshots
- User-specific configuration options

**Core Functions:**
- `initialize-user()` - Register new user with zero load
- `add-task()` - Add task with complexity and duration
- `complete-task()` - Mark task complete and reduce load
- `add-calendar-event()` - Factor in calendar commitments
- `record-load-snapshot()` - Capture load history
- `get-load-statistics()` - Retrieve comprehensive load data
- `is-overloaded()` - Check if user exceeds high threshold

### 2. auto-throttle.clar (351 lines)

Dynamically limits new tasks and notifications based on current load levels.

**Key Features:**
- Multi-level throttling system (none/low/medium/high/critical)
- Priority-based task admission control
- Notification rate limiting during high load periods
- Manual override capability for urgent situations
- Task queue management with acceptance/rejection tracking
- Configurable recovery rates
- Global and user-specific throttle settings

**Core Functions:**
- `initialize-throttle()` - Set up throttle tracking
- `activate-throttle()` - Enable throttling based on load
- `deactivate-throttle()` - Disable throttling manually
- `check-task-admission()` - Evaluate if task should be accepted
- `request-notification()` - Control notification delivery
- `set-manual-override()` - Temporary bypass throttle
- `configure-throttle()` - Customize throttle behavior

## Technical Details

**Data Structures:**
- Maps for tracking per-user state
- Principal-based access control
- Block height timestamps for history tracking
- String-ascii types for status messages

**Error Handling:**
- Comprehensive error constants
- Input validation (complexity limits, duration checks, priority bounds)
- Owner-only administrative functions

**Load Calculation:**
- Task complexity: 10-100 points
- Calendar events: duration/10 points
- Thresholds: 500 (medium), 750 (high), 1000 (max capacity)

## Validation

✅ All contracts pass `clarinet check` with valid syntax  
✅ Both contracts exceed 150 lines requirement  
✅ No cross-contract calls or trait dependencies  
✅ Clean Clarity syntax with proper data types

## Testing Recommendations

1. Test user initialization and basic load tracking
2. Verify throttle activation at various load levels
3. Validate priority-based task admission logic
4. Confirm notification rate limiting behavior
5. Test manual override functionality
6. Verify load calculation accuracy

## Contract Metrics

| Contract | Lines | Functions | Maps | Constants |
|----------|-------|-----------|------|-----------|
| bandwidth-meter | 273 | 16 | 4 | 11 |
| auto-throttle | 351 | 17 | 5 | 17 |

## Security Considerations

- Owner-only admin functions protected with assertions
- Input validation on all public functions
- No external dependencies or cross-contract calls
- Proper error handling throughout
