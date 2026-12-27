param(
    [string]$OutputDirectory = 'docs/evidencias/fase4'
)

# Read-only checks. Never persist the raw resolved config or container environment.
$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$script:SecretValues = @()

function Invoke-Docker {
    param([string[]]$Arguments, [string]$InputText)
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($PSBoundParameters.ContainsKey('InputText')) {
            $lines = @($InputText | & docker @Arguments 2>&1 | ForEach-Object { $_.ToString() })
        }
        else {
            $lines = @(& docker @Arguments 2>&1 | ForEach-Object { $_.ToString() })
        }
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    if ($exitCode -ne 0) {
        throw "Docker command failed (exit $exitCode); raw output withheld to protect credentials."
    }
    return ($lines -join [Environment]::NewLine)
}

function Save-Evidence {
    param([string]$Name, [string]$Text)
    foreach ($secret in $script:SecretValues) {
        if (-not [string]::IsNullOrEmpty($secret)) {
            $Text = $Text.Replace($secret, '[REDACTED]')
        }
    }
    $Text | Out-File -Encoding utf8 -FilePath (Join-Path $OutputDirectory $Name)
}

function Invoke-MySqlQuery {
    param([string]$Sql)
    # The password is expanded only inside the container into MYSQL_PWD, not argv.
    $client = 'MYSQL_PWD=$MYSQL_PASSWORD exec mysql --protocol=TCP --host=127.0.0.1 --user=$MYSQL_USER --database=$MYSQL_DATABASE --batch --raw --skip-column-names'
    return Invoke-Docker -Arguments @('compose', 'exec', '-T', 'mysql', 'sh', '-c', $client) -InputText $Sql
}

Push-Location $repositoryRoot
try {
    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    $rawConfig = Invoke-Docker -Arguments @('compose', 'config', '--format', 'json')
    try {
        $config = $rawConfig | ConvertFrom-Json
    }
    catch {
        throw 'Cannot parse resolved Compose config; its content is not displayed.'
    }
    $script:SecretValues = @(
        $config.services.app.environment.MYSQL_PASS
        $config.services.mysql.environment.MYSQL_PASSWORD
        $config.services.mysql.environment.MYSQL_ROOT_PASSWORD
    ) | Where-Object { -not [string]::IsNullOrEmpty($_) } | Select-Object -Unique

    $serviceNames = @($config.services.PSObject.Properties.Name | Sort-Object)
    if (($serviceNames -join ',') -ne 'app,mysql') { throw 'Expected only app and mysql services.' }
    if ($config.services.app.environment.MYSQL_USER -eq 'root') { throw 'App must not use root.' }
    if ($config.services.app.environment.MYSQL_URL -match '(?i)([?&](password|user)=|://[^/]*@)') {
        throw 'MYSQL_URL must not embed credentials; use separate environment variables.'
    }
    if ($config.services.app.environment.MYSQL_PASS -ne $config.services.mysql.environment.MYSQL_PASSWORD) {
        throw 'App and database passwords do not match.'
    }
    if ($config.services.app.depends_on.mysql.condition -ne 'service_healthy') {
        throw 'MySQL health dependency is missing.'
    }

    $safeConfig = $rawConfig | ConvertFrom-Json
    $safeConfig.services.app.environment.MYSQL_PASS = '[REDACTED]'
    $safeConfig.services.mysql.environment.MYSQL_PASSWORD = '[REDACTED]'
    $safeConfig.services.mysql.environment.MYSQL_ROOT_PASSWORD = '[REDACTED]'
    Save-Evidence -Name 'compose-config-redacted.json' -Text ($safeConfig | ConvertTo-Json -Depth 20)

    $appId = (Invoke-Docker -Arguments @('compose', 'ps', '-q', 'app')).Trim()
    $mysqlId = (Invoke-Docker -Arguments @('compose', 'ps', '-q', 'mysql')).Trim()
    if (-not $appId -or -not $mysqlId) { throw 'Both services must be running.' }
    $app = (Invoke-Docker -Arguments @('inspect', $appId) | ConvertFrom-Json)[0]
    $mysql = (Invoke-Docker -Arguments @('inspect', $mysqlId) | ConvertFrom-Json)[0]
    if (-not $app.State.Running -or $mysql.State.Health.Status -ne 'healthy') {
        throw 'App must be running and MySQL healthy.'
    }
    $bindings = @($app.HostConfig.PortBindings.'8080/tcp')
    if ($bindings.Count -ne 1 -or $bindings[0].HostIp -ne '127.0.0.1' -or $bindings[0].HostPort -ne '8080') {
        throw 'Unexpected app port binding.'
    }
    if (@($mysql.HostConfig.PortBindings.PSObject.Properties).Count -ne 0) {
        throw 'MySQL must not publish host ports.'
    }

    $deadline = (Get-Date).AddSeconds(120)
    $ready = $false
    do {
        try {
            $homeResponse = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/' -TimeoutSec 10
            $healthResponse = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/actuator/health' -TimeoutSec 10
            $healthText = if ($healthResponse.Content -is [byte[]]) {
                [Text.Encoding]::UTF8.GetString($healthResponse.Content)
            } else { [string]$healthResponse.Content }
            $healthBody = $healthText | ConvertFrom-Json
            $ready = $homeResponse.StatusCode -eq 200 -and $healthBody.status -eq 'UP'
        }
        catch { $ready = $false }
        if (-not $ready) { Start-Sleep -Seconds 2 }
    } while (-not $ready -and (Get-Date) -lt $deadline)
    if (-not $ready) { throw 'HTTP readiness timed out; no response body displayed.' }
    $vetsResponse = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/vets.html' -TimeoutSec 15
    if ($homeResponse.Content -notmatch 'PetClinic' -or $vetsResponse.Content -notmatch 'Carter') {
        throw 'PetClinic smoke test failed.'
    }
    $http = [ordered]@{
        HomeStatus = $homeResponse.StatusCode
        HealthStatus = $healthResponse.StatusCode
        HealthBody = $healthBody
        VetsStatus = $vetsResponse.StatusCode
        SampleVetFound = ($vetsResponse.Content -match 'Carter')
        CapturedAt = (Get-Date -Format o)
    }
    Save-Evidence -Name 'http-verification.json' -Text ($http | ConvertTo-Json -Depth 6)

    $queries = [ordered]@{
        Metadata = "SELECT JSON_OBJECT('version', VERSION(), 'database', DATABASE(), 'account', CURRENT_USER());"
        Tables = 'SELECT TABLE_NAME FROM information_schema.tables WHERE TABLE_SCHEMA = DATABASE() ORDER BY TABLE_NAME;'
        Counts = "SELECT JSON_OBJECT('vets', (SELECT COUNT(*) FROM vets), 'owners', (SELECT COUNT(*) FROM owners), 'pets', (SELECT COUNT(*) FROM pets), 'visits', (SELECT COUNT(*) FROM visits));"
        Sessions = "SELECT JSON_OBJECT('user', USER, 'host', SUBSTRING_INDEX(HOST, ':', 1), 'database', DB, 'command', COMMAND) FROM information_schema.PROCESSLIST WHERE USER = SUBSTRING_INDEX(CURRENT_USER(), '@', 1) ORDER BY ID;"
        Cipher = "SHOW SESSION STATUS LIKE 'Ssl_cipher';"
    }
    Save-Evidence -Name 'mysql-queries.sql' -Text ($queries.Values -join [Environment]::NewLine)
    $metadata = Invoke-MySqlQuery -Sql $queries.Metadata | ConvertFrom-Json
    $tables = @((Invoke-MySqlQuery -Sql $queries.Tables) -split '\r?\n' | Where-Object { $_ })
    $counts = Invoke-MySqlQuery -Sql $queries.Counts | ConvertFrom-Json
    $sessions = @((Invoke-MySqlQuery -Sql $queries.Sessions) -split '\r?\n' | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
    $cipher = ((Invoke-MySqlQuery -Sql $queries.Cipher) -split "`t")[1]
    $expectedTables = @('owners', 'pets', 'specialties', 'types', 'vet_specialties', 'vets', 'visits')
    if (($tables -join ',') -ne ($expectedTables -join ',')) { throw 'PetClinic tables are missing or unexpected.' }
    if ($metadata.version -notmatch '^8\.4\.' -or $metadata.account -match '^root@' -or $counts.vets -lt 1) {
        throw 'Unexpected MySQL version, account or sample data.'
    }
    $networkName = $config.networks.backend.name
    $volumeName = $config.volumes.mysql_data.name
    $appAddress = $app.NetworkSettings.Networks.$networkName.IPAddress
    $mysqlAddress = $mysql.NetworkSettings.Networks.$networkName.IPAddress
    $appSessions = @($sessions | Where-Object { $_.host -eq $appAddress -and $_.database -eq $metadata.database })
    if ($appSessions.Count -lt 1) { throw 'No MySQL connection from the app container was found.' }
    $mysqlVolume = @($mysql.Mounts | Where-Object { $_.Type -eq 'volume' -and $_.Name -eq $volumeName -and $_.Destination -eq '/var/lib/mysql' })
    if (-not $appAddress -or -not $mysqlAddress -or $mysqlVolume.Count -ne 1) {
        throw 'Shared network or named MySQL volume is missing.'
    }

    $sql = [ordered]@{
        Metadata = $metadata
        Tables = $tables
        RowCounts = $counts
        Sessions = $sessions
        AppAddress = $appAddress
        AppSessionsFound = $appSessions.Count
        SqlClientSslCipher = $cipher
        CapturedAt = (Get-Date -Format o)
    }
    Save-Evidence -Name 'mysql-verification.json' -Text ($sql | ConvertTo-Json -Depth 8)
    Save-Evidence -Name 'mysql-version.txt' -Text (Invoke-Docker -Arguments @('compose', 'exec', '-T', 'mysql', 'mysql', '--version'))
    Save-Evidence -Name 'network-inspect.json' -Text (Invoke-Docker -Arguments @('network', 'inspect', $networkName))
    Save-Evidence -Name 'volume-inspect.json' -Text (Invoke-Docker -Arguments @('volume', 'inspect', $volumeName))
    Save-Evidence -Name 'compose-ps.txt' -Text (Invoke-Docker -Arguments @('compose', 'ps'))
    Save-Evidence -Name 'app-logs.txt' -Text (Invoke-Docker -Arguments @('compose', 'logs', '--no-color', 'app'))
    Save-Evidence -Name 'mysql-logs.txt' -Text (Invoke-Docker -Arguments @('compose', 'logs', '--no-color', 'mysql'))

    $runtime = [ordered]@{
        Project = $config.name
        App = [ordered]@{ Name=$app.Name; ContainerId=$app.Id; ImageId=$app.Image; Running=$app.State.Running; RestartCount=$app.RestartCount; Binding='127.0.0.1:8080:8080'; Address=$appAddress; Profile=$config.services.app.environment.SPRING_PROFILES_ACTIVE; ComposeAutomatico=$config.services.app.environment.SPRING_DOCKER_COMPOSE_ENABLED }
        MySql = [ordered]@{ Name=$mysql.Name; ContainerId=$mysql.Id; ImageId=$mysql.Image; Running=$mysql.State.Running; RestartCount=$mysql.RestartCount; Health=$mysql.State.Health.Status; PublishedPorts=0; Address=$mysqlAddress; Version=$metadata.version; ApplicationAccount=$metadata.account }
        Network = $networkName
        Volume = [ordered]@{ Name=$volumeName; Destination='/var/lib/mysql'; ReadWrite=$mysqlVolume[0].RW }
        PersistenceRecreationTestPerformed = $false
        CapturedAt = (Get-Date -Format o)
    }
    Save-Evidence -Name 'runtime-summary.json' -Text ($runtime | ConvertTo-Json -Depth 8)
    $runtime | ConvertTo-Json -Depth 8 | Write-Output
}
finally {
    $script:SecretValues = @()
    Pop-Location
}
