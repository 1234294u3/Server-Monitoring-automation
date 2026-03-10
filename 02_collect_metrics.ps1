# ============================================================
# collect_metrics.ps1
# Windows Server 메트릭 수집 → MSSQL 저장
# 작업 스케줄러로 10분마다 실행
# ============================================================

param(
    [string]$SqlServer   = "localhost",
    [string]$Database    = "HRTestDB",
    [string]$SqlUser     = "sa",
    [string]$SqlPassword = "YourPassword123!"
)

# ── MSSQL 연결 함수 ──────────────────────────────────────────
function Invoke-SqlQuery {
    param([string]$Query)

    $conn = New-Object System.Data.SqlClient.SqlConnection
    $conn.ConnectionString = "Server=$SqlServer;Database=$Database;User Id=$SqlUser;Password=$SqlPassword;TrustServerCertificate=True;"

    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = $Query
        $cmd.CommandTimeout = 30
        $cmd.ExecuteNonQuery() | Out-Null
    } catch {
        Write-Error "SQL 오류: $_"
    } finally {
        $conn.Close()
    }
}

# ── 1. CPU 사용률 ─────────────────────────────────────────────
$cpu = (Get-CimInstance -ClassName Win32_Processor | 
        Measure-Object -Property LoadPercentage -Average).Average

# ── 2. 메모리 사용률 ──────────────────────────────────────────
$os        = Get-CimInstance -ClassName Win32_OperatingSystem
$memTotal  = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
$memFree   = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
$memUsed   = [math]::Round($memTotal - $memFree, 2)
$memPct    = [math]::Round(($memUsed / $memTotal) * 100, 2)

# ── 3. 디스크 사용률 (C:) ─────────────────────────────────────
$disk      = Get-PSDrive -Name C
$diskTotal = [math]::Round(($disk.Used + $disk.Free) / 1GB, 2)
$diskUsed  = [math]::Round($disk.Used / 1GB, 2)
$diskPct   = [math]::Round(($diskUsed / $diskTotal) * 100, 2)

# ── 4. MSSQL 연결 상태 ────────────────────────────────────────
$mssqlStatus = "OFFLINE"
$mssqlConns  = 0

try {
    $testConn = New-Object System.Data.SqlClient.SqlConnection
    $testConn.ConnectionString = "Server=$SqlServer;Database=master;User Id=$SqlUser;Password=$SqlPassword;TrustServerCertificate=True;Connect Timeout=5;"
    $testConn.Open()

    $testCmd = $testConn.CreateCommand()
    $testCmd.CommandText = "SELECT COUNT(*) FROM sys.dm_exec_sessions WHERE is_user_process = 1"
    $mssqlConns  = $testCmd.ExecuteScalar()
    $mssqlStatus = "ONLINE"
    $testConn.Close()
} catch {
    $mssqlStatus = "OFFLINE"
}

# ── 5. 전체 상태 판단 ─────────────────────────────────────────
$overallStatus = "OK"

if ($cpu -ge 90 -or $memPct -ge 90 -or $diskPct -ge 90 -or $mssqlStatus -eq "OFFLINE") {
    $overallStatus = "CRITICAL"
} elseif ($cpu -ge 75 -or $memPct -ge 80 -or $diskPct -ge 80) {
    $overallStatus = "WARNING"
}

# ── 6. MSSQL에 저장 ───────────────────────────────────────────
$insertMetric = @"
INSERT INTO ServerMetrics 
    (CpuUsagePct, MemTotalGB, MemUsedGB, MemUsagePct,
     DiskTotalGB, DiskUsedGB, DiskUsagePct,
     MssqlStatus, MssqlConnCount, OverallStatus)
VALUES
    ($cpu, $memTotal, $memUsed, $memPct,
     $diskTotal, $diskUsed, $diskPct,
     '$mssqlStatus', $mssqlConns, '$overallStatus')
"@

Invoke-SqlQuery -Query $insertMetric

# ── 7. Windows 서비스 상태 수집 ──────────────────────────────
$monitoredServices = @(
    "MSSQLSERVER",       # SQL Server
    "SQLSERVERAGENT",    # SQL Server Agent
    "W3SVC",             # IIS
    "wuauserv",          # Windows Update
    "WinRM",             # Windows Remote Management
    "EventLog"           # Windows Event Log
)

foreach ($svcName in $monitoredServices) {
    $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
    if (-not $svc) { continue }

    $currentStatus = $svc.Status.ToString()
    $displayName   = $svc.DisplayName

    # 직전 상태 조회
    $prevQuery = @"
SELECT TOP 1 Status FROM ServiceStatus
WHERE ServiceName = '$svcName'
ORDER BY StatusID DESC
"@

    $prevStatus = "Unknown"
    $conn2 = New-Object System.Data.SqlClient.SqlConnection
    $conn2.ConnectionString = "Server=$SqlServer;Database=$Database;User Id=$SqlUser;Password=$SqlPassword;TrustServerCertificate=True;"

    try {
        $conn2.Open()
        $cmd2 = $conn2.CreateCommand()
        $cmd2.CommandText = $prevQuery
        $reader = $cmd2.ExecuteReader()
        if ($reader.Read()) { $prevStatus = $reader[0].ToString() }
        $reader.Close()
    } catch {} finally { $conn2.Close() }

    $isChanged = if ($prevStatus -ne "Unknown" -and $prevStatus -ne $currentStatus) { 1 } else { 0 }

    $insertSvc = @"
INSERT INTO ServiceStatus (ServiceName, DisplayName, Status, PrevStatus, IsChanged)
VALUES ('$svcName', '$displayName', '$currentStatus', '$prevStatus', $isChanged)
"@
    Invoke-SqlQuery -Query $insertSvc
}

# ── 로그 출력 ─────────────────────────────────────────────────
Write-Host "[$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))] 수집 완료"
Write-Host "  CPU: $cpu% | MEM: $memPct% | DISK: $diskPct% | MSSQL: $mssqlStatus | 상태: $overallStatus"
