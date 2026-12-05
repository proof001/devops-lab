# Server Performance Stats

`server-stats.sh` is a single bash script that reports basic performance stats for a Linux server. It has no dependencies beyond standard tools (`bash`, `ps`, `df`, `awk`, `sort`) and reads from `/proc`.

Project URL: https://github.com/proof001/devops-lab/tree/e516beefee31e125e1f06f5e837dc3bcf7ceb16f/Server%20Performance%20Stats

Project brief: https://roadmap.sh/projects/server-stats

## Stats reported

| Section | Details |
| --- | --- |
| Total CPU usage | Used / idle %, from two `/proc/stat` samples 1s apart, plus core count |
| Memory usage | Used vs free with percentages, and total (used = total - `MemAvailable`) |
| Disk usage | Used vs free with percentages, and total across local `/dev/*` filesystems |
| Top 5 processes by CPU | PID, user, %CPU, %MEM, command |
| Top 5 processes by memory | PID, user, %CPU, %MEM, command |
| OS version | Distro, kernel, architecture, hostname |
| Uptime & load average | Uptime and 1/5/15 minute load |
| Logged in users | Output of `who` |
| Failed login attempts | From `lastb`, `/var/log/auth.log`, `/var/log/secure` or `journalctl` (root only) |

## Usage

```bash
chmod +x server-stats.sh
./server-stats.sh          # most stats
sudo ./server-stats.sh     # also shows failed login attempts
```

## Example output

Captured on Ubuntu 24.04 in a Docker container with two `yes` processes and a ~300MB `bash` allocation running to generate load:

![server-stats.sh output](screenshots/server-stats-output.png)

## Notes

- Linux only. The script exits with an error on other operating systems.
- In a container, CPU, memory and uptime reflect the host (or VM), not cgroup limits.
- The failed login section needs root and a readable source; minimal containers have none.
