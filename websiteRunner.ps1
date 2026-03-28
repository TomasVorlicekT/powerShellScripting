param(
    [int]$ServerPort = 8080
)


Set-Content -Path ./index.html -Value "<h1>Hello PowerShell!</h1>"

[string]$RepoRoot = (Get-Location).Path

[string]$ServerHostname = "http://localhost"

[string]$PythonLocation = (Get-Command python).Source
[string]$PythonArgs = "-m http.server ${ServerPort} --directory `"${RepoRoot}`""

$process = Start-Process -FilePath $PythonLocation -ArgumentList $PythonArgs -PassThru


[string]$FirefoxPath = "C:\Program Files\Mozilla Firefox\firefox.exe" 
[string]$FirefoxStartArgs = "${ServerHostname}:${ServerPort}"


Start-Process -FilePath $FirefoxPath -ArgumentList $FirefoxStartArgs

Read-Host -Prompt "Press Enter to exit the process and shut down the server..."
Stop-Process -InputObject $process
