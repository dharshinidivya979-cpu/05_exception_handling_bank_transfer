# Module 05: Exception Handling
**Mini project:** Bank Money Transfer with Error Log
**Script:** `05_exception_handling_bank_transfer.sql`
**Database created:** `m5_bank_db`

## What this project does
Transfers money between accounts safely. Every failure is rolled back and written to `error_log`.

## Tables
`accounts`, `account_txn` (successful transfers), `error_log` (failed attempts)

## Topic mapping
| Oracle PL/SQL | MySQL used here |
|---|---|
| `NO_DATA_FOUND` (predefined) | `HANDLER FOR NOT FOUND` in `sp_get_balance` |
| `DUP_VAL_ON_INDEX` (predefined) | `HANDLER FOR 1062` in `sp_add_account` |
| Non-predefined exception | `HANDLER FOR 3819` (CHECK constraint failed) |
| User-defined exception and `RAISE` | `SIGNAL SQLSTATE '45000'` in `sp_transfer` |
| `RAISE_APPLICATION_ERROR` | `SIGNAL ... SET MYSQL_ERRNO = 20001, MESSAGE_TEXT = ...` |
| Multiple exceptions | Several `DECLARE HANDLER` lines in one block |
| Re-raise | `RESIGNAL` in `sp_withdraw_resignal` |

## How to run
Execute the whole file. The block of `CALL` lines at the bottom tests every case.

## What you should see
- `sp_transfer(101, 102, 10000)` returns SUCCESS.
- The next four transfers return FAILED with messages: insufficient funds, amount must be greater than zero, receiver not found, same account.
- At the end, `accounts`, `account_txn` and `error_log` show the final state. Failed transfers appear only in `error_log`.

## Notes for the video
- `GET DIAGNOSTICS` reads the error number and message inside a handler.
- Failed transfers leave the balances unchanged because of `ROLLBACK`.
