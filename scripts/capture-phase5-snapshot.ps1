param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('before', 'after')]
    [string]$Stage,
    [string]$OutputRoot = 'docs/evidencias/fase5'
)

# Read-only Docker, HTTP and SQL checks. This script NEVER runs down/up or INSERT.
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
    finally { $ErrorActionPreference = $previousPreference }
    if ($exitCode -ne 0) {
        throw "Docker command failed (exit $exitCode); raw output withheld to protect credentials."
    }
    return ($lines -join [Environment]::NewLine)
}

function Save-Evidence {
    param([string]$Name, [string]$Text)
    foreach ($secret in $script:SecretValues) {
        if (-not [string]::IsNullOrEmpty($secret)) { $Text = $Text.Replace($secret, '[REDACTED]') }
    }
    $Text | Out-File -Encoding utf8 -FilePath (Join-Path $outputDirectory $Name)
}

function Invoke-MySqlQuery {
    param([string]$Sql)
    $client = 'MYSQL_PWD=$MYSQL_PASSWORD exec mysql --protocol=TCP --host=127.0.0.1 --user=$MYSQL_USER --database=$MYSQL_DATABASE --batch --raw --skip-column-names'
    return Invoke-Docker -Arguments @('compose', 'exec', '-T', 'mysql', 'sh', '-c', $client) -InputText $Sql
}

Push-Location $repositoryRoot
try {
    $outputDirectory = Join-Path $OutputRoot $Stage
    if (Test-Path -LiteralPath (Join-Path $outputDirectory 'snapshot.json')) {
        throw 'Snapshot already exists. Choose another OutputRoot; do not overwrite historical evidence.'
    }
    $config = Invoke-Docker -Arguments @('compose', 'config', '--format', 'json') | ConvertFrom-Json
    if ($config.name -ne 'petclinic' -or (@($config.services.PSObject.Properties.Name | Sort-Object) -join ',') -ne 'app,mysql') {
        throw 'Unexpected Compose project or services.'
    }
    $script:SecretValues = @($config.services.app.environment.MYSQL_PASS, $config.services.mysql.environment.MYSQL_PASSWORD, $config.services.mysql.environment.MYSQL_ROOT_PASSWORD)
    $appId = (Invoke-Docker -Arguments @('compose', 'ps', '-q', 'app')).Trim()
    $mysqlId = (Invoke-Docker -Arguments @('compose', 'ps', '-q', 'mysql')).Trim()
    if (-not $appId -or -not $mysqlId) { throw 'Both services must be running.' }
    $app = (Invoke-Docker -Arguments @('inspect', $appId) | ConvertFrom-Json)[0]
    $mysql = (Invoke-Docker -Arguments @('inspect', $mysqlId) | ConvertFrom-Json)[0]
    foreach ($container in @($app, $mysql)) {
        if ($container.Config.Labels.'com.docker.compose.project' -ne 'petclinic') { throw 'Unexpected project label.' }
        foreach ($pair in $container.Config.Env) {
            if ($pair -match '^(MYSQL_PASS|MYSQL_PASSWORD|MYSQL_ROOT_PASSWORD)=(.*)$') { $script:SecretValues += $Matches[2] }
        }
    }
    if (-not $app.State.Running -or $mysql.State.Health.Status -ne 'healthy') { throw 'App must be running and MySQL healthy.' }

    # Mandatory precondition: a missing/ambiguous owner aborts all checks.
    $ownerQuery = "SELECT JSON_OBJECT('id', id, 'first_name', first_name, 'last_name', last_name, 'address', address, 'city', city, 'telephone', telephone) FROM owners WHERE BINARY last_name = 'PersistenciaApe' ORDER BY id;"
    $ownerLines = @((Invoke-MySqlQuery -Sql $ownerQuery) -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($ownerLines.Count -ne 1) { throw 'PersistenciaApe must already exist uniquely. Stop; do not recreate services or insert the owner.' }
    $owner = $ownerLines[0] | ConvertFrom-Json
    $ownerData = [ordered]@{}
    foreach ($field in @('id', 'first_name', 'last_name', 'address', 'city', 'telephone')) { $ownerData[$field] = $owner.$field }
    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
    Save-Evidence -Name 'owner-query.sql' -Text $ownerQuery
    Save-Evidence -Name 'owner.json' -Text ($ownerData | ConvertTo-Json)

    $deadline = (Get-Date).AddSeconds(180)
    $ready = $false
    do {
        try {
            $homeResponse = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/' -TimeoutSec 10
            $healthResponse = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/actuator/health' -TimeoutSec 10
            $healthText = if ($healthResponse.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($healthResponse.Content) } else { [string]$healthResponse.Content }
            $health = $healthText | ConvertFrom-Json
            $ready = $homeResponse.StatusCode -eq 200 -and $healthResponse.StatusCode -eq 200 -and $health.status -eq 'UP'
        }
        catch { $ready = $false }
        if (-not $ready) { Start-Sleep -Seconds 2 }
    } while (-not $ready -and (Get-Date) -lt $deadline)
    if (-not $ready) { throw 'HTTP/Actuator readiness timed out.' }
    $ownerResponse = Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:8080/owners/$($owner.id)" -TimeoutSec 15
    $searchResponse = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:8080/owners?lastName=PersistenciaApe' -TimeoutSec 15
    $decodedPage = [Net.WebUtility]::HtmlDecode($ownerResponse.Content)
    $displayChecks = [ordered]@{}
    foreach ($field in @('first_name', 'last_name', 'address', 'city', 'telephone')) {
        $displayChecks[$field] = $decodedPage.Contains([string]$owner.$field)
        if (-not $displayChecks[$field]) { throw 'Owner fields from SQL do not match its application page.' }
    }
    if ($ownerResponse.StatusCode -ne 200 -or $searchResponse.StatusCode -ne 200 -or $searchResponse.Content -notmatch 'PersistenciaApe') {
        throw 'Owner is not visible through the application.'
    }
    $http = [ordered]@{ HomeStatus=$homeResponse.StatusCode; HealthStatus=$healthResponse.StatusCode; Health=$health; OwnerPageStatus=$ownerResponse.StatusCode; OwnerUrl=$ownerResponse.BaseResponse.ResponseUri.AbsoluteUri; SearchStatus=$searchResponse.StatusCode; SearchFinalUrl=$searchResponse.BaseResponse.ResponseUri.AbsoluteUri; OwnerFieldsDisplayed=$displayChecks }
    Save-Evidence -Name 'http.json' -Text ($http | ConvertTo-Json -Depth 6)

    $metadataQuery = "SELECT JSON_OBJECT('version', VERSION(), 'database', DATABASE(), 'account', CURRENT_USER(), 'server_uuid', @@server_uuid);"
    $metadata = Invoke-MySqlQuery -Sql $metadataQuery | ConvertFrom-Json
    if ($metadata.account -match '^root@' -or $metadata.version -notmatch '^8\.4\.') { throw 'Unexpected application account or database version.' }
    $networkName = $config.networks.backend.name
    $volumeName = $config.volumes.mysql_data.name
    $volumeMount = @($mysql.Mounts | Where-Object { $_.Type -eq 'volume' -and $_.Name -eq 'petclinic_mysql_data' -and $_.Destination -eq '/var/lib/mysql' })
    if ($volumeName -ne 'petclinic_mysql_data' -or $volumeMount.Count -ne 1) { throw 'Unexpected MySQL storage.' }
    $volume = (Invoke-Docker -Arguments @('volume', 'inspect', $volumeName) | ConvertFrom-Json)[0]
    $network = (Invoke-Docker -Arguments @('network', 'inspect', $networkName) | ConvertFrom-Json)[0]
    $appAddress = $app.NetworkSettings.Networks.$networkName.IPAddress
    $sessionQuery = "SELECT JSON_OBJECT('user', USER, 'host', SUBSTRING_INDEX(HOST, ':', 1), 'database', DB) FROM information_schema.PROCESSLIST WHERE USER = SUBSTRING_INDEX(CURRENT_USER(), '@', 1) ORDER BY ID;"
    $sessions = @((Invoke-MySqlQuery -Sql $sessionQuery) -split '\r?\n' | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
    $appSessions = @($sessions | Where-Object { $_.host -eq $appAddress -and $_.database -eq $metadata.database })
    if ($appSessions.Count -lt 1) { throw 'No connection from the app container was found in MySQL.' }
    Save-Evidence -Name 'mysql-metadata-query.sql' -Text ($metadataQuery + [Environment]::NewLine + $sessionQuery)
    Save-Evidence -Name 'mysql.json' -Text ([ordered]@{Metadata=$metadata;AppAddress=$appAddress;AppSessionsFound=$appSessions.Count;Sessions=$sessions} | ConvertTo-Json -Depth 6)

    Save-Evidence -Name 'exec-app-id.txt' -Text (Invoke-Docker -Arguments @('compose', 'exec', '-T', 'app', 'id'))
    Save-Evidence -Name 'exec-app-pwd.txt' -Text (Invoke-Docker -Arguments @('compose', 'exec', '-T', 'app', 'pwd'))
    Save-Evidence -Name 'exec-app-java.txt' -Text (Invoke-Docker -Arguments @('compose', 'exec', '-T', 'app', 'java', '-version'))
    Save-Evidence -Name 'exec-app-files.txt' -Text (Invoke-Docker -Arguments @('compose', 'exec', '-T', 'app', 'ls', '-l', '/app'))
    Save-Evidence -Name 'exec-mysql-version.txt' -Text (Invoke-Docker -Arguments @('compose', 'exec', '-T', 'mysql', 'mysql', '--version'))
    Save-Evidence -Name 'app-logs.txt' -Text (Invoke-Docker -Arguments @('compose', 'logs', '--no-color', '--tail', '200', 'app'))
    Save-Evidence -Name 'mysql-logs.txt' -Text (Invoke-Docker -Arguments @('compose', 'logs', '--no-color', '--tail', '200', 'mysql'))
    Save-Evidence -Name 'compose-ps.txt' -Text (Invoke-Docker -Arguments @('compose', 'ps'))

    $sampleStarted = Get-Date -Format o
    $statsText = Invoke-Docker -Arguments @('stats', '--no-stream', '--format', '{{json .}}', $appId, $mysqlId)
    $sampleFinished = Get-Date -Format o
    $statsRows = @($statsText -split '\r?\n' | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
    Save-Evidence -Name 'docker-stats.jsonl' -Text $statsText
    Save-Evidence -Name 'resource-sample.json' -Text ([ordered]@{StartedAt=$sampleStarted;FinishedAt=$sampleFinished;Containers=$statsRows;Note='Instantaneous Docker Desktop sample; not a benchmark, sizing recommendation or AWS cost estimate.'} | ConvertTo-Json -Depth 6)

    $snapshot = [ordered]@{
        Stage = $Stage
        CapturedAt = (Get-Date -Format o)
        Project = $config.name
        Owner = $ownerData
        App = [ordered]@{Id=$app.Id;Image=$app.Image;Running=$app.State.Running;Address=$appAddress;OwnerPageStatus=$ownerResponse.StatusCode;SearchStatus=$searchResponse.StatusCode}
        MySql = [ordered]@{Id=$mysql.Id;Image=$mysql.Image;Running=$mysql.State.Running;Health=$mysql.State.Health.Status;Version=$metadata.version;Account=$metadata.account;ServerUuid=$metadata.server_uuid;AppSessions=$appSessions.Count}
        Volume = [ordered]@{Name=$volume.Name;CreatedAt=$volume.CreatedAt;Driver=$volume.Driver;Mountpoint=$volume.Mountpoint;Source=$volumeMount[0].Source;Destination=$volumeMount[0].Destination;ReadWrite=$volumeMount[0].RW}
        Network = [ordered]@{Name=$network.Name;Id=$network.Id}
        Http = $http
        ComposeFileSha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath 'docker-compose.yml').Hash
        DataWritesPerformedByScript = $false
    }
    Save-Evidence -Name 'snapshot.json' -Text ($snapshot | ConvertTo-Json -Depth 8)
    [ordered]@{Stage=$Stage;OwnerId=$owner.id;OwnerLastName=$owner.last_name;AppId=$app.Id;MySqlId=$mysql.Id;Volume=$volume.Name;MySqlHealth=$mysql.State.Health.Status;HttpStatus=$homeResponse.StatusCode;Actuator=$health.status;OutputDirectory=$outputDirectory} | ConvertTo-Json | Write-Output
}
finally {
    $script:SecretValues = @()
    Pop-Location
}
