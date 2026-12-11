#Requires -Version 5.1
<#
    ItToolkit: workstation readiness checks for onboarding and first-level support.

    The module has two halves:
      * Evaluation functions (Test-*) take plain values and return a check result.
        They never touch the system, so they are fully unit tested.
      * Collection functions (Get-*) read the real machine. Each one fails soft:
        if a reading needs administrator rights or a feature is missing, the
        check is reported as "Unknown" with the reason, instead of crashing.
#>

Set-StrictMode -Version 2.0

# ---------------------------------------------------------------------------
# Check results
# ---------------------------------------------------------------------------

function New-CheckResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Category,
        [Parameter(Mandatory)] [string] $Check,
        [Parameter(Mandatory)] [ValidateSet('Pass', 'Warn', 'Fail', 'Unknown')] [string] $Status,
        [string] $Detail = '',
        [string] $Fix = ''
    )
    [pscustomobject]@{
        Category = $Category
        Check    = $Check
        Status   = $Status
        Detail   = $Detail
        Fix      = $Fix
    }
}

# ---------------------------------------------------------------------------
# Evaluation (pure functions, unit tested)
# ---------------------------------------------------------------------------

function Test-DiskSpace {
    param(
        [Parameter(Mandatory)] [string] $Drive,
        [Parameter(Mandatory)] [double] $FreeGB,
        [Parameter(Mandatory)] [double] $TotalGB
    )
    if ($TotalGB -le 0) {
        return New-CheckResult 'Hardware' "Disk space ($Drive)" 'Unknown' 'Drive size could not be read.'
    }
    $percent = [math]::Round(100 * $FreeGB / $TotalGB, 1)
    $detail = '{0:N1} GB free of {1:N1} GB ({2}%)' -f $FreeGB, $TotalGB, $percent
    $fix = 'Run Disk Cleanup, empty the Recycle Bin, and move large files to OneDrive or a network share.'
    if ($percent -ge 20 -and $FreeGB -ge 20) { return New-CheckResult 'Hardware' "Disk space ($Drive)" 'Pass' $detail }
    if ($percent -ge 10) { return New-CheckResult 'Hardware' "Disk space ($Drive)" 'Warn' $detail $fix }
    New-CheckResult 'Hardware' "Disk space ($Drive)" 'Fail' $detail $fix
}

function Test-PatchAge {
    param(
        [Nullable[datetime]] $LastPatchDate,
        [datetime] $Now = (Get-Date)
    )
    $fix = 'Open Settings > Windows Update, install all updates, then restart.'
    if ($null -eq $LastPatchDate) {
        return New-CheckResult 'Security' 'Windows updates' 'Unknown' 'No update history was found.' $fix
    }
    $last = [datetime]$LastPatchDate   # PowerShell unwraps Nullable[datetime] automatically
    $days = [int][math]::Floor(($Now - $last).TotalDays)
    $detail = "Last update installed $days days ago ($($last.ToString('yyyy-MM-dd')))"
    if ($days -le 35) { return New-CheckResult 'Security' 'Windows updates' 'Pass' $detail }
    if ($days -le 60) { return New-CheckResult 'Security' 'Windows updates' 'Warn' $detail $fix }
    New-CheckResult 'Security' 'Windows updates' 'Fail' $detail $fix
}

function Test-Uptime {
    param(
        [Parameter(Mandatory)] [datetime] $LastBoot,
        [datetime] $Now = (Get-Date),
        [bool] $RebootPending = $false
    )
    $days = [math]::Round(($Now - $LastBoot).TotalDays, 1)
    $detail = "Up $days days"
    if ($RebootPending) {
        return New-CheckResult 'System' 'Restart status' 'Warn' "$detail; a restart is pending to finish updates" 'Save work and restart the computer.'
    }
    if ($days -le 7) { return New-CheckResult 'System' 'Restart status' 'Pass' $detail }
    if ($days -le 30) { return New-CheckResult 'System' 'Restart status' 'Warn' $detail 'Restart weekly so updates apply and memory is freed.' }
    New-CheckResult 'System' 'Restart status' 'Fail' $detail 'Restart now. Long uptimes often cause slowness and failed updates.'
}

function Test-RequiredSoftware {
    <#
        $Installed: display names of installed programs.
        $Required:  objects with Name (what to report) and Match (a regular expression).
        Returns one result per required item.
    #>
    param(
        [AllowEmptyCollection()] [string[]] $Installed = @(),
        [Parameter(Mandatory)] [object[]] $Required
    )
    foreach ($item in $Required) {
        $found = @($Installed | Where-Object { $_ -match $item.Match } | Sort-Object -Unique)
        if ($found.Count -gt 0) {
            $shown = ($found | Select-Object -First 3) -join ', '
            if ($found.Count -gt 3) { $shown += " and $($found.Count - 3) more" }
            New-CheckResult 'Software' $item.Name 'Pass' ('Installed: ' + $shown)
        } else {
            New-CheckResult 'Software' $item.Name 'Fail' 'Not installed' "Install $($item.Name) from the company software portal, or open a ticket."
        }
    }
}

function Test-Antivirus {
    param($Status)  # an object with AntivirusEnabled, RealTimeProtectionEnabled, AntivirusSignatureAge
    $fix = 'Open Windows Security, turn on real-time protection and update definitions. Escalate if it stays off.'
    if ($null -eq $Status) {
        return New-CheckResult 'Security' 'Antivirus (Microsoft Defender)' 'Unknown' 'Defender status could not be read; another antivirus may be managing this device.'
    }
    if (-not $Status.AntivirusEnabled -or -not $Status.RealTimeProtectionEnabled) {
        return New-CheckResult 'Security' 'Antivirus (Microsoft Defender)' 'Fail' 'Real-time protection is off' $fix
    }
    if ($Status.AntivirusSignatureAge -gt 3) {
        return New-CheckResult 'Security' 'Antivirus (Microsoft Defender)' 'Warn' "Definitions are $($Status.AntivirusSignatureAge) days old" $fix
    }
    New-CheckResult 'Security' 'Antivirus (Microsoft Defender)' 'Pass' "Real-time protection on; definitions $($Status.AntivirusSignatureAge) day(s) old"
}

function Test-Firewall {
    param([AllowEmptyCollection()] [object[]] $Profiles = @())  # objects with Name and Enabled
    if ($Profiles.Count -eq 0) {
        return New-CheckResult 'Security' 'Firewall' 'Unknown' 'Firewall profiles could not be read.'
    }
    $off = @($Profiles | Where-Object { -not $_.Enabled } | ForEach-Object { $_.Name })
    if ($off.Count -eq 0) {
        return New-CheckResult 'Security' 'Firewall' 'Pass' ('On for all profiles: ' + (($Profiles | ForEach-Object { $_.Name }) -join ', '))
    }
    New-CheckResult 'Security' 'Firewall' 'Fail' ('Off for: ' + ($off -join ', ')) 'Turn the firewall back on in Windows Security > Firewall & network protection.'
}

function Test-DiskEncryption {
    param($Volume)  # an object with ProtectionStatus ('On'/'Off') and EncryptionPercentage, or $null
    if ($null -eq $Volume) {
        return New-CheckResult 'Security' 'Disk encryption (BitLocker)' 'Unknown' 'Needs administrator rights to read. Re-run as administrator.'
    }
    if ("$($Volume.ProtectionStatus)" -eq 'On') {
        return New-CheckResult 'Security' 'Disk encryption (BitLocker)' 'Pass' "Protection on ($($Volume.EncryptionPercentage)% encrypted)"
    }
    New-CheckResult 'Security' 'Disk encryption (BitLocker)' 'Fail' 'The system drive is not encrypted' 'Escalate to IT: company laptops must be encrypted before they hold company data.'
}

function Test-Network {
    param(
        [bool] $HasGateway,
        [bool] $DnsWorks,
        [bool] $InternetWorks
    )
    # Checked in the order a technician would: local network, then name lookup, then the wider internet.
    if (-not $HasGateway) {
        return New-CheckResult 'Network' 'Connectivity' 'Fail' 'No default gateway: not connected to a network' 'Check Wi-Fi or the cable, then run ipconfig /renew.'
    }
    if (-not $DnsWorks) {
        return New-CheckResult 'Network' 'Connectivity' 'Fail' 'Connected, but names do not resolve (DNS)' 'Run ipconfig /flushdns; if it persists, check DNS settings or the VPN.'
    }
    if (-not $InternetWorks) {
        return New-CheckResult 'Network' 'Connectivity' 'Warn' 'DNS works but the test site did not respond' 'A firewall or proxy may be blocking traffic; try another site, then escalate.'
    }
    New-CheckResult 'Network' 'Connectivity' 'Pass' 'Gateway, DNS and internet all reachable'
}

function Get-OverallStatus {
    param([AllowEmptyCollection()] [object[]] $Results = @())
    $statuses = @($Results | ForEach-Object { $_.Status })
    if ($statuses -contains 'Fail') { return 'Fail' }
    if ($statuses -contains 'Warn' -or $statuses -contains 'Unknown') { return 'Needs attention' }
    'Ready'
}

function ConvertTo-HtmlSafe {
    param([AllowEmptyString()] [string] $Text)
    [System.Net.WebUtility]::HtmlEncode($Text)
}

# ---------------------------------------------------------------------------
# Collection (reads the real machine; every reading fails soft)
# ---------------------------------------------------------------------------

function Get-InstalledSoftware {
    $keys = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $names = foreach ($key in $keys) {
        Get-ItemProperty -Path $key -ErrorAction SilentlyContinue |
            Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName } |
            ForEach-Object { $_.DisplayName }
    }
    # Store (MSIX) apps such as the new Teams are not in the registry list.
    $appx = Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }
    @($names) + @($appx) | Sort-Object -Unique
}

function Get-LastPatchDate {
    $dates = Get-HotFix -ErrorAction SilentlyContinue |
        Where-Object { $_.InstalledOn } |
        ForEach-Object { [datetime]$_.InstalledOn }
    if ($dates) { return ($dates | Sort-Object -Descending | Select-Object -First 1) }
    $null
}

function Test-RebootPending {
    $paths = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )
    foreach ($p in $paths) { if (Test-Path $p) { return $true } }
    $false
}

function Get-DeviceInventory {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'"
    [pscustomobject]@{
        CheckedAt    = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        ComputerName = $env:COMPUTERNAME
        Manufacturer = $cs.Manufacturer
        Model        = $cs.Model
        SerialNumber = $bios.SerialNumber
        CPU          = ($cpu.Name -replace '\s+', ' ').Trim()
        RamGB        = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
        DiskGB       = [math]::Round($disk.Size / 1GB, 1)
        OS           = $os.Caption
        OSBuild      = $os.BuildNumber
        LastBoot     = $os.LastBootUpTime
    }
}

function Invoke-ReadinessChecks {
    param(
        [Parameter(Mandatory)] [object[]] $RequiredSoftware,
        [switch] $SkipNetwork
    )
    $results = New-Object System.Collections.Generic.List[object]
    $os = Get-CimInstance Win32_OperatingSystem

    # Hardware
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'"
    $results.Add((Test-DiskSpace -Drive $env:SystemDrive -FreeGB ($disk.FreeSpace / 1GB) -TotalGB ($disk.Size / 1GB)))
    $ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
    if ($ramGB -ge 8) { $results.Add((New-CheckResult 'Hardware' 'Memory' 'Pass' "$ramGB GB installed")) }
    else { $results.Add((New-CheckResult 'Hardware' 'Memory' 'Warn' "$ramGB GB installed" 'Under 8 GB: request a memory upgrade for Microsoft 365 and video calls.')) }

    # System
    $results.Add((Test-Uptime -LastBoot $os.LastBootUpTime -RebootPending (Test-RebootPending)))

    # Security
    $results.Add((Test-PatchAge -LastPatchDate (Get-LastPatchDate)))
    $defender = $null
    try { $defender = Get-MpComputerStatus -ErrorAction Stop } catch { }
    $results.Add((Test-Antivirus -Status $defender))
    $profiles = @()
    try { $profiles = @(Get-NetFirewallProfile -ErrorAction Stop | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Enabled = [bool]$_.Enabled } }) } catch { }
    $results.Add((Test-Firewall -Profiles $profiles))
    $volume = $null
    try { $volume = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop } catch { }
    $results.Add((Test-DiskEncryption -Volume $volume))

    # Network
    if (-not $SkipNetwork) {
        $gateway = [bool](Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway })
        $dns = $false
        try { $dns = [bool](Resolve-DnsName -Name 'www.microsoft.com' -ErrorAction Stop -QuickTimeout) } catch { }
        $web = $false
        try { $web = (Invoke-WebRequest -Uri 'https://www.microsoft.com' -Method Head -UseBasicParsing -TimeoutSec 10).StatusCode -lt 400 } catch { }
        $results.Add((Test-Network -HasGateway $gateway -DnsWorks $dns -InternetWorks $web))
        $vpn = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceDescription -match 'VPN|TAP|WireGuard|AnyConnect|GlobalProtect|Fortinet|PANGP' })
        if ($vpn.Count -gt 0) {
            $results.Add((New-CheckResult 'Network' 'VPN adapter' 'Pass' ("Found: " + (($vpn | ForEach-Object { "$($_.InterfaceDescription) ($($_.Status))" }) -join ', '))))
        } else {
            $results.Add((New-CheckResult 'Network' 'VPN adapter' 'Warn' 'No VPN adapter found' 'Install and sign in to the company VPN client before working remotely.'))
        }
    }

    # Software
    foreach ($r in (Test-RequiredSoftware -Installed (Get-InstalledSoftware) -Required $RequiredSoftware)) { $results.Add($r) }
    $results
}

# ---------------------------------------------------------------------------
# Reports
# ---------------------------------------------------------------------------

function New-HtmlReport {
    param(
        [Parameter(Mandatory)] $Inventory,
        [Parameter(Mandatory)] [object[]] $Results
    )
    $overall = Get-OverallStatus -Results $Results
    $colors = @{ Pass = '#1a7f37'; Warn = '#9a6700'; Fail = '#cf222e'; Unknown = '#57606a' }
    $rows = foreach ($r in $Results) {
        '<tr><td>{0}</td><td>{1}</td><td style="color:{2};font-weight:600">{3}</td><td>{4}</td><td>{5}</td></tr>' -f `
            (ConvertTo-HtmlSafe $r.Category), (ConvertTo-HtmlSafe $r.Check), $colors[$r.Status], $r.Status,
            (ConvertTo-HtmlSafe $r.Detail), (ConvertTo-HtmlSafe $r.Fix)
    }
    $inv = foreach ($p in $Inventory.PSObject.Properties) {
        '<tr><th>{0}</th><td>{1}</td></tr>' -f (ConvertTo-HtmlSafe $p.Name), (ConvertTo-HtmlSafe "$($p.Value)")
    }
    @"
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Workstation readiness: $(ConvertTo-HtmlSafe $Inventory.ComputerName)</title>
<style>body{font-family:Segoe UI,Arial,sans-serif;margin:2rem;color:#1f2328}table{border-collapse:collapse;margin:1rem 0;width:100%}
th,td{border:1px solid #d0d7de;padding:6px 10px;text-align:left;vertical-align:top}th{background:#f6f8fa}</style></head>
<body><h1>Workstation readiness report</h1>
<p><strong>Overall: $overall</strong> &middot; $(@($Results | Where-Object Status -eq 'Pass').Count) passed, $(@($Results | Where-Object Status -eq 'Warn').Count) warnings, $(@($Results | Where-Object Status -eq 'Fail').Count) failed, $(@($Results | Where-Object Status -eq 'Unknown').Count) unknown</p>
<h2>Checks</h2><table><tr><th>Area</th><th>Check</th><th>Status</th><th>Detail</th><th>How to fix</th></tr>
$($rows -join "`n")
</table><h2>Device inventory</h2><table>
$($inv -join "`n")
</table></body></html>
"@
}

function Update-InventoryFile {
    <#
        Adds a device to the inventory CSV, replacing any earlier row for the same device
        (matched by serial number, or by computer name when there is no serial), so the
        file holds one current row per laptop.
    #>
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] $Record
    )
    $rows = @()
    if (Test-Path $Path) { $rows = @(Import-Csv -Path $Path) }
    $key = if ("$($Record.SerialNumber)".Trim()) { 'SerialNumber' } else { 'ComputerName' }
    $rows = @($rows | Where-Object { "$($_.$key)" -ne "$($Record.$key)" })
    $rows += $Record
    $rows | Sort-Object ComputerName | Export-Csv -Path $Path -NoTypeInformation -Encoding UTF8
    $rows.Count
}

Export-ModuleMember -Function Update-InventoryFile, New-CheckResult, Test-DiskSpace, Test-PatchAge, Test-Uptime, Test-RequiredSoftware,
    Test-Antivirus, Test-Firewall, Test-DiskEncryption, Test-Network, Get-OverallStatus, ConvertTo-HtmlSafe,
    Get-InstalledSoftware, Get-LastPatchDate, Test-RebootPending, Get-DeviceInventory, Invoke-ReadinessChecks, New-HtmlReport
