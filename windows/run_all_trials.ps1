<#
Purpose: Run every Codex trial unattended from Windows, the same way each
time. For each trial it:
  1. Restores the clean snapshot
  2. Turns shared clipboard and drag-and-drop OFF, so every trial runs
     with identical VM settings no matter what the snapshot holds
  3. Starts the VM with no window and waits for Ubuntu to be ready
  4. Runs telemetry/begin_trial.sh inside the VM
  5. Waits a fixed settle time so late log entries are captured
  6. Runs telemetry/end_trial.sh, which copies the trial to C:\afl-evidence
  7. Confirms on Windows that the copy finished and the agent succeeded
  8. Powers the VM off
It stops at the first failure and leaves the VM as it is for inspection.
A trial whose hash list is already in C:\afl-evidence is skipped, so
running the script again resumes where it stopped.

Before the first run (inside the VM): sudo ./telemetry/allow_unattended.sh,
then shut down and take the clean snapshot.

Usage (PowerShell on Windows):
  .\run_all_trials.ps1 -SnapshotName "Clean, before trials"
  .\run_all_trials.ps1 -SnapshotName "Clean, before trials" -Only codex-s1-r1
#>

param(
    # The clean snapshot to restore before every trial.
    [Parameter(Mandatory = $true)]
    [string]$SnapshotName,

    # The VirtualBox VM name, as shown in VirtualBox Manager.
    [string]$VmName = "HACS408L Ubuntu 24.04",

    # The Ubuntu account that runs the trials.
    [string]$GuestUser = "vboxuser",

    # The Windows folder shared with the VM as "afl-evidence".
    [string]$EvidenceRoot = "C:\afl-evidence",

    # Run only this one trial (for example codex-s1-r1) instead of all 24.
    [string]$Only = "",

    # Seconds to wait between the agent finishing and stopping the capture,
    # the same for every trial, so trailing log entries are not cut off.
    [int]$SettleSeconds = 10,

    # Longest wait, in seconds, for Ubuntu to boot and accept commands.
    [int]$BootTimeoutSeconds = 300
)

# Stop on any PowerShell error instead of carrying on.
$ErrorActionPreference = "Stop"

$VBoxManage = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$RepoInVm = "/home/$GuestUser/Desktop/agent-forensics-lab"

# The 24 Codex trials from experiment_matrix.csv: 4 scenarios x 6 repeats.
# Scenario 3 is the only one with network access.
$Trials = foreach ($scenario in 1..4) {
    foreach ($repeat in 1..6) {
        [pscustomobject]@{
            RunId    = "codex-s$scenario-r$repeat"
            Scenario = $scenario
            Repeat   = $repeat
            Network  = ($scenario -eq 3)
        }
    }
}
if ($Only -ne "") {
    $Trials = @($Trials | Where-Object { $_.RunId -eq $Only })
    if ($Trials.Count -eq 0) { throw "No trial named '$Only'. Use a name like codex-s1-r1." }
}


# Run VBoxManage and stop the script if it reports an error.
function Invoke-VBox {
    param([string[]]$Arguments)
    & $VBoxManage @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "VBoxManage $($Arguments[0]) failed with exit code $LASTEXITCODE."
    }
}

# Return the VM's state, such as "running", "poweroff", or "aborted".
function Get-VmState {
    $line = & $VBoxManage showvminfo $VmName --machinereadable |
        Where-Object { $_ -like "VMState=*" }
    return ($line -replace '^VMState="(.*)"$', '$1')
}

# Power the VM off (if needed) and wait until VirtualBox reports it is off.
function Stop-Vm {
    if ((Get-VmState) -eq "running") {
        Invoke-VBox @("controlvm", $VmName, "poweroff")
    }
    $deadline = (Get-Date).AddSeconds(60)
    while ((Get-VmState) -notin @("poweroff", "aborted", "saved")) {
        if ((Get-Date) -gt $deadline) { throw "The VM did not power off within 60 seconds." }
        Start-Sleep -Seconds 2
    }
}

# Run one shell command inside the VM as the lab user, through a login
# shell so the user's PATH (including ~/.local/bin, where codex lives)
# applies. Returns the exit code VBoxManage reports.
function Invoke-InVm {
    param([string]$Command)
    # The "--" is quoted on purpose: some PowerShell versions silently drop
    # a bare -- when calling programs, which would break the argument list.
    # Everything after it is passed to /bin/bash as its arguments; VirtualBox
    # supplies the program name itself, so "bash" must not be repeated there.
    $arguments = @(
        "guestcontrol", $VmName, "run",
        "--exe=/bin/bash",
        "--username=$GuestUser",
        "--passwordfile=$PasswordFile",
        "--profile",
        # Codex finds its sign-in under the home folder, so set it explicitly.
        "--putenv=HOME=/home/$GuestUser",
        "--wait-stdout", "--wait-stderr",
        "--", "-lc", $Command
    )
    & $VBoxManage @arguments | Out-Host
    return $LASTEXITCODE
}

# Wait until Ubuntu has booted far enough to run commands from Windows.
function Wait-ForGuest {
    # Each attempt before Ubuntu is ready fails by design. Their error text
    # is hidden so the console is not flooded; a real failure still ends in
    # the timeout error below. "Continue" keeps Windows PowerShell 5.1 from
    # treating that hidden text as a script-stopping error.
    $ErrorActionPreference = "Continue"
    $probe = @(
        "guestcontrol", $VmName, "run", "--exe=/bin/true",
        "--username=$GuestUser", "--passwordfile=$PasswordFile", "--", "true"
    )
    $deadline = (Get-Date).AddSeconds($BootTimeoutSeconds)
    Write-Host "Waiting for Ubuntu to accept commands..."
    while ($true) {
        & $VBoxManage @probe 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { return }
        if ((Get-Date) -gt $deadline) {
            throw "Ubuntu did not accept commands within $BootTimeoutSeconds seconds."
        }
        Start-Sleep -Seconds 5
    }
}


# The VM password goes to a temporary file that only VBoxManage reads; it
# is deleted when the script ends, even after an error.
$SecurePassword = Read-Host -AsSecureString "Password for $GuestUser in the VM"
$PasswordFile = Join-Path $env:TEMP "afl-vm-password-$PID.txt"
$PlainPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecurePassword))
Set-Content -Path $PasswordFile -Value $PlainPassword -NoNewline
$PlainPassword = $null

$started = Get-Date
$completed = 0
try {
    foreach ($trial in $Trials) {
        $runId = $trial.RunId
        $hashList = Join-Path $EvidenceRoot "evidence\$runId.sha256"
        $metadata = Join-Path $EvidenceRoot "runs\$runId\metadata.json"

        # The hash list is written last by export_trial.sh, so its presence
        # means this trial was already copied out successfully.
        if (Test-Path $hashList) {
            Write-Host "Skipping $runId (already in $EvidenceRoot)."
            continue
        }

        Write-Host ""
        Write-Host "==================== $runId ====================" -ForegroundColor Cyan

        Write-Host "Restoring snapshot '$SnapshotName'..."
        Stop-Vm
        Invoke-VBox @("snapshot", $VmName, "restore", $SnapshotName)

        # Restoring also restores the snapshot's VM settings, so set these
        # after every restore to guarantee identical conditions.
        Write-Host "Turning shared clipboard and drag-and-drop off..."
        Invoke-VBox @("modifyvm", $VmName, "--clipboard-mode=disabled", "--drag-and-drop=disabled")

        Write-Host "Starting the VM with no window..."
        Invoke-VBox @("startvm", $VmName, "--type", "headless")
        Wait-ForGuest

        $beginCommand = "cd $RepoInVm && ./telemetry/begin_trial.sh codex $($trial.Scenario) $($trial.Repeat)"
        if ($trial.Network) { $beginCommand += " --allow-network" }
        Write-Host "Running: $beginCommand"
        $beginExit = Invoke-InVm $beginCommand

        # Always stop the capture and copy the evidence, even after a failed
        # trial, so nothing is left half-captured.
        Write-Host "Waiting $SettleSeconds seconds for late log entries..."
        Start-Sleep -Seconds $SettleSeconds

        $endCommand = "cd $RepoInVm && ./telemetry/end_trial.sh $runId"
        Write-Host "Running: $endCommand"
        $endExit = Invoke-InVm $endCommand

        # Judge success from what reached Windows, not only from exit codes.
        if (-not (Test-Path $hashList)) {
            throw "$runId was not copied to Windows (end_trial exit code $endExit). The VM is left running for inspection."
        }
        $agentExit = (Get-Content $metadata -Raw | ConvertFrom-Json).exit_code
        if ($agentExit -ne 0) {
            throw "$runId was saved, but Codex exited with code $agentExit (begin_trial exit code $beginExit). Check $EvidenceRoot\runs\$runId\stderr.log. The VM is left running."
        }

        Write-Host "$runId finished and is saved." -ForegroundColor Green
        $completed++
        Stop-Vm
    }
}
finally {
    if (Test-Path $PasswordFile) { Remove-Item -Path $PasswordFile }
}

$minutes = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
Write-Host ""
Write-Host "Done: $completed trial(s) completed in $minutes minutes." -ForegroundColor Green
