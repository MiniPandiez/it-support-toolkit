# Laptop onboarding and offboarding runbook

A step-by-step guide for preparing a laptop for a new employee, and for recovering it when they leave. The readiness check (`Invoke-WorkstationCheck.ps1`) is run at the points marked **Check**.

## Onboarding: before the employee's first day

1. **Record the device.** Unbox the laptop, note the serial number, and assign an asset tag.
2. **Update Windows.** Sign in with the setup account, open Settings > Windows Update, install everything, and restart until no updates remain.
3. **Install required software** from the company software portal: Microsoft 365 apps, Microsoft Teams, the VPN client, and any team-specific tools.
4. **Create and link accounts.** Create the user's Microsoft 365 account, assign licences, and add them to their team's groups and shared mailboxes.
5. **Turn on protections.** Confirm BitLocker is on and the recovery key is stored. Confirm Microsoft Defender and the firewall are on.
6. **Check.** Run `Invoke-WorkstationCheck.ps1` *as administrator*, so the BitLocker check runs. Resolve every **Fail**, review every **Warn**, and attach the HTML report to the onboarding ticket in Jira.
7. **Set up peripherals:** dock, monitors, keyboard, mouse and headset. Test the camera and microphone in a Teams call.
8. **Update the inventory.** The check writes the device to `inventory.csv`. Add the employee's name and asset tag in the asset system.

## Onboarding: on the first day

1. Have the employee sign in, set up multi-factor authentication, and change any temporary password. Never ask for or write down their password.
2. Show them how to connect to the VPN and how to open a support ticket.
3. Close the onboarding ticket with a short note on anything unusual.

## Offboarding

1. **Disable access first,** on the last day at the agreed time: block sign-in, reset the password, and sign the user out of all sessions.
2. **Recover equipment:** laptop, charger, dock, peripherals and badge. Match them against the inventory.
3. **Keep the data** the manager needs: convert the mailbox to a shared mailbox if required, and transfer OneDrive files.
4. **Remove licences** so they can be reused, and remove the user from groups.
5. **Wipe and reset the laptop,** then **Check** it again before it goes back into stock.
6. Update the inventory, and close the offboarding ticket.

## Triage: when a user reports a problem

Run the check first. It answers the most common first-level questions in under a minute:

| User says | Look at |
| --- | --- |
| "My laptop is slow" | Restart status, disk space, memory |
| "I can't connect" | Connectivity (it reports the first broken link: gateway, then DNS, then internet), VPN adapter |
| "An app is missing" | Software checks |
| "I got a security warning" | Antivirus, firewall, Windows updates |

Every problem in the report comes with a suggested fix. Escalate anything the fix doesn't resolve, with the report attached to the ticket.
