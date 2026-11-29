# Xserver.IoT.Docker / AVReporter – Watchdog Installation Guide

**Platform:** Ubuntu Linux / WSL Ubuntu, AMD64 and ARM64

## 1. Purpose and selection of watchdogs

Two independent Bash scripts provide complementary supervision of Docker-based IntelliSense installations. They run on the Linux host, not inside a container.

| Script | Purpose | Recommended use |
| --- | --- | --- |
| `docker-watchdog.sh` | Starts stopped configured containers and restarts running containers reported as `unhealthy` by Docker. | General Docker supervision, including Xserver.IoT.Docker and AVReporter. |
| `xserveriot-watchdog.sh` | Checks the CORE, COM and DATA services through `xserveriotctl` and restarts `xserveriotdocker-prod` if a status request fails or a `LifeCycleCounter` stops changing. | Xserver.IoT.Docker installations requiring application-level supervision. |

For an Xserver.IoT.Docker installation, using both scripts is recommended, subject to the update restrictions below. For an AVReporter-only installation, use only the general Docker watchdog. The general watchdog cannot detect an application freeze inside a running container unless a Docker `HEALTHCHECK` is configured; it does not execute SQL queries. The application watchdog detects service-counter failures, not every possible application or process-control fault.

Neither script removes containers or volumes. Restarting a container nevertheless interrupts its services and can affect connected equipment. For BESS and other critical installations, validate the restart behaviour and independent safety mechanisms before deployment.

## 2. IMPORTANT – Firmware updates and maintenance

> [!WARNING]
> **Do not use these watchdogs with automatic container updates enabled.** An updater may intentionally stop, remove or recreate containers during an update. A watchdog may interpret this as a failure and start or restart a container while the update is in progress, potentially interrupting the update or causing an inconsistent installation.
>
> **Manual updates are recommended.** Manual update mode (`UpdateMode=manual`) is the default in the Xserver.IoT.Docker installation script. Before starting any manual update, firmware environment change, container replacement or maintenance operation, disable BOTH watchdog schedules and wait for any already scheduled or running watchdog invocation to finish. Re-enable them only after the operation is complete and the services have been verified.

The shared watchdog lock prevents the two watchdog scripts from running simultaneously; it does **not** coordinate with the firmware updater, Watchtower or other external tools. Verify that all independent automatic update mechanisms affecting monitored containers are disabled. See [section 10](#10-manual-updates-and-maintenance-procedure) for the exact procedure.

## 3. Prerequisites

- A working Xserver.IoT.Docker and/or AVReporter installation on Ubuntu or WSL Ubuntu.
- A user with `sudo` access and a working Docker Engine on the host.
- Docker CLI at `/usr/bin/docker`, Bash, `flock`, `timeout`, `cron`, `logrotate`, and `jq` (for the application watchdog).
- For the application watchdog: the Linux distribution of `xserveriotctl` matching the host CPU architecture, including all accompanying files.
- For WSL, the distribution, Docker Engine and cron must remain running. A Windows shutdown or stopped WSL instance stops supervision. Systemd must be enabled for the systemctl-based instructions below; otherwise arrange equivalent service startup and logrotate scheduling before deployment.

Run these commands in the **Ubuntu host terminal**, not inside a Docker container:

```bash
sudo apt update
sudo apt install -y cron jq logrotate util-linux coreutils
command -v docker
command -v flock
command -v timeout
command -v jq
sudo docker info
sudo docker ps -a
```

The Docker path must be `/usr/bin/docker` for the supplied scripts. If Docker is unavailable, resolve that issue before proceeding.

On a systemd-enabled Ubuntu host:

```bash
sudo systemctl enable --now cron
systemctl status cron --no-pager
```

The service should report `active (running)`.

## 4. Download the installation files

Download the scripts you intend to use from the following links:

- [docker-watchdog.sh](./docker-watchdog.sh)
- [xserveriot-watchdog.sh](./xserveriot-watchdog.sh)
- [xserveriotctl Linux AMD64 package](https://1drv.ms/u/c/506260ab1001870b/IQACyRDbjk_nRYhpbdY1r3C9AX70Asbj-4tGRC19z0gdgFs?e=xhwdVz)
- [xserveriotctl Linux ARM64 package](https://1drv.ms/u/c/506260ab1001870b/IQC78-PqEqA9R4cgpF3A3O1IAY9V78ZDTUFV8xFc-qS8Htc?e=fdvmH4)

Determine the architecture of the Ubuntu host:

```bash
uname -m
```

| Output | CLI package |
| --- | --- |
| `x86_64` | Linux AMD64 / x64 |
| `aarch64` | Linux ARM64 |

Download the entire CLI package, not just its executable. Extract it using the appropriate archive tool for the supplied package format. The extracted directory must contain the executable `xserveriotctl` and all its accompanying DLLs, configuration/runtime files and subdirectories.

### 4.1 Native Ubuntu (including remote SSH installations)

Download using a browser or transfer the downloaded files to the Ubuntu user's home directory using SFTP/SCP. For example, from a Windows PowerShell terminal, replacing the username and address with your own:

```powershell
scp "$HOME/Downloads/docker-watchdog.sh" administrator@192.168.1.100:~/
scp "$HOME/Downloads/xserveriot-watchdog.sh" administrator@192.168.1.100:~/

Expand-Archive -Path "$HOME/Downloads/XserverIoTctl_1.0.30_linux-x64.zip" -DestinationPath "$HOME/Downloads/xserveriotctl"
or
Expand-Archive -Path "$HOME/Downloads/XserverIoTctl_1.0.30_linux-arm64.zip" -DestinationPath "$HOME/Downloads/xserveriotctl"

scp -r "$HOME/Downloads/xserveriotctl" administrator@192.168.1.100:~/
```

The last example assumes the CLI has already been extracted into a directory named `xserveriotctl` on Windows. Transfer only the files required for your chosen watchdogs.

Alternatively, you can use WinSCP to transfer both watchdog scripts and the entire xserveriotctl directory from your Windows computer to the /home/administrator/ directory on the target Ubuntu host instead of using the SCP commands above.

### 4.2 WSL Ubuntu

If you are using Windows Subsystem for Linux (WSL), you can access the downloaded files directly from the Windows file system, extract the xserveriotctl ZIP archive, and transfer all required files to the target Ubuntu host using SCP.

First, install the unzip utility if it is not already installed:

```
sudo apt install -y unzip
```

If the files were downloaded on Windows, copy them from the Windows Downloads directory. Replace `WINDOWS_USER` with the actual Windows account folder name:

Run the following commands from the WSL terminal:

```bash
cp /mnt/c/Users/WINDOWS_USER/Downloads/docker-watchdog.sh ~/
cp /mnt/c/Users/WINDOWS_USER/Downloads/xserveriot-watchdog.sh ~/
unzip "/mnt/c/Users/WINDOWS_USER/Downloads/XserverIoTctl_1.0.30_linux-x64.zip" -d "$HOME/xserveriotctl"
```

Verify the downloaded files:

```bash
ls -l ~/docker-watchdog.sh ~/xserveriot-watchdog.sh
ls -la ~/xserveriotctl/
```

For the general watchdog alone, the second script and CLI are not required.

## 5. Install the watchdog scripts

Install the selected scripts into `/usr/local/bin` with root ownership and executable permissions:

```bash
sudo install -o root -g root -m 755 ~/docker-watchdog.sh /usr/local/bin/docker-watchdog.sh
sudo install -o root -g root -m 755 ~/xserveriot-watchdog.sh /usr/local/bin/xserveriot-watchdog.sh
```

Omit the command for any script you do not intend to use. If a script was saved with Windows CRLF line endings, convert it before use:

```bash
sudo sed -i 's/\r$//' /usr/local/bin/docker-watchdog.sh
sudo sed -i 's/\r$//' /usr/local/bin/xserveriot-watchdog.sh
```

Check Bash syntax for each installed script:

```bash
sudo bash -n /usr/local/bin/docker-watchdog.sh
sudo bash -n /usr/local/bin/xserveriot-watchdog.sh
```

No output indicates successful syntax validation. Do not enable cron yet.

### 5.1 Configure the general Docker watchdog

List the actual container names:

```bash
sudo docker ps -a --format '{{.Names}}'
```

Edit the script:

```bash
sudo nano /usr/local/bin/docker-watchdog.sh
```

Locate the `CONTAINERS` array. The supplied default is:

```bash
CONTAINERS=(
  "xserveriotdocker-prod"
  "xserveriotdocker-update"
  "xserveriotdocker-update-watchtower"
  "avreporter-sql"
  "avreporter-watchover"
)
```

Keep only the containers that should run continuously on this installation. For Xserver.IoT.Docker alone, keep the first three; for AVReporter alone, keep the relevant AVReporter containers. Add other continuously running containers only after verifying their exact names and restart requirements. Never add `avreporter-sql-init` or other one-time initialization jobs. Missing containers are logged and skipped, so removing irrelevant names also avoids repeated warnings.

In nano, press Ctrl+O, Enter, then Ctrl+X to save and exit. Repeat the syntax check after editing.

### 5.2 Shared locking

Both supplied scripts must use the same lock file:

```text
/run/lock/docker-watchdog.lock
```

Verify:

```bash
grep -n 'docker-watchdog.lock' /usr/local/bin/docker-watchdog.sh /usr/local/bin/xserveriot-watchdog.sh
```

When both are installed, each must reference this path. If another invocation holds the lock, a watchdog skips its current run rather than running concurrently. Do not delete the lock file while either script is active.

### 5.3 Application watchdog working directory

The xserveriotctl application uses a relative configuration file path. To ensure consistent operation, the application watchdog must always run from the `/root` working directory.

The supplied xserveriot-watchdog.sh script includes the following initialization:

```bash
set -uo pipefail
umask 077

# Ensure a consistent working directory for xserveriotctl
cd /root || exit 1
```

This ensures that the same CLI configuration is used regardless of whether the watchdog is started manually or automatically by cron.

Verify that the installed script contains the required working directory configuration:

```bash
sudo grep -n 'cd /root' /usr/local/bin/xserveriot-watchdog.sh
```

Expected output:

```text
cd /root || exit 1
```

A line number will also be displayed.

This configuration is already included in the current version of the application watchdog script and does not require manual modification for a new installation.

## 6. Install and configure xserveriotctl

Skip this section if only the general Docker watchdog is required.

### 6.1 Install the complete Linux package

The following commands assume the extracted package is in `~/xserveriotctl/` and the executable is directly inside that directory. If the archive has an additional nested directory, use the actual extracted directory instead.

```bash
sudo mkdir -p /opt/xserveriotctl
sudo cp -a ~/xserveriotctl/. /opt/xserveriotctl/
sudo chown -R root:root /opt/xserveriotctl
sudo chmod -R go-w /opt/xserveriotctl
sudo chmod 755 /opt/xserveriotctl/xserveriotctl
```

Create a symbolic link so the executable is available at the exact path expected by the watchdog:

```bash
sudo ln -s /opt/xserveriotctl/xserveriotctl /usr/local/bin/xserveriotctl
```

If the link already exists, inspect it with `ls -l /usr/local/bin/xserveriotctl` and correct it only if necessary. Do not overwrite an unrelated executable.

```bash
ls -l /usr/local/bin/xserveriotctl
readlink -f /usr/local/bin/xserveriotctl
sudo /usr/local/bin/xserveriotctl --help
```

The resolved path should be `/opt/xserveriotctl/xserveriotctl`. Keep all accompanying files in `/opt/xserveriotctl`; copying only the executable may prevent it from running. If the CLI reports a missing runtime, install the runtime specified by the CLI release documentation.

### 6.2 Create a dedicated watchdog account in IoT Explorer Edge

Connect to the target Xserver.IoT using an administrator account.

1. Open **Manage user accounts → User groups**.
2. Select **Add new** and create a group named `WatchdogGroup`.
3. Leave **Administrators** and **Control (can write quantities)** unchecked. Do not assign alarm groups unless required for another purpose.
4. Save the group using **Save**.
5. Open **Manage user accounts → Users** and select **Add new**.
6. Create a user named `watchdog`, assign it to `WatchdogGroup`, and set a strong, installation-specific password. Supply any mandatory user fields. Leave the user enabled and email alarms disabled unless required.
7. Save the user and select **Apply changes to services**.

The account is intended for read-only status queries, without administrator or control permissions. Verify access to all three status commands below. Using a dedicated account avoids dependency on the administrator password. 

### 6.3 Configure the CLI as root

The application watchdog runs from root's crontab.

The xserveriotctl application uses a relative path for its configuration file. Running the CLI with sudo alone does not guarantee that the configuration is created in root's home directory, because sudo may preserve the current working directory.

The application watchdog explicitly sets its working directory to `/root` to ensure consistent operation during both manual and scheduled execution.

The required configuration file location is:

```text
/root/XserverIoTCtl/config.json
```

First, open a root login shell:

```bash
sudo -i
```

Set the working directory and restrict permissions for newly created files:

```bash
cd /root
umask 077
```

Create the local connection profile using the dedicated watchdog account:

```bash
read -rsp 'Watchdog password: ' WATCHDOG_PASSWORD; echo
/usr/local/bin/xserveriotctl config set --profile local --local --ip 127.0.0.1 --user watchdog --pass "$WATCHDOG_PASSWORD"
unset WATCHDOG_PASSWORD
/usr/local/bin/xserveriotctl config use local
/usr/local/bin/xserveriotctl config list
```

Expected output:

```text
Profiles:
 * local
```

Protect the configuration directory and file:

```bash
chmod 700 /root/XserverIoTCtl
chmod 600 /root/XserverIoTCtl/config.json
ls -l /root/XserverIoTCtl/config.json
```

Exit the root shell:

```bash
exit
```

The password prompt prevents the literal password from being saved in shell history. However, the password is passed to the CLI as a command-line argument and may be stored in the configuration file.

Do not publish the contents of the configuration file or the output of the config show command.

Do not change root's default CLI profile to a remote device while the watchdog is enabled.

### 6.4 Verify all three services before running the watchdog

Before enabling the application watchdog, verify that xserveriotctl can successfully communicate with all three Xserver.IoT services in an environment equivalent to root's cron environment.

Run the following commands:

```bash
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/sh -c 'cd /root && /usr/local/bin/xserveriotctl core status' | jq -er '.LifeCycleCounter'
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/sh -c 'cd /root && /usr/local/bin/xserveriotctl com status' | jq -er '.LifeCycleCounter'
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/sh -c 'cd /root && /usr/local/bin/xserveriotctl data status' | jq -er '.LifeCycleCounter'
```

Each command must return a valid numeric LifeCycleCounter value.

Wait 10-15 seconds and repeat all three commands. Each counter should change.

If any command fails, do not enable the application watchdog.

Verify the following:

- The configuration file exists at `/root/XserverIoTCtl/config.json`.
- The local profile is selected as the default profile.
- The watchdog account credentials are correct.
- All three Xserver.IoT services are available.
- The watchdog account has the required permissions.

A successful CLI test from an interactive user terminal does not necessarily guarantee successful execution from cron.

An incorrectly configured CLI may cause the watchdog to restart an otherwise healthy container.


### 6.5 Configuring the Startup Grace Period (Optional)

By default, the Xserver.IoT watchdog provides a startup grace period of 180 seconds (3 minutes) after the container starts or restarts. During this period, application-level health checks are temporarily suspended to allow the Core, Com, and Data services to initialize.

For most installations, the default value is sufficient. However, systems with limited hardware resources, large device configurations, or extensive database initialization may require additional startup time.

To modify the startup grace period, open the watchdog script:

```bash
sudo nano /usr/local/bin/xserveriot-watchdog.sh
```

Locate the following configuration parameter:

```bash
GRACE=180
```

If necessary, increase the value, for example, to 300 seconds (5 minutes):

```bash
GRACE=300
```

Save the file by pressing `Ctrl+O`, followed by `Enter`, and exit the editor by pressing `Ctrl+X`.

Verify the script syntax:

```bash
sudo bash -n /usr/local/bin/xserveriot-watchdog.sh
```

The new configuration will be read during the next scheduled watchdog execution. An already recorded grace-period deadline may remain in effect until it expires. No container or host restart is required to apply the configuration change.

**Recommendation:** Keep the default value of 180 seconds unless the Xserver.IoT services require additional initialization time.

## 7. Manual commissioning tests

> [!CAUTION]
> Running either watchdog manually can start or restart containers. Perform commissioning and fault simulation on a test installation or during an approved maintenance window.

### 7.1 General watchdog

```bash
sudo /usr/local/bin/docker-watchdog.sh
sudo tail -n 50 /var/log/docker-watchdog.log
```

Expect `OK` or `INFO` entries for running containers, or start/restart messages when intervention is necessary.

### 7.2 Application watchdog

The supplied script checks `xserveriotdocker-prod` and its CORE, COM and DATA counters. It uses a 10-second timeout per status request, a 180-second startup/restart grace period, and a single failed check as its restart threshold. A counter change (not necessarily an increase) is accepted, allowing counter rollover. A container startup timestamp change clears the previous counter baseline. If Docker or the named container cannot be inspected, the script logs an error rather than creating a new container.

Wait at least 180 seconds after the container starts, then run:

```bash
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/bash /usr/local/bin/xserveriot-watchdog.sh
sudo ls -l /run/xserveriot-watchdog/
sudo cat /run/xserveriot-watchdog/{core,com,data}.counter
```

Wait 60 seconds and repeat the commands. The three values should change without a container restart. The first successful check establishes the baseline. Normal successful checks do not produce log entries; the log file may not yet exist on a healthy installation.

If necessary, inspect the execution trace:

```bash
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/bash -x /usr/local/bin/xserveriot-watchdog.sh
```

The commands above simulate the restricted environment used by root's cron service.

A successful execution after the startup grace period should retrieve all three LifeCycleCounter values, update the corresponding counter files and terminate with exit code 0 without restarting a healthy container.

If the script exits during the startup grace period or because the shared lock is busy, wait and repeat the test.

Do not enable automatic supervision until this test has completed successfully.

This is a real execution, not a dry run. Do not run it repeatedly within the same counter interval.

On a non-production test system, verify recovery from a stopped container, an unavailable internal service and an unchanged service counter. Verify the services return to normal after recovery. Do not simulate failures on a live BESS or other critical control system without an approved test procedure.

## 8. Enable automatic supervision

Only after successful commissioning and verification that automatic updates are disabled, edit root's crontab:

```bash
sudo crontab -e
```

Add the appropriate lines once (do not duplicate existing entries):

```cron
* * * * * /usr/local/bin/docker-watchdog.sh
* * * * * sleep 30; /usr/local/bin/xserveriot-watchdog.sh
```

Each watchdog is scheduled once per minute, with the application watchdog offset by 30 seconds. The shared non-blocking lock prevents overlapping execution; a busy lock can cause a cycle to be skipped. For an AVReporter-only installation, add only the first line.

Save and verify:

```bash
sudo crontab -l
systemctl status cron --no-pager
sudo tail -n 20 /var/log/docker-watchdog.log
```

After a few minutes, verify the application counter files are being updated:

```bash
sudo ls -l /run/xserveriot-watchdog/
sudo cat /run/xserveriot-watchdog/{core,com,data}.counter
```

## 9. Configure automatic log rotation

The general watchdog logs normal checks every minute; the application watchdog logs failures and restart activity. Configure rotation to prevent unbounded accumulation under normal operating conditions.

```bash
logrotate --version
sudo nano /etc/logrotate.d/docker-watchdogs
```

Insert:

```text
/var/log/docker-watchdog.log
/var/log/xserveriot-watchdog.log {
    su root root
    daily
    maxsize 5M
    rotate 3
    compress
    missingok
    notifempty
    create 0640 root root
}
```

The explicit `su root root` setting was needed on the tested Ubuntu host, where `/var/log` is group-writable by `syslog`. Do not make `/var/log` more permissive. Ensure its ownership and permissions are appropriate for the operating system and that untrusted users cannot modify the watchdog logs or their parent directory.

Check the configuration without changing files:

```bash
sudo logrotate -d /etc/logrotate.d/docker-watchdogs
```

No permission or configuration errors should appear. To test actual rotation of existing non-empty logs:

```bash
sudo logrotate -vf /etc/logrotate.d/docker-watchdogs
sudo ls -lh /var/log/*watchdog*
```

This forces rotation and may remove the oldest retained archive. Verify automatic scheduling on systemd hosts:

```bash
sudo systemctl enable --now logrotate.timer
systemctl status logrotate.timer --no-pager
```

Expect `enabled` and `active (waiting)`. On non-systemd hosts, verify the distribution's alternative logrotate scheduler is active.

The policy retains three compressed archives per log, rotates non-empty logs daily and checks the 5 MB threshold whenever logrotate runs. **5 MB is not a hard size limit** with daily scheduling. Docker's own logs, databases, images and other files are not covered by this policy. Monitor disk usage separately:

```bash
df -h
sudo docker system df
```

## 10. Manual updates and maintenance procedure

> [!IMPORTANT]
> Always disable BOTH watchdogs before initiating a manual firmware update, switching Production/Development, updating monitored containers or intentionally stopping services. Do not rely on the 180-second grace period or shared lock to protect an update.

### 10.1 Suspend supervision

Open root's crontab:

```bash
sudo crontab -e
```

Comment out both watchdog entries (leave unrelated cron jobs unchanged):

```cron
# * * * * * /usr/local/bin/docker-watchdog.sh
# * * * * * sleep 30; /usr/local/bin/xserveriot-watchdog.sh
```

Save and verify with `sudo crontab -l`. Wait at least 60 seconds to allow an already dispatched delayed cron invocation to start and finish or acquire the lock. Then check for remaining watchdog processes:

```bash
sudo pgrep -af '[/]usr/local/bin/(docker-watchdog|xserveriot-watchdog)\.sh'
sudo flock -n /run/lock/docker-watchdog.lock /bin/true && echo 'Watchdog lock is free'
```

Proceed only when no watchdog process remains and the lock is free. The general watchdog has no Docker-command timeout, so a stuck invocation may require investigation; do not assume it has finished merely because 60 seconds elapsed. Do not launch either script manually during maintenance. If the lock is held, wait and investigate before updating. Disabling cron entries does not stop an invocation already in progress.

### 10.2 Perform the update

Use the normal manual update procedure in IoT Explorer Edge or the approved container maintenance procedure. Wait until the update has fully completed. Do not re-enable the watchdogs while the updater is still working.

### 10.3 Verify and resume supervision

```bash
sudo docker ps -a
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/sh -c 'cd /root && /usr/local/bin/xserveriotctl core status' | jq -er '.LifeCycleCounter'
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/sh -c 'cd /root && /usr/local/bin/xserveriotctl com status' | jq -er '.LifeCycleCounter'
sudo env -i HOME=/root USER=root LOGNAME=root PATH=/usr/bin:/bin SHELL=/bin/sh /bin/sh -c 'cd /root && /usr/local/bin/xserveriotctl data status' | jq -er '.LifeCycleCounter'
```

For AVReporter-only systems, omit the CLI commands. Verify all required containers and applications are healthy, and repeat the counter queries after 10–15 seconds. Wait until the configured startup grace period (180 seconds by default) has elapsed since the main container started. With both watchdogs still disabled, clear only the application watchdog's previous counter state so maintenance does not cause a false comparison:

```bash
sudo rm -f /run/xserveriot-watchdog/{core,com,data}.counter /run/xserveriot-watchdog/started /run/xserveriot-watchdog/grace
```

This removes only temporary watchdog state, not application data. Run the installed watchdogs manually as in section 7, verify the results, then restore the original cron lines by removing the leading `#`. Confirm with `sudo crontab -l`.

## 11. Troubleshooting and operational reference

| Symptom | Check / action |
| --- | --- |
| `command not found` | Check the installation paths, execution permissions and LF line endings. |
| CLI cannot start | Verify CPU architecture, package dependencies, symbolic link and runtime availability. |
| CLI works as ordinary user but fails with sudo | Create and select the local profile from the `/root` working directory as described in section 6.3. |
| CLI works manually but fails under cron | Verify that the application watchdog contains `cd /root \|\| exit 1` and that `/root/XserverIoTCtl/config.json` exists. Repeat the cron environment tests in section 6.4. |
| `No default profile set` | Configure the local profile from the `/root` working directory as described in section 6.3. |
| `status request failed or invalid counter` | Suspend both watchdog schedules and wait for active invocations to finish. Test all three CLI queries in the cron environment, as described in section 6.4. Check authentication, permissions, JSON output and response times. |
| Repeated restarts | Suspend both watchdog schedules and investigate service availability, credentials, startup duration and ongoing updates. |
| Container restarts immediately after enabling cron | Disable both watchdog schedules and wait for active invocations to finish. Verify the CLI configuration path, default profile and all three service status requests before re-enabling supervision. |
| Counter files are missing after a restart | Wait until the configured startup grace period has elapsed. If the files are still missing, check the application watchdog log and verify CLI operation under the cron environment. |
| Startup grace period is too short | Increase the `GRACE` parameter in `/usr/local/bin/xserveriot-watchdog.sh` as described in section 6.5. |
| No new application watchdog log | Successful checks and skipped cycles may produce no log entries. Verify cron execution and counter file updates. |
| Missing container warnings | Verify the container names configured in the general watchdog's `CONTAINERS` array. |
| Logrotate permission error | Verify the `su root root` directive and the ownership and permissions of the parent directory. |


Useful commands:

```bash
sudo docker ps -a
sudo docker info
sudo crontab -l
sudo tail -n 100 /var/log/docker-watchdog.log
sudo tail -n 100 /var/log/xserveriot-watchdog.log
sudo ls -lh /var/log/*watchdog*
```

Use `sudo tail -F /var/log/docker-watchdog.log` to follow a log across rotations; Ctrl+C exits the viewer without stopping the watchdog.

| Location | Contents |
| --- | --- |
| `/usr/local/bin/docker-watchdog.sh` | General Docker watchdog script |
| `/usr/local/bin/xserveriot-watchdog.sh` | Xserver.IoT application watchdog script |
| `/opt/xserveriotctl/` | Complete xserveriotctl CLI installation package |
| `/usr/local/bin/xserveriotctl` | Symbolic link to the CLI executable |
| `/root/XserverIoTCtl/` | Root CLI configuration directory (permissions: 700) |
| `/root/XserverIoTCtl/config.json` | CLI connection profile and credentials (permissions: 600) |
| `/run/lock/docker-watchdog.lock` | Shared lock preventing concurrent watchdog execution |
| `/run/xserveriot-watchdog/` | Temporary watchdog state directory, recreated after reboot |
| `/run/xserveriot-watchdog/core.counter` | Last recorded CORE LifeCycleCounter |
| `/run/xserveriot-watchdog/com.counter` | Last recorded COM LifeCycleCounter |
| `/run/xserveriot-watchdog/data.counter` | Last recorded DATA LifeCycleCounter |
| `/run/xserveriot-watchdog/started` | Recorded container startup timestamp |
| `/run/xserveriot-watchdog/grace` | Temporary startup/restart grace period deadline |
| `/var/log/docker-watchdog.log` | General Docker watchdog log |
| `/var/log/xserveriot-watchdog.log` | Xserver.IoT application watchdog log |
| `/etc/logrotate.d/docker-watchdogs` | Automatic watchdog log rotation configuration |

## 12. Final commissioning checklist

- [ ] Correct AMD64 or ARM64 CLI package installed, if required.
- [ ] Only required continuously running containers listed in the general watchdog.
- [ ] Dedicated read-only watchdog account and root local CLI profile verified.
- [ ] CORE, COM and DATA counters change between checks.
- [ ] Both installed scripts pass Bash syntax and manual commissioning checks.
- [ ] Shared lock path verified.
- [ ] Automatic updates disabled; manual update mode confirmed.
- [ ] Required cron entries enabled and periodic checks verified.
- [ ] Log rotation tested and automatic scheduler active.
- [ ] Maintenance personnel understand how to suspend and resume both watchdogs.
- [ ] Failure recovery validated in a suitable test environment before critical production use.
