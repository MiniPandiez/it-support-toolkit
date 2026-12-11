#Requires -Version 5.1
# Dependency-free test runner: works in Windows PowerShell 5.1 and PowerShell 7. Exit code 1 on any failure.
param([switch] $Integration)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'ItToolkit.psm1') -Force

$script:passed = 0
$script:failed = 0
function Assert-Equal($Expected, $Actual, [string] $Name) {
    if ("$Expected" -ceq "$Actual") { $script:passed++ }
    else { $script:failed++; Write-Host "FAIL: $Name (expected '$Expected', got '$Actual')" -ForegroundColor Red }
}
function Assert-True([bool] $Condition, [string] $Name) { Assert-Equal $true $Condition $Name }

$now = [datetime]'2026-12-11 09:00'

# Disk space: pass needs 20% and 20 GB free; warn from 10%; fail below.
Assert-Equal 'Pass' (Test-DiskSpace 'C:' 120 476).Status 'disk: 25% free passes'
Assert-Equal 'Warn' (Test-DiskSpace 'C:' 60 476).Status 'disk: 12.6% free warns'
Assert-Equal 'Fail' (Test-DiskSpace 'C:' 30 476).Status 'disk: 6.3% free fails'
Assert-Equal 'Warn' (Test-DiskSpace 'C:' 15 60).Status 'disk: 25% but only 15 GB warns'
Assert-Equal 'Unknown' (Test-DiskSpace 'C:' 0 0).Status 'disk: unreadable size is unknown'
Assert-True ((Test-DiskSpace 'C:' 30 476).Fix -ne '') 'disk: failures come with a fix'

# Windows updates
Assert-Equal 'Pass' (Test-PatchAge $now.AddDays(-10) $now).Status 'patch: 10 days passes'
Assert-Equal 'Pass' (Test-PatchAge $now.AddDays(-35) $now).Status 'patch: 35 days is the pass boundary'
Assert-Equal 'Warn' (Test-PatchAge $now.AddDays(-36) $now).Status 'patch: 36 days warns'
Assert-Equal 'Fail' (Test-PatchAge $now.AddDays(-90) $now).Status 'patch: 90 days fails'
Assert-Equal 'Unknown' (Test-PatchAge $null $now).Status 'patch: no history is unknown'

# Restart status
Assert-Equal 'Pass' (Test-Uptime $now.AddDays(-2) $now).Status 'uptime: 2 days passes'
Assert-Equal 'Warn' (Test-Uptime $now.AddDays(-2) $now $true).Status 'uptime: pending reboot warns even when recent'
Assert-Equal 'Warn' (Test-Uptime $now.AddDays(-12) $now).Status 'uptime: 12 days warns'
Assert-Equal 'Fail' (Test-Uptime $now.AddDays(-45) $now).Status 'uptime: 45 days fails'

# Required software
$required = @(
    [pscustomobject]@{ Name = 'Web browser'; Match = 'Google Chrome|Microsoft Edge' },
    [pscustomobject]@{ Name = 'VPN client'; Match = 'GlobalProtect|AnyConnect' }
)
$sw = @(Test-RequiredSoftware -Installed @('Microsoft Edge', 'Zoom', 'Microsoft Edge') -Required $required)
Assert-Equal 2 $sw.Count 'software: one result per required item'
Assert-Equal 'Pass' $sw[0].Status 'software: browser found'
Assert-Equal 'Installed: Microsoft Edge' $sw[0].Detail 'software: duplicates are listed once'
Assert-Equal 'Fail' $sw[1].Status 'software: missing VPN client fails'
Assert-True ($sw[1].Fix -match 'VPN client') 'software: fix names the missing program'
Assert-Equal 'Fail' (@(Test-RequiredSoftware -Installed @() -Required $required))[0].Status 'software: empty machine fails'
$many = @(Test-RequiredSoftware -Installed @('Edge A', 'Edge B', 'Edge C', 'Edge D', 'Edge E') -Required @([pscustomobject]@{ Name = 'x'; Match = 'Edge' }))
Assert-Equal 'Installed: Edge A, Edge B, Edge C and 2 more' $many[0].Detail 'software: long lists are shortened'

# The shipped config must not be fooled by look-alike programs.
$config = @(Get-Content (Join-Path $root 'config\required-software.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ })
$teams = @($config | Where-Object Name -eq 'Microsoft Teams')
Assert-Equal 'Fail' (@(Test-RequiredSoftware -Installed @('Microsoft Teams Meeting Add-in for Microsoft Office') -Required $teams))[0].Status 'config: the Outlook Teams add-in is not Teams'
Assert-Equal 'Pass' (@(Test-RequiredSoftware -Installed @('MSTeams') -Required $teams))[0].Status 'config: new Teams counts'
Assert-Equal 'Pass' (@(Test-RequiredSoftware -Installed @('Microsoft Teams classic') -Required $teams))[0].Status 'config: classic Teams counts'
$browser = @($config | Where-Object Name -eq 'Web browser')
Assert-Equal 'Fail' (@(Test-RequiredSoftware -Installed @('Microsoft Edge WebView2 Runtime') -Required $browser))[0].Status 'config: WebView2 is not a browser'

# Antivirus
Assert-Equal 'Pass' (Test-Antivirus ([pscustomobject]@{ AntivirusEnabled = $true; RealTimeProtectionEnabled = $true; AntivirusSignatureAge = 0 })).Status 'antivirus: on and current passes'
Assert-Equal 'Warn' (Test-Antivirus ([pscustomobject]@{ AntivirusEnabled = $true; RealTimeProtectionEnabled = $true; AntivirusSignatureAge = 9 })).Status 'antivirus: old definitions warn'
Assert-Equal 'Fail' (Test-Antivirus ([pscustomobject]@{ AntivirusEnabled = $true; RealTimeProtectionEnabled = $false; AntivirusSignatureAge = 0 })).Status 'antivirus: real-time off fails'
Assert-Equal 'Unknown' (Test-Antivirus $null).Status 'antivirus: unreadable is unknown'

# Firewall
$on = [pscustomobject]@{ Name = 'Domain'; Enabled = $true }
$off = [pscustomobject]@{ Name = 'Public'; Enabled = $false }
Assert-Equal 'Pass' (Test-Firewall @($on)).Status 'firewall: all on passes'
Assert-Equal 'Fail' (Test-Firewall @($on, $off)).Status 'firewall: one profile off fails'
Assert-Equal 'Off for: Public' (Test-Firewall @($on, $off)).Detail 'firewall: names the profile that is off'
Assert-Equal 'Unknown' (Test-Firewall @()).Status 'firewall: no profiles is unknown'

# Encryption
Assert-Equal 'Pass' (Test-DiskEncryption ([pscustomobject]@{ ProtectionStatus = 'On'; EncryptionPercentage = 100 })).Status 'bitlocker: on passes'
Assert-Equal 'Fail' (Test-DiskEncryption ([pscustomobject]@{ ProtectionStatus = 'Off'; EncryptionPercentage = 0 })).Status 'bitlocker: off fails'
Assert-True ((Test-DiskEncryption $null).Detail -match 'administrator') 'bitlocker: unreadable says to run as administrator'

# Network: diagnosed in order (gateway, then DNS, then internet)
Assert-Equal 'Pass' (Test-Network $true $true $true).Status 'network: all good passes'
Assert-True ((Test-Network $false $false $false).Detail -match 'gateway') 'network: no gateway is reported first'
Assert-True ((Test-Network $true $false $false).Detail -match 'DNS') 'network: DNS failure is reported next'
Assert-Equal 'Warn' (Test-Network $true $true $false).Status 'network: DNS works but site down warns'

# Overall status
Assert-Equal 'Ready' (Get-OverallStatus @((New-CheckResult 'a' 'b' 'Pass'))) 'overall: all pass is ready'
Assert-Equal 'Needs attention' (Get-OverallStatus @((New-CheckResult 'a' 'b' 'Pass'), (New-CheckResult 'a' 'c' 'Unknown'))) 'overall: unknown needs attention'
Assert-Equal 'Fail' (Get-OverallStatus @((New-CheckResult 'a' 'b' 'Warn'), (New-CheckResult 'a' 'c' 'Fail'))) 'overall: any fail fails'

# HTML report escapes text taken from the machine
$html = New-HtmlReport -Inventory ([pscustomobject]@{ ComputerName = '<script>x</script>' }) -Results @((New-CheckResult 'Software' 'App' 'Fail' 'Tom & Jerry <b>'))
Assert-True ($html -notmatch '<script>') 'html: device text is escaped'
Assert-True ($html -match 'Tom &amp; Jerry &lt;b&gt;') 'html: detail text is escaped'

# Inventory file keeps one current row per device
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("inv-test-" + [guid]::NewGuid() + '.csv')
try {
    Assert-Equal 1 (Update-InventoryFile $tmp ([pscustomobject]@{ ComputerName = 'LAP-01'; SerialNumber = 'S1'; RamGB = 16 })) 'inventory: first device'
    Assert-Equal 2 (Update-InventoryFile $tmp ([pscustomobject]@{ ComputerName = 'LAP-02'; SerialNumber = 'S2'; RamGB = 8 })) 'inventory: second device'
    Assert-Equal 2 (Update-InventoryFile $tmp ([pscustomobject]@{ ComputerName = 'LAP-01-RENAMED'; SerialNumber = 'S1'; RamGB = 32 })) 'inventory: same serial replaces the old row'
    $rows = @(Import-Csv $tmp)
    Assert-Equal '32' (@($rows | Where-Object SerialNumber -eq 'S1'))[0].RamGB 'inventory: keeps the newest reading'
} finally {
    Remove-Item $tmp -ErrorAction SilentlyContinue
}

# Optional: run the real script on this machine and check its outputs.
if ($Integration) {
    $out = Join-Path ([System.IO.Path]::GetTempPath()) ("check-" + [guid]::NewGuid())
    try {
        & (Join-Path $root 'Invoke-WorkstationCheck.ps1') -OutputDirectory $out -SkipNetwork | Out-Null
        $json = Get-ChildItem $out -Filter *.json | Select-Object -First 1
        Assert-True ($null -ne $json) 'integration: JSON report written'
        $report = Get-Content $json.FullName -Raw | ConvertFrom-Json
        Assert-True (@($report.Checks).Count -ge 8) 'integration: at least 8 checks ran'
        Assert-True (@($report.Checks | Where-Object { $_.Status -notin 'Pass', 'Warn', 'Fail', 'Unknown' }).Count -eq 0) 'integration: every status is valid'
        Assert-True (Test-Path (Join-Path $out 'inventory.csv')) 'integration: inventory written'
        Assert-True (@(Get-ChildItem $out -Filter *.html).Count -eq 1) 'integration: HTML report written'
    } finally {
        Remove-Item $out -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "$script:passed passed, $script:failed failed"
if ($script:failed -gt 0) { exit 1 }
