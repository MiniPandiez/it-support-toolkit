#Requires -Version 5.1
<#
.SYNOPSIS
    Checks whether a Windows laptop is ready for a new employee, or diagnoses a user's machine.

.DESCRIPTION
    Runs hardware, security, network and software checks, prints a colour-coded summary with a
    fix for every problem, writes an HTML report for the ticket, and records the device in an
    inventory CSV. Read-only: it changes nothing on the machine.

    Run as administrator to include the BitLocker check; everything else works as a normal user.

.EXAMPLE
    .\Invoke-WorkstationCheck.ps1
    .\Invoke-WorkstationCheck.ps1 -SkipNetwork -OutputDirectory C:\Temp\reports
    .\Invoke-WorkstationCheck.ps1 -FailOnIssues    # exit code 1 if any check fails, for automation
#>
[CmdletBinding()]
param(
    [string] $ConfigPath,
    [string] $OutputDirectory,
    [switch] $SkipNetwork,
    [switch] $FailOnIssues
)

$ErrorActionPreference = 'Stop'
# Defaults are set here, not in param(): Windows PowerShell 5.1 can leave $PSScriptRoot empty there.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ConfigPath) { $ConfigPath = Join-Path $here 'config\required-software.json' }
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $here 'reports' }
Import-Module (Join-Path $here 'ItToolkit.psm1') -Force

if (-not (Test-Path $ConfigPath)) { throw "Config file not found: $ConfigPath" }
# ForEach-Object unrolls the list: Windows PowerShell 5.1 returns a JSON array as one object.
$required = @(Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json | ForEach-Object { $_ })
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

Write-Host "Checking $env:COMPUTERNAME ..." -ForegroundColor Cyan
$inventory = Get-DeviceInventory
$results = @(Invoke-ReadinessChecks -RequiredSoftware $required -SkipNetwork:$SkipNetwork)

$colors = @{ Pass = 'Green'; Warn = 'Yellow'; Fail = 'Red'; Unknown = 'Gray' }
foreach ($r in $results) {
    Write-Host ('[{0,-7}] ' -f $r.Status) -ForegroundColor $colors[$r.Status] -NoNewline
    Write-Host ('{0,-9} {1,-32} {2}' -f $r.Category, $r.Check, $r.Detail)
    if ($r.Fix -and $r.Status -ne 'Pass') { Write-Host ("          Fix: " + $r.Fix) -ForegroundColor DarkGray }
}

$overall = Get-OverallStatus -Results $results
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$htmlPath = Join-Path $OutputDirectory "$($env:COMPUTERNAME)-$stamp.html"
$jsonPath = Join-Path $OutputDirectory "$($env:COMPUTERNAME)-$stamp.json"
$inventoryPath = Join-Path $OutputDirectory 'inventory.csv'

New-HtmlReport -Inventory $inventory -Results $results | Set-Content -Path $htmlPath -Encoding UTF8
[pscustomobject]@{ Overall = $overall; Inventory = $inventory; Checks = $results } |
    ConvertTo-Json -Depth 4 | Set-Content -Path $jsonPath -Encoding UTF8
$deviceCount = Update-InventoryFile -Path $inventoryPath -Record $inventory

Write-Host ''
Write-Host "Overall: $overall" -ForegroundColor $(if ($overall -eq 'Ready') { 'Green' } elseif ($overall -eq 'Fail') { 'Red' } else { 'Yellow' })
Write-Host "Report:    $htmlPath"
Write-Host "Inventory: $inventoryPath ($deviceCount device(s))"

if ($FailOnIssues -and $overall -eq 'Fail') { exit 1 }
