# Quick Start Guide

Get your Gridbase TAK Server running in 10 minutes!

## Prerequisites

- Raspberry Pi 4/5 with Raspberry Pi OS (64-bit)
- Internet connection via Ethernet
- 10GB+ free disk space
- Root/sudo access

## Installation Steps

### 1. Download & Run Installer

```bash
# Option A: One-line install
curl -sSL https://raw.githubusercontent.com/yourusername/gridbase-tak-installer/main/install.sh | sudo bash

# Option B: Download first, then run
git clone https://github.com/yourusername/gridbase-tak-installer.git
cd gridbase-tak-installer
sudo ./install.sh
```

### 2. Answer Configuration Prompts

The installer will ask you:

```
[1/10] System Configuration
Enter username: tak
Enter password: <will auto-generate if blank>

[2/10] Email Configuration
Configure email alerts? (y/n): y
Gmail address: your-email@gmail.com
Gmail app password: <your-16-digit-app-password>
Email to receive alerts: your-email@gmail.com

[3/10] Discord Integration
Configure Discord webhook? (y/n): y
Discord webhook URL: https://discord.com/api/webhooks/...

[4/10] Location (for tracking)
Latitude: 32.025168
Longitude: -97.09628

[5/10] Certificate Authority
CA Name: GridbaseTAK-CA
Organization: GridbaseTAK
Country: US
State: Texas
City: Austin

[6/10] Cloudflare Tunnel
Set up Cloudflare Tunnel? (y/n): n

[7/10] ZeroTier
Join ZeroTier network? (y/n): n
```

### 3. Wait for Installation

The installer will:
- ✅ Update system packages (~5 min)
- ✅ Install dependencies
- ✅ Configure database
- ✅ Install OpenTAKServer
- ✅ Install MediaMTX
- ✅ Set up monitoring
- ✅ Configure firewall
- ✅ Start all services

**Total time: ~10-15 minutes**

### 4. Create Admin User

```bash
sudo -u tak /home/tak/.opentakserver_venv/bin/ots-manage user create admin
```

Follow the prompts to set username/password.

### 5. Access Web Interface

Open your browser:
- HTTP: `http://<raspberry-pi-ip>:8080`
- HTTPS: `https://<raspberry-pi-ip>:8443`

## Getting Your Discord Webhook URL

1. Open Discord, go to your server
2. Right-click channel → Edit Channel
3. Go to Integrations → Webhooks
4. Click "New Webhook"
5. Name it "Gridbase TAK Alerts"
6. Copy the webhook URL

## Getting a Gmail App Password

1. Go to [Google Account Security](https://myaccount.google.com/security)
2. Enable 2-Factor Authentication (if not already)
3. Go to "App passwords"
4. Select "Mail" and "Other (Custom name)"
5. Name it "Gridbase TAK"
6. Copy the 16-digit password

## Finding Your Raspberry Pi IP

```bash
hostname -I
```

## Verifying Installation

```bash
# Check all services are running
systemctl status opentakserver eud_handler eud_handler_ssl mediamtx

# Check ports are open
netstat -tlnp | grep -E "8080|8088|8089|8443"

# View credentials
sudo cat /root/gridbase-credentials.txt

# Test monitoring
sudo /usr/local/bin/sanity-check
```

## Common Issues

### Can't access web interface

```bash
# Check service status
systemctl status opentakserver

# Check firewall
sudo ufw status

# Check if port is listening
netstat -tlnp | grep 8080
```

### Services not starting

```bash
# View logs
journalctl -u opentakserver -n 50

# Restart services
sudo systemctl restart opentakserver eud_handler eud_handler_ssl
```

## Next Steps

- [ ] Create additional TAK users
- [ ] Configure TAK clients (ATAK, WinTAK, iTAK)
- [ ] Set up Cloudflare Tunnel for remote access
- [ ] Join ZeroTier network for VPN access
- [ ] Configure video feeds via MediaMTX
- [ ] Set up data packages

## Getting Help

- Check logs: `tail -f /var/log/gridbase-installer.log`
- View service logs: `journalctl -u opentakserver -f`
- Run health check: `sudo /usr/local/bin/sanity-check`

---

**Installation complete! Your TAK server is ready to use.**
