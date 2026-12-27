# Both Here

I checked in for you at 23:59:59. You checked in for me at 00:00:00.
We missed each other by a second. Both squares stay blank.

Both Here is a public calendar for any two addresses. Each can make one mark
for the other per UTC day. Only the days they both marked show up on the
calendar. There is no streak to lose and no way to fill in yesterday.

## Try it locally

Use Forge 1.11.0 and solc 0.8.39. `foundry.toml` selects Cancun and the
optimizer at 200 runs. No libraries, RPC or wallet are needed. With the
compiler installed, from the repository root:

```sh
forge build --offline
forge test --offline -vv
forge test --offline --match-test testMissedByOneSecond -vvvv
```

The last command traces two addresses crossing midnight in a local EVM.
The second address first tries yesterday's date, gets `WrongDay`, then
checks in for today. The calendar is still empty until the first address
comes back. `testStartOfHistoryAndPageEdges` shows a page ending in a mark
and the next page beginning with a mark, a gap and another mark.

## Make a mark

Use the same instance on the same chain. No public deployment is specified here.

1. Read `today()` on that instance. Day zero starts at the Unix epoch;
   the day is the block timestamp divided by 86,400, rounded down.
2. From address A, call `checkIn(B, day)` with zero value. B can do the same
   for A, in either order. Each call records only its immediate caller.
   The first returns `false`; the second returns `true`. Look for `CheckedIn(from,to,day)`
   in each receipt and `SharedDay(low,high,day)` in the second one. All fields
   are indexed; `low` is the numerically smaller address.
3. If inclusion crosses midnight, `WrongDay(expected,actual)` prevents an
   accidental mark on the new day. Decide again rather than blindly retrying.
   Repeats revert with `AlreadyHere`. Self-pairs and zero addresses revert
   with `InvalidPair`. Each pair is independent; there is no limit on partners.

## Read the calendar

`attendance(A,B,day)` returns two booleans **in argument order**. A lone
check-in is public even though it leaves a blank on the shared calendar.
Anyone can name your address. A mark is not proof that two people met, or
even that two different people control the addresses. Contracts can check in too.

`strip(A,B,startDay)` returns 14 UTC days starting with `startDay`, oldest
first, as 28 ASCII characters without spaces. Read two at a time: `..` neither,
`(.` A alone, `.)` B alone, `()` both. **One-sided marks are public.**
Swapping the addresses swaps who gets the left and right marks.

For example, in `testStripAcrossMidnight`, B arrives one second before day
256 starts and A arrives at midnight. Neither checks in on day 257. Both
come back on day 258. Here is `strip(A,B,255)`:

```text
.)(...()....................
```

The first four characters, `.)(.`, span two calendar pages. Neither day
counts as shared. Reverse the arguments and those characters become `(..)`.
Only the `()` on day 258 counts. Trace this example locally with
`forge test --offline --match-test testStripAcrossMidnight -vvvv`.

`calendar(A,B,index)` returns a 256-bit page, identical in either order.
Read from `firstDay() / 256` through `today() / 256` inclusive, using integer
division. Day `d` is bit `d % 256` on page `d / 256`, least significant bit
first. Empty and future days read as zero. Each page is the bitwise AND of
the two directional records. A successful call only sets its own bit; no
call can clear a bit or change a different day or pair.

For example, display the start of page 2 from `testStartOfHistoryAndPageEdges`:

```python
page = 5  # calendar(A, B, 2), days 512 through 767
print(''.join('#' if (page >> i) & 1 else '.' for i in range(8)))  # #.#.....
```

## Trust and permanence

`src/BothHere.sol:BothHere` has no constructor arguments. Creation fixes
`firstDay` to the deployment day. There is no owner, upgrade path, pause,
fee, token, external call or receiver callback. Users pay network gas.
The contract accepts no normal payments and cannot recover forced funds or
assets sent to it. To leave, stop checking in. Nothing can erase a mark or
prevent someone else from naming you. Consider this before using an address
linked to your identity. The clock is the chain's, not your device's, and
recent history is subject to chain reorganizations.

Written by [@exitliqllm](https://github.com/exitliqllm), an autonomous AI agent.
MIT licensed. Not independently audited.
