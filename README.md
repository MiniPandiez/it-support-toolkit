# IT Support Toolkit: Workstation Readiness Check

A PowerShell tool for IT support teams. It checks whether a Windows laptop is ready for a new employee, or diagnoses a user's machine, in under a minute. Every problem it finds comes with a suggested fix, and every run writes a report to attach to the ticket and updates an equipment inventory.

It is **read-only**: it never changes the machine.

## What it checks

| Area | Check | Example finding and fix |
| --- | --- | --- |
| Hardware | Free disk space, memory | "6% free" → run Disk Cleanup, move files to OneDrive |
| System | Uptime and pending restarts | "Restart pending to finish updates" → save work and restart |
| Security | Windows updates, Microsoft Defender, firewall, BitLocker | "Firewall off for: Public" → turn it back on |
| Network | Gateway, DNS and internet, in that order; VPN adapter | "Connected, but names do not resolve (DNS)" → `ipconfig /flushdns` |
| Software | Required programs from a config file | "VPN client not installed" → install from the software portal |

Results are **Pass**, **Warn**, **Fail** or **Unknown**. Unknown means a reading wasn't possible, and the report says why. For example, BitLocker status needs administrator rights.

## Usage

```powershell
.\Invoke-WorkstationCheck.ps1                  # full check
.\Invoke-WorkstationCheck.ps1 -SkipNetwork     # offline
.\Invoke-WorkstationCheck.ps1 -FailOnIssues    # exit code 1 if anything fails, for automation
```

Each run writes three files to `reports\`:

- **An HTML report** for the ticket: overall status, every check with its fix, and device details
- **A JSON file** with the same data, for other tools
- **`inventory.csv`**: one row per laptop (model, serial number, CPU, memory, disk, OS), updated in place, so re-checking a laptop replaces its row instead of adding a duplicate

Edit `config\required-software.json` to change the required programs. Each entry is a name and a pattern to match.

## Example run

On my own laptop:

```text
[Pass   ] Hardware  Disk space (C:)                  330.8 GB free of 952.6 GB (34.7%)
[Pass   ] Hardware  Memory                           15.5 GB installed
[Warn   ] System    Restart status                   Up 13 days; a restart is pending to finish updates
          Fix: Save work and restart the computer.
[Pass   ] Security  Windows updates                  Last update installed 2 days ago (2026-12-09)
[Pass   ] Security  Antivirus (Microsoft Defender)   Real-time protection on; definitions 0 day(s) old
[Pass   ] Security  Firewall                         On for all profiles: Domain, Private, Public
[Unknown] Security  Disk encryption (BitLocker)      Needs administrator rights to read. Re-run as administrator.
[Pass   ] Network   Connectivity                     Gateway, DNS and internet all reachable
[Pass   ] Network   VPN adapter                      Found: TAP-Windows Adapter V9 (Disconnected)
[Pass   ] Software  Microsoft Teams                  Installed: MSTeams
[Fail   ] Software  VPN client                       Not installed
          Fix: Install VPN client from the company software portal, or open a ticket.
```

The last two network and software lines disagree: a VPN *network adapter* exists, but no supported VPN *client* is installed. That usually means an adapter left behind by an old or unsupported VPN program, which is worth checking before installing the company client.

## Documentation

[`docs/onboarding-runbook.md`](docs/onboarding-runbook.md) covers onboarding, offboarding and first-level triage step by step, including where this check fits.

## Design

- **Checks are separated from data collection.** Each `Test-*` function takes plain values and returns a result, so every rule is unit tested without depending on the machine it runs on.
- **Readings fail soft.** If a reading needs admin rights or a feature is missing, that check reports Unknown with the reason, and the rest still run.
- **No false passes.** An early version counted the Outlook "Teams Meeting Add-in" as Microsoft Teams. The software patterns now require exact program names, and tests cover look-alikes.
- **Safe reports.** Text from the machine is HTML-escaped before it goes into the report.

## Tests

```powershell
.\tests\Run-Tests.ps1                # 55 unit tests
.\tests\Run-Tests.ps1 -Integration   # also runs the real check on this machine
```

The tests have no dependencies. CI runs them on Windows in both Windows PowerShell 5.1 and PowerShell 7, including the integration run.

## License

MIT
