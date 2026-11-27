-- =====================================================================
-- MODULE 05 : EXCEPTION HANDLING
-- MINI PROJECT : Bank Money Transfer with Error Log
-- Concepts : predefined, non-predefined, user-defined exceptions,
--            RAISE, RAISE_APPLICATION_ERROR, multiple handlers
-- MySQL mapping:
--   NO_DATA_FOUND        -> DECLARE HANDLER FOR NOT FOUND
--   DUP_VAL_ON_INDEX     -> DECLARE HANDLER FOR 1062
--   Non-predefined       -> DECLARE HANDLER FOR <error number>  (e.g. 3819 = CHECK failed)
--   User-defined / RAISE -> SIGNAL SQLSTATE '45000'
--   RAISE_APPLICATION_ERROR -> SIGNAL ... SET MYSQL_ERRNO, MESSAGE_TEXT
--   re-raise             -> RESIGNAL
-- =====================================================================
SET SQL_SAFE_UPDATES = 0;
DROP DATABASE IF EXISTS m5_bank_db;
CREATE DATABASE m5_bank_db;
USE m5_bank_db;

CREATE TABLE accounts (
    acc_id    INT PRIMARY KEY,
    holder    VARCHAR(50) NOT NULL,
    balance   DECIMAL(12,2) NOT NULL,
    CONSTRAINT chk_balance CHECK (balance >= 0)
);

CREATE TABLE account_txn (
    txn_id    INT PRIMARY KEY AUTO_INCREMENT,
    from_acc  INT,
    to_acc    INT,
    amount    DECIMAL(12,2),
    txn_time  TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE error_log (
    log_id      INT PRIMARY KEY AUTO_INCREMENT,
    error_code  INT,
    sql_state   VARCHAR(5),
    message     TEXT,
    logged_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO accounts VALUES (101,'Arun',50000),(102,'Bala',20000),(103,'Chitra',5000);

DELIMITER $$

-- ---------------------------------------------------------------------
-- 1. PREDEFINED : NO_DATA_FOUND
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_get_balance(IN p_acc INT)
BEGIN
    DECLARE v_balance DECIMAL(12,2);
    DECLARE EXIT HANDLER FOR NOT FOUND
        SELECT CONCAT('Account ', p_acc, ' does not exist') AS error_message;

    SELECT balance INTO v_balance FROM accounts WHERE acc_id = p_acc;
    SELECT p_acc AS account, v_balance AS balance;
END$$

-- ---------------------------------------------------------------------
-- 2. PREDEFINED (DUP_VAL_ON_INDEX) + 3. NON-PREDEFINED (CHECK violation)
--    Multiple handlers in one block
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_add_account(IN p_id INT, IN p_holder VARCHAR(50), IN p_balance DECIMAL(12,2))
BEGIN
    DECLARE EXIT HANDLER FOR 1062
        SELECT 'Error 1062: Duplicate account number' AS error_message;
    DECLARE EXIT HANDLER FOR 3819
        SELECT 'Error 3819: Balance cannot be negative (CHECK constraint)' AS error_message;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
        SELECT 'Some other database error occurred' AS error_message;

    INSERT INTO accounts (acc_id, holder, balance) VALUES (p_id, p_holder, p_balance);
    SELECT 'Account created successfully' AS message;
END$$

-- ---------------------------------------------------------------------
-- 4. USER-DEFINED EXCEPTIONS with SIGNAL (RAISE / RAISE_APPLICATION_ERROR)
--    + generic handler that logs the error and rolls back
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_transfer(IN p_from INT, IN p_to INT, IN p_amount DECIMAL(12,2))
BEGIN
    DECLARE v_balance  DECIMAL(12,2);
    DECLARE v_exists   INT DEFAULT 0;
    DECLARE v_errno    INT;
    DECLARE v_state    CHAR(5);
    DECLARE v_msg      TEXT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1
            v_errno = MYSQL_ERRNO, v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
        ROLLBACK;
        INSERT INTO error_log (error_code, sql_state, message) VALUES (v_errno, v_state, v_msg);
        SELECT 'FAILED' AS status, v_errno AS error_code, v_msg AS message;
    END;

    START TRANSACTION;

    IF p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Transfer amount must be greater than zero';
    END IF;

    IF p_from = p_to THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sender and receiver cannot be the same';
    END IF;

    SELECT COUNT(*) INTO v_exists FROM accounts WHERE acc_id = p_to;
    IF v_exists = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Receiver account not found', MYSQL_ERRNO = 50001;
    END IF;

    SET v_balance = NULL;
    SELECT balance INTO v_balance FROM accounts WHERE acc_id = p_from FOR UPDATE;
    IF v_balance IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sender account not found', MYSQL_ERRNO = 50002;
    END IF;

    IF v_balance < p_amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient funds', MYSQL_ERRNO = 50003;
    END IF;

    UPDATE accounts SET balance = balance - p_amount WHERE acc_id = p_from;
    UPDATE accounts SET balance = balance + p_amount WHERE acc_id = p_to;
    INSERT INTO account_txn (from_acc, to_acc, amount) VALUES (p_from, p_to, p_amount);

    COMMIT;
    SELECT 'SUCCESS' AS status, CONCAT(p_amount, ' transferred from ', p_from, ' to ', p_to) AS message;
END$$

-- ---------------------------------------------------------------------
-- 5. RAISE_APPLICATION_ERROR style : custom error number + message
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_check_age(IN p_age INT)
BEGIN
    IF p_age < 18 THEN
        SIGNAL SQLSTATE '45000'
            SET MYSQL_ERRNO = 20001, MESSAGE_TEXT = 'Age must be 18 or above to open an account';
    END IF;
    SELECT 'Age verified' AS message;
END$$

-- Caller that catches the error raised in sp_check_age
CREATE PROCEDURE sp_test_check_age(IN p_age INT)
BEGIN
    DECLARE v_errno INT;
    DECLARE v_msg   TEXT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_errno = MYSQL_ERRNO, v_msg = MESSAGE_TEXT;
        SELECT v_errno AS error_code, v_msg AS error_message;
    END;
    CALL sp_check_age(p_age);
END$$

-- ---------------------------------------------------------------------
-- 6. RESIGNAL : log the error, then pass it up to the caller (re-raise)
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_withdraw_resignal(IN p_acc INT, IN p_amount DECIMAL(12,2))
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        INSERT INTO error_log (error_code, sql_state, message)
        VALUES (0, 'RSGNL', CONCAT('Withdraw failed for account ', p_acc));
        RESIGNAL;
    END;
    UPDATE accounts SET balance = balance - p_amount WHERE acc_id = p_acc;   -- CHECK may fail
    SELECT 'Withdrawal done' AS message;
END$$

CREATE PROCEDURE sp_test_resignal(IN p_acc INT, IN p_amount DECIMAL(12,2))
BEGIN
    DECLARE v_msg TEXT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        SELECT 'Caller caught re-raised error' AS info, v_msg AS original_message;
    END;
    CALL sp_withdraw_resignal(p_acc, p_amount);
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
-- RUN
-- ---------------------------------------------------------------------
CALL sp_get_balance(101);
CALL sp_get_balance(999);                       -- NO_DATA_FOUND handled

CALL sp_add_account(104, 'Deepa', 1000);        -- success
CALL sp_add_account(104, 'Deepa', 1000);        -- duplicate (1062)
CALL sp_add_account(105, 'Eswar', -50);         -- CHECK (3819)

CALL sp_transfer(101, 102, 10000);              -- SUCCESS
CALL sp_transfer(103, 102, 99999);              -- Insufficient funds
CALL sp_transfer(101, 102, -5);                 -- Invalid amount
CALL sp_transfer(101, 555, 100);                -- Receiver not found
CALL sp_transfer(101, 101, 100);                -- Same account

CALL sp_test_check_age(15);                     -- custom error 20001
CALL sp_test_check_age(25);                     -- OK
CALL sp_test_resignal(103, 999999);             -- CHECK fails -> logged -> re-raised

SELECT * FROM accounts;
SELECT * FROM account_txn;
SELECT * FROM error_log;
