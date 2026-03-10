-- ============================================================
-- Server Monitoring DB Setup
-- Windows Server 2016 + MSSQL 2022 모니터링용
-- ============================================================

USE HRTestDB;
GO

-- 서버 메트릭 수집 테이블
CREATE TABLE ServerMetrics (
    MetricID        INT IDENTITY(1,1) PRIMARY KEY,
    ServerName      NVARCHAR(100) DEFAULT HOST_NAME(),
    CollectedAt     DATETIME2 DEFAULT GETDATE(),

    -- CPU
    CpuUsagePct     DECIMAL(5,2),

    -- 메모리
    MemTotalGB      DECIMAL(8,2),
    MemUsedGB       DECIMAL(8,2),
    MemUsagePct     DECIMAL(5,2),

    -- 디스크 (C드라이브)
    DiskTotalGB     DECIMAL(8,2),
    DiskUsedGB      DECIMAL(8,2),
    DiskUsagePct    DECIMAL(5,2),

    -- MSSQL
    MssqlStatus     VARCHAR(20),   -- ONLINE / OFFLINE
    MssqlConnCount  INT,

    -- 전체 상태
    OverallStatus   VARCHAR(20)    -- OK / WARNING / CRITICAL
);
GO

-- Windows 서비스 상태 테이블
CREATE TABLE ServiceStatus (
    StatusID        INT IDENTITY(1,1) PRIMARY KEY,
    ServerName      NVARCHAR(100) DEFAULT HOST_NAME(),
    CollectedAt     DATETIME2 DEFAULT GETDATE(),
    ServiceName     NVARCHAR(100),
    DisplayName     NVARCHAR(200),
    Status          VARCHAR(20),   -- Running / Stopped / Unknown
    PrevStatus      VARCHAR(20),   -- 직전 상태 (변경 감지용)
    IsChanged       BIT DEFAULT 0  -- 상태 변경 여부
);
GO

-- 알림 이력 테이블 (중복 알림 방지용)
CREATE TABLE AlertHistory (
    AlertID         INT IDENTITY(1,1) PRIMARY KEY,
    AlertType       VARCHAR(50),   -- CPU / MEMORY / DISK / SERVICE / MSSQL
    AlertLevel      VARCHAR(20),   -- WARNING / CRITICAL / RECOVERY
    Message         NVARCHAR(500),
    SentAt          DATETIME2 DEFAULT GETDATE(),
    IsRecovered     BIT DEFAULT 0
);
GO

-- 인덱스
CREATE INDEX IX_ServerMetrics_CollectedAt ON ServerMetrics(CollectedAt DESC);
CREATE INDEX IX_ServiceStatus_CollectedAt ON ServiceStatus(CollectedAt DESC);
CREATE INDEX IX_AlertHistory_SentAt       ON AlertHistory(SentAt DESC);
GO

-- ============================================================
-- n8n에서 호출할 저장 프로시저
-- ============================================================

-- 최신 메트릭 + 임계치 판단
CREATE OR ALTER PROCEDURE sp_GetLatestMetrics
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP 1
        MetricID,
        ServerName,
        FORMAT(CollectedAt, 'yyyy-MM-dd HH:mm:ss') AS CollectedAt,
        CpuUsagePct,
        MemUsagePct,
        DiskUsagePct,
        MssqlStatus,
        MssqlConnCount,
        OverallStatus,
        -- 임계치 판단
        CASE WHEN CpuUsagePct  >= 90 THEN 'CRITICAL'
             WHEN CpuUsagePct  >= 75 THEN 'WARNING'
             ELSE 'OK' END AS CpuAlert,
        CASE WHEN MemUsagePct  >= 90 THEN 'CRITICAL'
             WHEN MemUsagePct  >= 80 THEN 'WARNING'
             ELSE 'OK' END AS MemAlert,
        CASE WHEN DiskUsagePct >= 90 THEN 'CRITICAL'
             WHEN DiskUsagePct >= 80 THEN 'WARNING'
             ELSE 'OK' END AS DiskAlert,
        CASE WHEN MssqlStatus != 'ONLINE' THEN 'CRITICAL'
             ELSE 'OK' END AS MssqlAlert
    FROM ServerMetrics
    ORDER BY MetricID DESC;
END
GO

-- 서비스 상태 변경 감지
CREATE OR ALTER PROCEDURE sp_GetServiceAlerts
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP 20
        ServiceName,
        DisplayName,
        Status,
        PrevStatus,
        IsChanged,
        FORMAT(CollectedAt, 'yyyy-MM-dd HH:mm:ss') AS CollectedAt
    FROM ServiceStatus
    WHERE IsChanged = 1
      AND CollectedAt >= DATEADD(MINUTE, -15, GETDATE())
    ORDER BY CollectedAt DESC;
END
GO

-- 일간 요약 리포트
CREATE OR ALTER PROCEDURE sp_GetDailyReport
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Today DATE = CAST(GETDATE() AS DATE);

    SELECT
        COUNT(*)                        AS total_checks,
        ROUND(AVG(CpuUsagePct),1)       AS avg_cpu,
        ROUND(MAX(CpuUsagePct),1)       AS max_cpu,
        ROUND(AVG(MemUsagePct),1)       AS avg_mem,
        ROUND(MAX(MemUsagePct),1)       AS max_mem,
        ROUND(AVG(DiskUsagePct),1)      AS avg_disk,
        ROUND(MAX(DiskUsagePct),1)      AS max_disk,
        SUM(CASE WHEN OverallStatus = 'CRITICAL' THEN 1 ELSE 0 END) AS critical_count,
        SUM(CASE WHEN OverallStatus = 'WARNING'  THEN 1 ELSE 0 END) AS warning_count,
        SUM(CASE WHEN OverallStatus = 'OK'       THEN 1 ELSE 0 END) AS ok_count,
        FORMAT(@Today, 'yyyy-MM-dd')    AS report_date
    FROM ServerMetrics
    WHERE CAST(CollectedAt AS DATE) = @Today;
END
GO

-- 주간 요약 리포트
CREATE OR ALTER PROCEDURE sp_GetWeeklyReport
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        CAST(CollectedAt AS DATE)       AS check_date,
        COUNT(*)                        AS total_checks,
        ROUND(AVG(CpuUsagePct),1)       AS avg_cpu,
        ROUND(MAX(CpuUsagePct),1)       AS max_cpu,
        ROUND(AVG(MemUsagePct),1)       AS avg_mem,
        ROUND(MAX(DiskUsagePct),1)      AS max_disk,
        SUM(CASE WHEN OverallStatus != 'OK' THEN 1 ELSE 0 END) AS alert_count
    FROM ServerMetrics
    WHERE CollectedAt >= DATEADD(DAY, -7, GETDATE())
    GROUP BY CAST(CollectedAt AS DATE)
    ORDER BY check_date;
END
GO

PRINT '모니터링 DB 세팅 완료!';
GO
