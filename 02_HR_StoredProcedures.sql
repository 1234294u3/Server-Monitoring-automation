-- ============================================================
-- n8n 자동화 연동용 저장 프로시저
-- 5분마다 실행 → Slack 알림 포함
-- ============================================================

USE HRTestDB;
GO

-- ============================================================
-- 1. 직원 입사 시뮬레이션 (신규 직원 랜덤 추가)
-- ============================================================

CREATE OR ALTER PROCEDURE sp_SimulateHire
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @NewEmpCode VARCHAR(10),
            @MaxID INT,
            @DeptID INT,
            @NewEmpID INT;

    SELECT @MaxID = MAX(CAST(SUBSTRING(EmpCode,4,10) AS INT)) FROM Employees;
    SET @NewEmpCode = 'EMP' + RIGHT('000' + CAST(@MaxID + 1 AS VARCHAR), 3);

    SET @DeptID = (SELECT TOP 1 DeptID FROM Departments ORDER BY NEWID());

    DECLARE @Names TABLE (FN NVARCHAR(10), LN NVARCHAR(5));
    INSERT INTO @Names VALUES
        (N'민준',N'장'),(N'서연',N'표'),(N'지호',N'강'),(N'수아',N'길'),
        (N'태양',N'마'),(N'하은',N'사'),(N'진우',N'아'),(N'예린',N'자');

    DECLARE @FN NVARCHAR(10), @LN NVARCHAR(5);
    SELECT TOP 1 @FN = FN, @LN = LN FROM @Names ORDER BY NEWID();

    DECLARE @JobTitles TABLE (Title NVARCHAR(100));
    INSERT INTO @JobTitles VALUES (N'신입 사원'),(N'주임'),(N'대리'),(N'인턴');
    DECLARE @Title NVARCHAR(100);
    SELECT TOP 1 @Title = Title FROM @JobTitles ORDER BY NEWID();

    INSERT INTO Employees (EmpCode, FirstName, LastName, Email, Phone, DeptID, JobTitle, HireDate, Gender, Status)
    VALUES (
        @NewEmpCode, @FN, @LN,
        LOWER(@LN) + '.' + LOWER(@FN) + CAST(ABS(CHECKSUM(NEWID())) % 99 AS VARCHAR) + '@hrtest.com',
        '010-' + RIGHT('0000' + CAST(ABS(CHECKSUM(NEWID())) % 10000 AS VARCHAR), 4) + '-' +
                 RIGHT('0000' + CAST(ABS(CHECKSUM(NEWID())) % 10000 AS VARCHAR), 4),
        @DeptID, @Title, CAST(GETDATE() AS DATE), 
        CASE WHEN ABS(CHECKSUM(NEWID())) % 2 = 0 THEN 'M' ELSE 'F' END, 'ACTIVE'
    );

    SET @NewEmpID = SCOPE_IDENTITY();

    -- 이벤트 로그
    INSERT INTO HREventLog (EventType, TableName, RecordID, Description, CreatedBy)
    VALUES ('HIRE', 'Employees', @NewEmpID,
            N'신규 입사: ' + @LN + @FN + N' (' + @NewEmpCode + N') - ' + @Title,
            'N8N_AUTO');

    -- 결과 반환 (n8n Slack 알림용)
    SELECT 
        @NewEmpID   AS emp_id,
        @NewEmpCode AS emp_code,
        @LN + @FN   AS emp_name,
        @Title      AS job_title,
        (SELECT DeptName FROM Departments WHERE DeptID = @DeptID) AS dept_name,
        N'🆕 신규 입사' AS event_type,
        GETDATE()   AS event_time;
END
GO

-- ============================================================
-- 2. 직원 퇴사 시뮬레이션
-- ============================================================

CREATE OR ALTER PROCEDURE sp_SimulateResign
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @TargetEmpID INT, @EmpName NVARCHAR(50), @EmpCode VARCHAR(10);

    -- 가장 최근 입사자 (테스트 데이터 보호) 중 랜덤 퇴사
    SELECT TOP 1
        @TargetEmpID = EmpID,
        @EmpName = LastName + FirstName,
        @EmpCode = EmpCode
    FROM Employees
    WHERE Status = 'ACTIVE'
      AND EmpID > 50  -- 초기 50명 데이터 보호
    ORDER BY NEWID();

    IF @TargetEmpID IS NULL
    BEGIN
        SELECT N'퇴사 처리할 대상 없음 (신규 입사자 필요)' AS result;
        RETURN;
    END

    UPDATE Employees SET Status = 'RESIGNED', UpdatedAt = GETDATE()
    WHERE EmpID = @TargetEmpID;

    INSERT INTO HREventLog (EventType, TableName, RecordID, Description, CreatedBy)
    VALUES ('RESIGN', 'Employees', @TargetEmpID,
            N'퇴사 처리: ' + @EmpName + N' (' + @EmpCode + N')',
            'N8N_AUTO');

    SELECT
        @TargetEmpID AS emp_id,
        @EmpCode     AS emp_code,
        @EmpName     AS emp_name,
        N'🚪 퇴사 처리' AS event_type,
        GETDATE()    AS event_time;
END
GO

-- ============================================================
-- 3. 급여 변경 시뮬레이션
-- ============================================================

CREATE OR ALTER PROCEDURE sp_SimulateSalaryChange
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @TargetEmpID INT, @EmpName NVARCHAR(50),
            @OldSalary DECIMAL(12,2), @NewSalary DECIMAL(12,2),
            @ChangeRate DECIMAL(5,2);

    -- 랜덤 직원 선택
    SELECT TOP 1
        @TargetEmpID = e.EmpID,
        @EmpName = e.LastName + e.FirstName,
        @OldSalary = s.BaseSalary
    FROM Employees e
    JOIN Salaries s ON e.EmpID = s.EmpID
    WHERE e.Status = 'ACTIVE'
      AND s.PayMonth = DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1)
    ORDER BY NEWID();

    -- 급여 변경 (±3% ~ ±15% 랜덤)
    SET @ChangeRate = (ABS(CHECKSUM(NEWID())) % 13 + 3) *
                     CASE WHEN ABS(CHECKSUM(NEWID())) % 3 = 0 THEN -1 ELSE 1 END;
    SET @NewSalary = ROUND(@OldSalary * (1 + @ChangeRate / 100.0), -3);

    -- 이번달 급여 UPDATE
    UPDATE Salaries
    SET BaseSalary = @NewSalary, 
        Remarks = N'급여 조정: ' + CAST(@ChangeRate AS VARCHAR) + N'%'
    WHERE EmpID = @TargetEmpID
      AND PayMonth = DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1);

    INSERT INTO HREventLog (EventType, TableName, RecordID, Description,
                            OldValue, NewValue, CreatedBy)
    VALUES ('SALARY_CHANGE', 'Salaries', @TargetEmpID,
            @EmpName + N' 급여 변경',
            CAST(@OldSalary AS VARCHAR),
            CAST(@NewSalary AS VARCHAR),
            'N8N_AUTO');

    SELECT
        @TargetEmpID               AS emp_id,
        @EmpName                   AS emp_name,
        @OldSalary                 AS old_salary,
        @NewSalary                 AS new_salary,
        @ChangeRate                AS change_rate_pct,
        N'💰 급여 변경'            AS event_type,
        GETDATE()                  AS event_time;
END
GO

-- ============================================================
-- 4. 부서 이동 시뮬레이션
-- ============================================================

CREATE OR ALTER PROCEDURE sp_SimulateDeptTransfer
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @TargetEmpID INT, @EmpName NVARCHAR(50),
            @OldDeptID INT, @NewDeptID INT,
            @OldDeptName NVARCHAR(50), @NewDeptName NVARCHAR(50);

    SELECT TOP 1
        @TargetEmpID = EmpID,
        @EmpName = LastName + FirstName,
        @OldDeptID = DeptID
    FROM Employees
    WHERE Status = 'ACTIVE'
    ORDER BY NEWID();

    -- 다른 부서로 이동
    SELECT TOP 1 @NewDeptID = DeptID
    FROM Departments
    WHERE DeptID != @OldDeptID
    ORDER BY NEWID();

    SELECT @OldDeptName = DeptName FROM Departments WHERE DeptID = @OldDeptID;
    SELECT @NewDeptName = DeptName FROM Departments WHERE DeptID = @NewDeptID;

    UPDATE Employees
    SET DeptID = @NewDeptID, UpdatedAt = GETDATE()
    WHERE EmpID = @TargetEmpID;

    INSERT INTO HREventLog (EventType, TableName, RecordID, Description,
                            OldValue, NewValue, CreatedBy)
    VALUES ('DEPT_TRANSFER', 'Employees', @TargetEmpID,
            @EmpName + N' 부서 이동',
            @OldDeptName, @NewDeptName, 'N8N_AUTO');

    SELECT
        @TargetEmpID AS emp_id,
        @EmpName     AS emp_name,
        @OldDeptName AS old_dept,
        @NewDeptName AS new_dept,
        N'🔄 부서 이동' AS event_type,
        GETDATE()    AS event_time;
END
GO

-- ============================================================
-- 5. DB 현황 요약 (n8n 주기적 보고용)
-- ============================================================

CREATE OR ALTER PROCEDURE sp_GetHRSummary
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        (SELECT COUNT(*) FROM Employees WHERE Status = 'ACTIVE')   AS active_employees,
        (SELECT COUNT(*) FROM Employees WHERE Status = 'RESIGNED') AS resigned_employees,
        (SELECT COUNT(*) FROM Employees WHERE Status = 'LEAVE')    AS on_leave_employees,
        (SELECT COUNT(*) FROM Departments)                          AS total_departments,
        (SELECT ISNULL(SUM(BaseSalary),0)
         FROM Salaries
         WHERE PayMonth = DATEFROMPARTS(YEAR(GETDATE()),MONTH(GETDATE()),1)
           AND PayStatus = 'PAID')                                  AS total_monthly_payroll,
        (SELECT COUNT(*)
         FROM HREventLog
         WHERE CreatedAt >= DATEADD(HOUR,-1,GETDATE()))             AS events_last_1hr,
        (SELECT COUNT(*)
         FROM HREventLog
         WHERE CreatedBy = 'N8N_AUTO'
           AND CreatedAt >= CAST(GETDATE() AS DATE))               AS n8n_events_today,
        GETDATE()                                                   AS report_time;
END
GO

-- ============================================================
-- 6. 근태 자동 생성 (오늘 날짜)
-- ============================================================

CREATE OR ALTER PROCEDURE sp_SimulateTodayAttendance
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Today DATE = CAST(GETDATE() AS DATE);

    -- 이미 오늘 데이터 있으면 스킵
    IF EXISTS (SELECT 1 FROM Attendance WHERE WorkDate = @Today)
    BEGIN
        SELECT N'이미 오늘 근태 데이터 존재' AS result, COUNT(*) AS count
        FROM Attendance WHERE WorkDate = @Today;
        RETURN;
    END

    INSERT INTO Attendance (EmpID, WorkDate, CheckIn, CheckOut, AttType)
    SELECT
        EmpID,
        @Today,
        DATEADD(MINUTE, (ABS(CHECKSUM(NEWID())) % 30) - 10,
                CAST(CAST(@Today AS VARCHAR) + ' 09:00:00' AS DATETIME2)),
        DATEADD(MINUTE, (ABS(CHECKSUM(NEWID())) % 90),
                CAST(CAST(@Today AS VARCHAR) + ' 18:00:00' AS DATETIME2)),
        CASE ABS(CHECKSUM(NEWID())) % 10
            WHEN 0 THEN 'REMOTE'
            WHEN 1 THEN 'LATE'
            ELSE 'NORMAL'
        END
    FROM Employees
    WHERE Status = 'ACTIVE';

    INSERT INTO HREventLog (EventType, TableName, RecordID, Description, CreatedBy)
    VALUES ('ATTENDANCE_GEN', 'Attendance', 0,
            N'오늘 근태 데이터 자동 생성: ' + CAST(@@ROWCOUNT AS VARCHAR) + N'건',
            'N8N_AUTO');

    SELECT N'근태 데이터 생성 완료' AS result,
           (SELECT COUNT(*) FROM Attendance WHERE WorkDate = @Today) AS count,
           @Today AS work_date;
END
GO

PRINT '모든 저장 프로시저 생성 완료!';
SELECT name AS procedure_name, create_date, modify_date
FROM sys.procedures
WHERE schema_id = SCHEMA_ID('dbo')
ORDER BY name;
GO
