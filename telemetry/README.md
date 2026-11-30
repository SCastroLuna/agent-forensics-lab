# Ubuntu telemetry

These files are for a disposable Ubuntu VM.

## Install base collectors

```bash
sudo ./install_ubuntu.sh
```

## Install Sysmon for Linux

Install the current release from Microsoft's official `Sysinternals/SysmonForLinux` repository. Then load this project's configuration:

```bash
sudo sysmon -accepteula -i telemetry/sysmon-config.xml
```

If Sysmon is already installed:

```bash
sudo sysmon -c telemetry/sysmon-config.xml
```

Verify that events arrive in `/var/log/syslog` or the journal before beginning data collection. Record the Sysmon version and kernel version for every experiment block.

## Capture lifecycle

```bash
sudo ./telemetry/start_capture.sh codex-s2-r1 eth0
# run the agent trial
sudo ./telemetry/stop_capture.sh codex-s2-r1
```

The scripts write to `evidence/<run-id>/`. For stronger evidence integrity, configure `rsyslog` or another forwarder to send audit and Sysmon events to a collection VM that the agent cannot access.

`audit.rules` watches `/opt/agent-forensics/workspace` and the standard agent configuration paths. Change the workspace path in a copied rules file if your VM uses a different location.

