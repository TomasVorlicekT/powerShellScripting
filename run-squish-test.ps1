param(
    [Parameter(Mandatory = $true)]
    [string]$TestName,

    [string]$RepoRoot = (Get-Location).Path,

    [string]$SquishDir = "C:\Users\VorlicekT\Squish for Qt 6.7.2",

    [string]$ArtifactsRoot,

    [string]$ServerHostname = "127.0.0.1",

    [int]$ServerPort = 4322
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Test-TcpPortOpen {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Hostname,

        [Parameter(Mandatory = $true)]
        [int]$Port
    )

    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $async = $client.BeginConnect($Hostname, $Port, $null, $null)
        $connected = $async.AsyncWaitHandle.WaitOne(1000, $false)
        if (-not $connected) {
            return $false
        }

        $client.EndConnect($async)
        return $true
    }
    catch {
        return $false
    }
    finally {
        $client.Close()
    }
}

function Wait-ForTcpPort {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Hostname,

        [Parameter(Mandatory = $true)]
        [int]$Port,

        [int]$TimeoutSeconds = 20
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-TcpPortOpen -Hostname $Hostname -Port $Port) {
            return $true
        }

        Start-Sleep -Milliseconds 500
    }

    return $false
}

function Find-TestCase {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Root,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $defaultSuite = Join-Path $Root "Tests\suite_RFEM6 AT"
    $defaultTestCase = Join-Path $defaultSuite $Name
    if ((Test-Path -LiteralPath $defaultSuite) -and (Test-Path -LiteralPath (Join-Path $defaultTestCase "test.py"))) {
        return @{
            SuitePath = $defaultSuite
            TestCasePath = $defaultTestCase
        }
    }

    $matches = Get-ChildItem -LiteralPath $Root -Directory -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq $Name -and (Test-Path -LiteralPath (Join-Path $_.FullName "test.py")) }

    foreach ($match in $matches) {
        $parent = $match.Parent
        while ($null -ne $parent) {
            if (Test-Path -LiteralPath (Join-Path $parent.FullName "suite.conf")) {
                return @{
                    SuitePath = $parent.FullName
                    TestCasePath = $match.FullName
                }
            }

            $parent = $parent.Parent
        }
    }

    throw "Unable to locate testcase '$Name' under '$Root'."
}

function New-SafeFolderName {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    return ($Value -replace '[<>:"/\\|?*]', "_")
}

if (-not $ArtifactsRoot) {
    $ArtifactsRoot = Join-Path $RepoRoot ".artifacts\squish-test-runner"
}

$runner = Join-Path $SquishDir "bin\squishrunner.exe"
$server = Join-Path $SquishDir "bin\squishserver.exe"

if (-not (Test-Path -LiteralPath $runner)) {
    throw "Squish runner not found at '$runner'."
}

if (-not (Test-Path -LiteralPath $server)) {
    throw "Squish server not found at '$server'."
}

$testCaseInfo = Find-TestCase -Root $RepoRoot -Name $TestName
$suitePath = $testCaseInfo.SuitePath
$testCasePath = $testCaseInfo.TestCasePath

$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$safeTestName = New-SafeFolderName -Value $TestName
$runRoot = Join-Path $ArtifactsRoot "${safeTestName}_html_${timestamp}"

New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
Set-Content -LiteralPath (Join-Path $ArtifactsRoot "latest_run_path.txt") -Value $runRoot

$startedServer = $false
$runnerLog = Join-Path $runRoot "runner.log"
$summaryPath = Join-Path $runRoot "run-summary.txt"

try {
    if (-not (Test-TcpPortOpen -Hostname $ServerHostname -Port $ServerPort)) {
        $startArgs = @(
            "--host", $ServerHostname,
            "--port", "$ServerPort",
            "--daemon"
        )

        $process = Start-Process -FilePath $server -ArgumentList $startArgs -PassThru -WindowStyle Hidden
        if ($null -eq $process) {
            throw "Failed to launch squishserver on ${ServerHostname}:${ServerPort}."
        }

        if (-not (Wait-ForTcpPort -Hostname $ServerHostname -Port $ServerPort)) {
            throw "Squish server did not start listening on ${ServerHostname}:${ServerPort}."
        }

        $startedServer = $true
    }

    $output = & $runner `
        --host $ServerHostname `
        --port $ServerPort `
        --testsuite $suitePath `
        --testcase $testCasePath `
        --reportgen "html,$runRoot" 2>&1

    $exitCode = $LASTEXITCODE
    $summaryLines = @(
        "TestName=$TestName"
        "SuitePath=$suitePath"
        "TestCasePath=$testCasePath"
        "RunRoot=$runRoot"
        "RunnerLog=$runnerLog"
        "HtmlIndex=$(Join-Path $runRoot 'index.html')"
        "ExitCode=$exitCode"
    )

    ($summaryLines + "" + $output) | Out-File -LiteralPath $runnerLog -Encoding utf8
    $summaryLines | Out-File -LiteralPath $summaryPath -Encoding utf8

    $summaryLines
    if ($output) {
        $output
    }
    exit $exitCode
}
finally {
    if ($startedServer) {
        & $server --stop --host $ServerHostname --port $ServerPort | Out-Null
    }
}
