-- ============================================================
-- HR System - MSSQL Test Database
-- Veeam Application Backup 테스트용
-- 생성일: 2026-03-09
-- ============================================================

USE master;
GO

-- DB 생성
IF EXISTS (SELECT name FROM sys.databases WHERE name = 'HRTestDB')
BEGIN
    ALTER DATABASE HRTestDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE HRTestDB;
END
GO

CREATE DATABASE HRTestDB
ON PRIMARY (
    NAME = 'HRTestDB_data',
    FILENAME = 'C:\Program Files\Microsoft SQL Server\MSSQL16.MSSQLSERVER\MSSQL\DATA\HRTestDB.mdf',
    SIZE = 100MB,
    MAXSIZE = 1GB,
    FILEGROWTH = 50MB
)
LOG ON (
    NAME = 'HRTestDB_log',
    FILENAME = 'C:\Program Files\Microsoft SQL Server\MSSQL16.MSSQLSERVER\MSSQL\DATA\HRTestDB_log.ldf',
    SIZE = 50MB,
    MAXSIZE = 500MB,
    FILEGROWTH = 25MB
);
GO

-- Recovery Model을 FULL로 설정 (Veeam Application Backup 필수)
ALTER DATABASE HRTestDB SET RECOVERY FULL;
GO

USE HRTestDB;
GO

-- ============================================================
-- 테이블 생성
-- ============================================================

-- 부서 테이블
CREATE TABLE Departments (
    DeptID      INT IDENTITY(1,1) PRIMARY KEY,
    DeptCode    VARCHAR(10)  NOT NULL UNIQUE,
    DeptName    NVARCHAR(50) NOT NULL,
    Location    NVARCHAR(100),
    ManagerID   INT,
    Budget      DECIMAL(15,2),
    CreatedAt   DATETIME2 DEFAULT GETDATE(),
    UpdatedAt   DATETIME2 DEFAULT GETDATE(),
    IsActive    BIT DEFAULT 1
);
GO

-- 직원 테이블
CREATE TABLE Employees (
    EmpID       INT IDENTITY(1,1) PRIMARY KEY,
    EmpCode     VARCHAR(10)  NOT NULL UNIQUE,
    FirstName   NVARCHAR(50) NOT NULL,
    LastName    NVARCHAR(50) NOT NULL,
    Email       VARCHAR(100) NOT NULL UNIQUE,
    Phone       VARCHAR(20),
    DeptID      INT REFERENCES Departments(DeptID),
    JobTitle    NVARCHAR(100),
    HireDate    DATE NOT NULL,
    BirthDate   DATE,
    Gender      CHAR(1) CHECK (Gender IN ('M','F')),
    Address     NVARCHAR(200),
    Status      VARCHAR(20) DEFAULT 'ACTIVE' CHECK (Status IN ('ACTIVE','INACTIVE','LEAVE','RESIGNED')),
    CreatedAt   DATETIME2 DEFAULT GETDATE(),
    UpdatedAt   DATETIME2 DEFAULT GETDATE()
);
GO

-- 급여 테이블
CREATE TABLE Salaries (
    SalaryID    INT IDENTITY(1,1) PRIMARY KEY,
    EmpID       INT REFERENCES Employees(EmpID),
    BaseSalary  DECIMAL(12,2) NOT NULL,
    Bonus       DECIMAL(12,2) DEFAULT 0,
    Deduction   DECIMAL(12,2) DEFAULT 0,
    NetSalary   AS (BaseSalary + ISNULL(Bonus,0) - ISNULL(Deduction,0)) PERSISTED,
    PayMonth    DATE NOT NULL,
    PaidAt      DATETIME2,
    PayStatus   VARCHAR(20) DEFAULT 'PENDING' CHECK (PayStatus IN ('PENDING','PAID','CANCELLED')),
    Remarks     NVARCHAR(500),
    CreatedAt   DATETIME2 DEFAULT GETDATE()
);
GO

-- 근태 테이블
CREATE TABLE Attendance (
    AttID       INT IDENTITY(1,1) PRIMARY KEY,
    EmpID       INT REFERENCES Employees(EmpID),
    WorkDate    DATE NOT NULL,
    CheckIn     DATETIME2,
    CheckOut    DATETIME2,
    WorkHours   AS DATEDIFF(MINUTE, CheckIn, CheckOut) / 60.0,
    AttType     VARCHAR(20) DEFAULT 'NORMAL' CHECK (AttType IN ('NORMAL','LATE','EARLY_LEAVE','ABSENT','REMOTE')),
    Notes       NVARCHAR(200),
    CreatedAt   DATETIME2 DEFAULT GETDATE()
);
GO

-- 인사 변동 이력 테이블 (n8n 자동화로 로그 쌓는 용도)
CREATE TABLE HREventLog (
    LogID       INT IDENTITY(1,1) PRIMARY KEY,
    EventType   VARCHAR(50) NOT NULL,  -- INSERT/UPDATE/DELETE/SALARY_CHANGE/DEPT_TRANSFER
    TableName   VARCHAR(50),
    RecordID    INT,
    Description NVARCHAR(500),
    OldValue    NVARCHAR(MAX),
    NewValue    NVARCHAR(MAX),
    CreatedBy   VARCHAR(50) DEFAULT 'SYSTEM',
    CreatedAt   DATETIME2 DEFAULT GETDATE()
);
GO

-- ============================================================
-- 인덱스 생성
-- ============================================================

CREATE INDEX IX_Employees_DeptID    ON Employees(DeptID);
CREATE INDEX IX_Employees_Status    ON Employees(Status);
CREATE INDEX IX_Salaries_EmpID      ON Salaries(EmpID);
CREATE INDEX IX_Salaries_PayMonth   ON Salaries(PayMonth);
CREATE INDEX IX_Attendance_EmpID    ON Attendance(EmpID);
CREATE INDEX IX_Attendance_WorkDate ON Attendance(WorkDate);
CREATE INDEX IX_HREventLog_CreatedAt ON HREventLog(CreatedAt DESC);
GO

-- ============================================================
-- 부서 데이터 (10개)
-- ============================================================

INSERT INTO Departments (DeptCode, DeptName, Location, Budget) VALUES
('HR',      N'인사부',          N'본사 3층',    500000000),
('FIN',     N'재무부',          N'본사 4층',    800000000),
('IT',      N'IT개발팀',        N'본사 5층',   1200000000),
('SALES',   N'영업부',          N'본사 2층',   2000000000),
('MKT',     N'마케팅팀',        N'본사 2층',    600000000),
('OPS',     N'운영팀',          N'별관 1층',    400000000),
('RND',     N'연구개발팀',      N'연구소 1층', 1500000000),
('CS',      N'고객서비스팀',    N'별관 2층',    350000000),
('LEGAL',   N'법무팀',          N'본사 6층',    250000000),
('EXEC',    N'경영지원팀',      N'본사 7층',    700000000);
GO

-- ============================================================
-- 직원 데이터 (50명)
-- ============================================================

INSERT INTO Employees (EmpCode, FirstName, LastName, Email, Phone, DeptID, JobTitle, HireDate, BirthDate, Gender, Address, Status) VALUES
('EMP001', N'민준', N'김', 'kim.minjun@hrtest.com',   '010-1234-5678', 3, N'시니어 개발자',       '2020-03-15', '1990-05-20', 'M', N'서울시 강남구', 'ACTIVE'),
('EMP002', N'서연', N'이', 'lee.seoyeon@hrtest.com',  '010-2345-6789', 1, N'HR 매니저',           '2018-07-01', '1988-11-15', 'F', N'서울시 서초구', 'ACTIVE'),
('EMP003', N'준서', N'박', 'park.junseo@hrtest.com',  '010-3456-7890', 4, N'영업팀장',            '2019-01-20', '1985-03-10', 'M', N'경기도 성남시', 'ACTIVE'),
('EMP004', N'지아', N'최', 'choi.jia@hrtest.com',     '010-4567-8901', 2, N'재무 분석가',         '2021-05-10', '1993-08-25', 'F', N'서울시 마포구', 'ACTIVE'),
('EMP005', N'현우', N'정', 'jung.hyunwoo@hrtest.com', '010-5678-9012', 3, N'풀스택 개발자',       '2022-02-14', '1995-01-30', 'M', N'서울시 용산구', 'ACTIVE'),
('EMP006', N'수아', N'강', 'kang.sua@hrtest.com',     '010-6789-0123', 5, N'마케팅 기획자',       '2020-09-01', '1992-07-18', 'F', N'서울시 영등포구', 'ACTIVE'),
('EMP007', N'도현', N'윤', 'yoon.dohyun@hrtest.com',  '010-7890-1234', 7, N'연구원',              '2019-11-15', '1991-12-05', 'M', N'대전시 유성구', 'ACTIVE'),
('EMP008', N'지우', N'임', 'lim.jiwoo@hrtest.com',    '010-8901-2345', 6, N'운영 담당자',         '2021-08-20', '1994-04-22', 'F', N'서울시 송파구', 'ACTIVE'),
('EMP009', N'건우', N'한', 'han.gunwoo@hrtest.com',   '010-9012-3456', 4, N'회계사',              '2017-04-03', '1987-09-14', 'M', N'서울시 강동구', 'ACTIVE'),
('EMP010', N'나연', N'오', 'oh.nayeon@hrtest.com',    '010-0123-4567', 8, N'CS 팀장',             '2018-12-01', '1989-06-30', 'F', N'서울시 노원구', 'ACTIVE'),
('EMP011', N'시우', N'서', 'seo.siu@hrtest.com',      '010-1111-2222', 3, N'백엔드 개발자',       '2023-01-09', '1997-02-14', 'M', N'경기도 수원시', 'ACTIVE'),
('EMP012', N'아린', N'권', 'kwon.arin@hrtest.com',    '010-2222-3333', 5, N'SNS 마케터',          '2022-06-27', '1996-10-08', 'F', N'서울시 은평구', 'ACTIVE'),
('EMP013', N'태양', N'황', 'hwang.taeyang@hrtest.com','010-3333-4444', 7, N'선임 연구원',         '2016-08-15', '1984-07-21', 'M', N'대전시 서구', 'ACTIVE'),
('EMP014', N'채원', N'안', 'ahn.chaewon@hrtest.com',  '010-4444-5555', 1, N'채용 담당자',         '2021-03-22', '1993-03-17', 'F', N'서울시 동대문구', 'ACTIVE'),
('EMP015', N'하준', N'신', 'shin.hajun@hrtest.com',   '010-5555-6666', 4, N'세무 담당자',         '2020-11-30', '1990-11-11', 'M', N'서울시 강서구', 'ACTIVE'),
('EMP016', N'지민', N'류', 'ryu.jimin@hrtest.com',    '010-6666-7777', 9, N'법무 담당자',         '2019-07-08', '1988-05-25', 'F', N'서울시 중구', 'ACTIVE'),
('EMP017', N'우진', N'나', 'na.woojin@hrtest.com',    '010-7777-8888', 6, N'물류 담당자',         '2022-10-17', '1995-08-03', 'M', N'인천시 남동구', 'ACTIVE'),
('EMP018', N'예은', N'유', 'yoo.yeeun@hrtest.com',    '010-8888-9999', 10,N'경영 기획자',         '2018-02-28', '1987-12-19', 'F', N'서울시 성동구', 'ACTIVE'),
('EMP019', N'민혁', N'조', 'jo.minhyuk@hrtest.com',   '010-9999-0000', 3, N'데브옵스 엔지니어',   '2021-12-06', '1994-09-27', 'M', N'경기도 고양시', 'ACTIVE'),
('EMP020', N'소희', N'백', 'baek.sohee@hrtest.com',   '010-1122-3344', 8, N'CS 상담원',           '2023-04-03', '1998-01-06', 'F', N'서울시 관악구', 'ACTIVE'),
('EMP021', N'재원', N'허', 'heo.jaewon@hrtest.com',   '010-2233-4455', 4, N'재무 팀장',           '2015-09-14', '1982-04-16', 'M', N'서울시 양천구', 'ACTIVE'),
('EMP022', N'보미', N'남', 'nam.bomi@hrtest.com',     '010-3344-5566', 5, N'브랜드 매니저',       '2020-07-20', '1991-06-09', 'F', N'서울시 도봉구', 'ACTIVE'),
('EMP023', N'성민', N'문', 'moon.sungmin@hrtest.com', '010-4455-6677', 7, N'연구소장',            '2014-03-31', '1979-10-22', 'M', N'대전시 중구', 'ACTIVE'),
('EMP024', N'예진', N'배', 'bae.yejin@hrtest.com',    '010-5566-7788', 1, N'인사 담당자',         '2022-08-09', '1996-02-28', 'F', N'서울시 광진구', 'ACTIVE'),
('EMP025', N'종현', N'석', 'seok.jonghyun@hrtest.com','010-6677-8899', 9, N'변호사',              '2017-10-23', '1986-08-13', 'M', N'서울시 종로구', 'ACTIVE'),
('EMP026', N'다은', N'길', 'gil.daeun@hrtest.com',    '010-7788-9900', 6, N'품질관리 담당자',     '2021-06-14', '1993-12-01', 'F', N'경기도 부천시', 'ACTIVE'),
('EMP027', N'찬영', N'방', 'bang.chanyoung@hrtest.com','010-8899-0011', 3, N'AI 엔지니어',        '2023-07-03', '1998-05-14', 'M', N'서울시 강북구', 'ACTIVE'),
('EMP028', N'혜리', N'공', 'gong.hyeri@hrtest.com',   '010-9900-1122', 8, N'CS 매니저',           '2019-05-27', '1990-03-08', 'F', N'서울시 구로구', 'ACTIVE'),
('EMP029', N'동현', N'홍', 'hong.donghyun@hrtest.com','010-0011-2233', 4, N'예산 분석가',         '2020-01-13', '1992-07-31', 'M', N'서울시 금천구', 'ACTIVE'),
('EMP030', N'수진', N'전', 'jeon.sujin@hrtest.com',   '010-1133-5577', 10,N'전략기획 팀장',       '2016-11-07', '1983-11-04', 'F', N'서울시 중랑구', 'ACTIVE'),
('EMP031', N'규민', N'민', 'min.gyumin@hrtest.com',   '010-2244-6688', 3, N'프론트엔드 개발자',   '2022-04-18', '1997-09-20', 'M', N'경기도 의정부시', 'ACTIVE'),
('EMP032', N'가은', N'엄', 'um.gaeun@hrtest.com',     '010-3355-7799', 5, N'콘텐츠 마케터',       '2021-10-05', '1995-04-11', 'F', N'서울시 강남구', 'ACTIVE'),
('EMP033', N'태민', N'탁', 'tak.taemin@hrtest.com',   '010-4466-8800', 7, N'선임 연구원',         '2018-01-22', '1989-01-28', 'M', N'대전시 동구', 'ACTIVE'),
('EMP034', N'나영', N'표', 'pyo.nayoung@hrtest.com',  '010-5577-9911', 1, N'복리후생 담당자',     '2020-05-11', '1992-10-17', 'F', N'경기도 파주시', 'ACTIVE'),
('EMP035', N'주원', N'지', 'ji.juwon@hrtest.com',     '010-6688-0022', 9, N'법무 팀장',           '2015-07-28', '1981-06-06', 'M', N'서울시 서초구', 'ACTIVE'),
('EMP036', N'설아', N'노', 'roh.seola@hrtest.com',    '010-7799-1133', 6, N'구매 담당자',         '2023-02-20', '1998-08-23', 'F', N'인천시 부평구', 'ACTIVE'),
('EMP037', N'진혁', N'구', 'gu.jinhyuk@hrtest.com',   '010-8800-2244', 4, N'내부감사 담당자',     '2019-09-16', '1988-02-05', 'M', N'서울시 동작구', 'ACTIVE'),
('EMP038', N'하은', N'마', 'ma.haeun@hrtest.com',     '010-9911-3355', 8, N'고객만족 담당자',     '2022-12-01', '1996-11-29', 'F', N'서울시 성북구', 'ACTIVE'),
('EMP039', N'태형', N'독', 'dok.taehyung@hrtest.com', '010-0022-4466', 10,N'IR 담당자',           '2021-01-25', '1993-04-14', 'M', N'서울시 강남구', 'ACTIVE'),
('EMP040', N'유나', N'감', 'gam.yuna@hrtest.com',     '010-1133-5567', 2, N'재무 담당자',         '2023-09-04', '1999-07-07', 'F', N'경기도 시흥시', 'ACTIVE'),
('EMP041', N'성준', N'기', 'ki.sungjun@hrtest.com',   '010-2244-6678', 3, N'보안 엔지니어',       '2020-08-31', '1991-02-22', 'M', N'서울시 강남구', 'ACTIVE'),
('EMP042', N'민지', N'사', 'sa.minji@hrtest.com',     '010-3355-7789', 5, N'광고 기획자',         '2021-11-15', '1994-12-16', 'F', N'서울시 마포구', 'ACTIVE'),
('EMP043', N'원준', N'아', 'ah.wonjun@hrtest.com',    '010-4466-8890', 7, N'연구원',              '2022-03-07', '1997-03-03', 'M', N'대전시 대덕구', 'ACTIVE'),
('EMP044', N'보경', N'자', 'ja.bokyung@hrtest.com',   '010-5577-9901', 1, N'교육훈련 담당자',     '2019-12-09', '1990-09-18', 'F', N'경기도 용인시', 'ACTIVE'),
('EMP045', N'현준', N'차', 'cha.hyunjun@hrtest.com',  '010-6688-0012', 6, N'시설관리 담당자',     '2018-06-04', '1986-05-27', 'M', N'인천시 연수구', 'ACTIVE'),
('EMP046', N'리아', N'카', 'ka.ria@hrtest.com',       '010-7799-1123', 9, N'계약 담당자',         '2020-10-19', '1992-01-09', 'F', N'서울시 강서구', 'ACTIVE'),
('EMP047', N'동욱', N'타', 'ta.dongwook@hrtest.com',  '010-8800-2234', 4, N'FP&A 분석가',         '2021-07-12', '1994-06-20', 'M', N'서울시 영등포구', 'ACTIVE'),
('EMP048', N'아영', N'파', 'pa.ayoung@hrtest.com',    '010-9911-3345', 8, N'CS 상담원',           '2023-05-29', '1999-03-25', 'F', N'경기도 안양시', 'ACTIVE'),
('EMP049', N'재훈', N'하', 'ha.jaehoon@hrtest.com',   '010-0022-4456', 10,N'홍보 담당자',         '2019-03-11', '1989-08-02', 'M', N'서울시 서대문구', 'ACTIVE'),
('EMP050', N'지현', N'갈', 'gal.jihyun@hrtest.com',   '010-1234-5670', 2, N'CFO',                 '2013-01-02', '1975-04-30', 'F', N'서울시 강남구', 'ACTIVE');
GO

-- ============================================================
-- 급여 데이터 (최근 3개월치)
-- ============================================================

DECLARE @PayMonth DATE = DATEADD(MONTH, -2, DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1));

WHILE @PayMonth <= DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1)
BEGIN
    INSERT INTO Salaries (EmpID, BaseSalary, Bonus, Deduction, PayMonth, PaidAt, PayStatus)
    SELECT
        EmpID,
        CASE DeptID
            WHEN 3  THEN ROUND((5000000 + (EmpID % 10) * 300000), -3)  -- IT
            WHEN 7  THEN ROUND((5500000 + (EmpID % 8)  * 250000), -3)  -- R&D
            WHEN 2  THEN ROUND((4800000 + (EmpID % 9)  * 200000), -3)  -- 재무
            WHEN 4  THEN ROUND((4500000 + (EmpID % 7)  * 350000), -3)  -- 영업
            WHEN 9  THEN ROUND((5200000 + (EmpID % 6)  * 280000), -3)  -- 법무
            ELSE         ROUND((3800000 + (EmpID % 12) * 150000), -3)
        END AS BaseSalary,
        CASE WHEN EmpID % 3 = 0 THEN ROUND((200000 + (EmpID % 5) * 50000), -3) ELSE 0 END AS Bonus,
        ROUND((3800000 + (EmpID % 12) * 150000) * 0.033, -2) AS Deduction,
        @PayMonth,
        DATEADD(DAY, 25, @PayMonth),
        'PAID'
    FROM Employees
    WHERE Status = 'ACTIVE';

    SET @PayMonth = DATEADD(MONTH, 1, @PayMonth);
END
GO

-- ============================================================
-- 근태 데이터 (최근 30일)
-- ============================================================

DECLARE @WorkDate DATE = DATEADD(DAY, -30, CAST(GETDATE() AS DATE));

WHILE @WorkDate <= CAST(GETDATE() AS DATE)
BEGIN
    IF DATEPART(WEEKDAY, @WorkDate) NOT IN (1, 7)  -- 주말 제외
    BEGIN
        INSERT INTO Attendance (EmpID, WorkDate, CheckIn, CheckOut, AttType)
        SELECT
            EmpID,
            @WorkDate,
            DATEADD(MINUTE,
                CASE
                    WHEN EmpID % 10 = 0 THEN 0          -- 정각
                    WHEN EmpID % 10 <= 2 THEN -10 + (EmpID % 5)  -- 일찍
                    WHEN EmpID % 10 >= 8 THEN 15 + (EmpID % 10)  -- 지각
                    ELSE (EmpID % 15) - 5
                END,
                CAST(CAST(@WorkDate AS VARCHAR) + ' 09:00:00' AS DATETIME2)),
            DATEADD(MINUTE,
                CASE
                    WHEN EmpID % 7 = 0 THEN 0
                    WHEN EmpID % 7 <= 1 THEN -(EmpID % 30)
                    ELSE (EmpID % 60)
                END,
                CAST(CAST(@WorkDate AS VARCHAR) + ' 18:00:00' AS DATETIME2)),
            CASE
                WHEN EmpID % 15 = 0 THEN 'REMOTE'
                WHEN EmpID % 20 = 0 THEN 'LATE'
                ELSE 'NORMAL'
            END
        FROM Employees
        WHERE Status = 'ACTIVE';
    END
    SET @WorkDate = DATEADD(DAY, 1, @WorkDate);
END
GO

-- ============================================================
-- 초기 이벤트 로그
-- ============================================================

INSERT INTO HREventLog (EventType, TableName, RecordID, Description, CreatedBy) VALUES
('DB_INIT',     'ALL',       0,  N'HR 테스트 DB 초기 생성 완료',                       'ADMIN'),
('DATA_SEED',   'Employees', 50, N'직원 50명 초기 데이터 입력 완료',                   'ADMIN'),
('DATA_SEED',   'Salaries',  0,  N'최근 3개월 급여 데이터 생성 완료',                  'ADMIN'),
('DATA_SEED',   'Attendance',0,  N'최근 30일 근태 데이터 생성 완료',                   'ADMIN'),
('VEEAM_READY', 'DB',        0,  N'Recovery Model FULL 설정 - Veeam Backup 준비 완료', 'ADMIN');
GO

-- ============================================================
-- 확인 쿼리
-- ============================================================

SELECT '=== DB Setup Complete ===' AS Status;
SELECT 'Departments'   AS [Table], COUNT(*) AS [Count] FROM Departments
UNION ALL
SELECT 'Employees',    COUNT(*) FROM Employees
UNION ALL
SELECT 'Salaries',     COUNT(*) FROM Salaries
UNION ALL
SELECT 'Attendance',   COUNT(*) FROM Attendance
UNION ALL
SELECT 'HREventLog',   COUNT(*) FROM HREventLog;

SELECT 
    d.DeptName, 
    COUNT(e.EmpID) AS EmpCount,
    AVG(s.BaseSalary) AS AvgSalary
FROM Departments d
LEFT JOIN Employees e ON d.DeptID = e.DeptID
LEFT JOIN Salaries s ON e.EmpID = s.EmpID 
    AND s.PayMonth = DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1)
GROUP BY d.DeptName
ORDER BY EmpCount DESC;
GO
