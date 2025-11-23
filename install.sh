#!/bin/bash
# ==========================================
# GRIDBASE TAK SERVER INSTALLER
# Automated installation for OpenTAKServer
# ==========================================

set -e  # Exit on error

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Installer info
VERSION="1.0.0"
INSTALLER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Log file
LOGFILE="/var/log/gridbase-installer.log"

# ==========================================
# HELPER FUNCTIONS
# ==========================================

log() {
    echo -e "${CYAN}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} $1"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOGFILE"
}

log_success() {
    echo -e "${GREEN}✓${NC} $1"
    echo "[SUCCESS] $1" >> "$LOGFILE"
}

log_error() {
    echo -e "${RED}✗${NC} $1"
    echo "[ERROR] $1" >> "$LOGFILE"
}

log_warn() {
    echo -e "${YELLOW}⚠${NC} $1"
    echo "[WARNING] $1" >> "$LOGFILE"
}

header() {
    echo -e "\n${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}\n"
}

prompt() {
    local var_name=$1
    local prompt_text=$2
    local default_value=$3
    local is_password=$4

    if [[ -n "$default_value" ]]; then
        prompt_text="$prompt_text [default: $default_value]"
    fi

    if [[ "$is_password" == "true" ]]; then
        read -s -p "$prompt_text: " input
        echo
    else
        read -p "$prompt_text: " input
    fi

    if [[ -z "$input" && -n "$default_value" ]]; then
        eval "$var_name='$default_value'"
    else
        eval "$var_name='$input'"
    fi
}

generate_password() {
    openssl rand -base64 32 | tr -d "=+/" | cut -c1-25
}

generate_secret() {
    openssl rand -hex 32
}

generate_node_id() {
    tr -dc 'a-z0-9' < /dev/urandom | head -c 32
}

# ==========================================
# PRE-FLIGHT CHECKS
# ==========================================

preflight_checks() {
    header "PRE-FLIGHT CHECKS"

    # Check if running as root
    if [[ $EUID -ne 0 ]]; then
        log_error "This script must be run as root (use sudo)"
        exit 1
    fi
    log_success "Running as root"

    # Check OS
    if [[ ! -f /etc/os-release ]]; then
        log_error "Cannot determine OS version"
        exit 1
    fi

    source /etc/os-release
    if [[ "$ID" != "debian" && "$ID" != "raspbian" ]]; then
        log_warn "This installer is designed for Raspberry Pi OS (Debian-based)"
        read -p "Continue anyway? (y/N): " continue
        if [[ "$continue" != "y" && "$continue" != "Y" ]]; then
            exit 1
        fi
    fi
    log_success "OS: $PRETTY_NAME"

    # Check architecture
    ARCH=$(uname -m)
    if [[ "$ARCH" != "aarch64" && "$ARCH" != "armv7l" ]]; then
        log_warn "Detected architecture: $ARCH (expected aarch64 or armv7l)"
    fi
    log_success "Architecture: $ARCH"

    # Check internet connectivity
    if ! ping -c 1 8.8.8.8 &> /dev/null; then
        log_error "No internet connection detected"
        exit 1
    fi
    log_success "Internet connectivity OK"

    # Check disk space (need at least 10GB free)
    AVAILABLE_SPACE=$(df / | tail -1 | awk '{print $4}')
    if [[ $AVAILABLE_SPACE -lt 10485760 ]]; then  # 10GB in KB
        log_warn "Less than 10GB free disk space available"
    fi
    log_success "Disk space: $(df -h / | tail -1 | awk '{print $4}') available"

    # Check if already installed
    if systemctl is-active --quiet opentakserver.service 2>/dev/null; then
        log_warn "OpenTAKServer appears to be already installed"
        read -p "Continue and overwrite existing installation? (y/N): " continue
        if [[ "$continue" != "y" && "$continue" != "Y" ]]; then
            exit 1
        fi
    fi
}

# ==========================================
# CONFIGURATION WIZARD
# ==========================================

configuration_wizard() {
    header "CONFIGURATION WIZARD"

    log "This wizard will guide you through the configuration process."
    echo ""

    # System User
    prompt SYSTEM_USER "Enter system username" "tak" false
    prompt SYSTEM_PASSWORD "Enter system password" "" true
    if [[ -z "$SYSTEM_PASSWORD" ]]; then
        SYSTEM_PASSWORD=$(generate_password)
        log "Generated password: $SYSTEM_PASSWORD"
    fi

    # Database
    log "\n${CYAN}Database Configuration:${NC}"
    DB_USER="ots"
    DB_NAME="ots"
    DB_PASSWORD=$(generate_password)
    log "PostgreSQL credentials will be auto-generated"
    log "Database: $DB_NAME, User: $DB_USER"

    # Email Configuration
    log "\n${CYAN}Email Configuration:${NC}"
    prompt ENABLE_EMAIL_SETUP "Configure email alerts? (y/n)" "y" false
    if [[ "$ENABLE_EMAIL_SETUP" == "y" || "$ENABLE_EMAIL_SETUP" == "Y" ]]; then
        ENABLE_EMAIL="true"
        prompt MAIL_USERNAME "Gmail address for sending alerts" "" false
        prompt MAIL_PASSWORD "Gmail app password" "" true
        prompt ALERT_EMAIL "Email address to receive alerts" "$MAIL_USERNAME" false
    else
        ENABLE_EMAIL="false"
        MAIL_USERNAME="null"
        MAIL_PASSWORD="null"
        ALERT_EMAIL="admin@localhost"
    fi

    # Discord Webhook
    log "\n${CYAN}Discord Integration:${NC}"
    prompt SETUP_DISCORD "Configure Discord webhook? (y/n)" "y" false
    if [[ "$SETUP_DISCORD" == "y" || "$SETUP_DISCORD" == "Y" ]]; then
        prompt DISCORD_WEBHOOK "Discord webhook URL" "" false
    else
        DISCORD_WEBHOOK="https://discord.com/api/webhooks/PLACEHOLDER"
    fi

    # Location for airplane tracking
    log "\n${CYAN}Location Configuration (for airplane/ship tracking):${NC}"
    prompt AIRPLANES_LAT "Latitude" "32.025168" false
    prompt AIRPLANES_LON "Longitude" "-97.09628" false

    # Certificate Authority
    log "\n${CYAN}Certificate Authority Configuration:${NC}"
    prompt CA_NAME "CA Name" "GridbaseTAK-CA" false
    prompt CA_ORGANIZATION "Organization" "GridbaseTAK" false
    prompt CA_COUNTRY "Country Code (2 letters)" "US" false
    prompt CA_STATE "State/Province" "Texas" false
    prompt CA_CITY "City" "Austin" false
    CA_PASSWORD=$(generate_password)
    log "CA password auto-generated"

    # Security tokens
    SECRET_KEY=$(generate_secret)
    PASSWORD_SALT=$(tr -dc '0-9' < /dev/urandom | head -c 39)
    TOTP_SECRET=$(tr -dc 'A-Z2-7' < /dev/urandom | head -c 32)
    MEDIAMTX_TOKEN=$(generate_password)
    NODE_ID=$(generate_node_id)
    RABBITMQ_USERNAME="guest"
    RABBITMQ_PASSWORD="guest"

    # Public IP
    log "\n${CYAN}Detecting public IP...${NC}"
    PUBLIC_IP=$(curl -s -4 ifconfig.me || echo "0.0.0.0")
    log "Public IP: $PUBLIC_IP"

    # Cloudflare Tunnel
    log "\n${CYAN}Cloudflare Tunnel:${NC}"
    prompt SETUP_CLOUDFLARE "Set up Cloudflare Tunnel? (y/n)" "n" false

    # ZeroTier
    log "\n${CYAN}ZeroTier Network:${NC}"
    prompt SETUP_ZEROTIER "Join ZeroTier network? (y/n)" "n" false
    if [[ "$SETUP_ZEROTIER" == "y" || "$SETUP_ZEROTIER" == "Y" ]]; then
        prompt ZEROTIER_NETWORK_ID "ZeroTier Network ID" "" false
    fi

    # Summary
    header "CONFIGURATION SUMMARY"
    echo -e "System User: ${GREEN}$SYSTEM_USER${NC}"
    echo -e "Database: ${GREEN}$DB_NAME${NC} (user: $DB_USER)"
    echo -e "Email Alerts: ${GREEN}$ENABLE_EMAIL${NC}"
    [[ "$ENABLE_EMAIL" == "true" ]] && echo -e "  From: $MAIL_USERNAME"
    [[ "$ENABLE_EMAIL" == "true" ]] && echo -e "  To: $ALERT_EMAIL"
    echo -e "Discord: ${GREEN}${SETUP_DISCORD}${NC}"
    echo -e "Cloudflare: ${GREEN}${SETUP_CLOUDFLARE}${NC}"
    echo -e "ZeroTier: ${GREEN}${SETUP_ZEROTIER}${NC}"
    echo -e "CA Name: ${GREEN}$CA_NAME${NC}"
    echo ""

    read -p "Proceed with installation? (y/N): " confirm
    if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
        log "Installation cancelled"
        exit 0
    fi
}

# ==========================================
# SYSTEM UPDATE
# ==========================================

update_system() {
    header "SYSTEM UPDATE"

    log "Updating package lists..."
    apt-get update -qq >> "$LOGFILE" 2>&1
    log_success "Package lists updated"

    log "Upgrading installed packages (this may take a while)..."
    DEBIAN_FRONTEND=noninteractive apt-get upgrade -y -qq >> "$LOGFILE" 2>&1
    log_success "System upgraded"
}

# ==========================================
# INSTALL DEPENDENCIES
# ==========================================

install_dependencies() {
    header "INSTALLING DEPENDENCIES"

    local packages=(
        "python3"
        "python3-pip"
        "python3-venv"
        "postgresql"
        "postgresql-contrib"
        "rabbitmq-server"
        "nginx"
        "git"
        "curl"
        "wget"
        "build-essential"
        "libpq-dev"
        "python3-dev"
        "msmtp"
        "msmtp-mta"
        "ca-certificates"
        "gnupg"
        "lsb-release"
        "net-tools"
        "ufw"
    )

    for package in "${packages[@]}"; do
        log "Installing $package..."
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$package" >> "$LOGFILE" 2>&1
        log_success "$package installed"
    done
}

# ==========================================
# CREATE SYSTEM USER
# ==========================================

create_system_user() {
    header "CREATING SYSTEM USER"

    if id "$SYSTEM_USER" &>/dev/null; then
        log_warn "User $SYSTEM_USER already exists"
    else
        useradd -m -s /bin/bash "$SYSTEM_USER"
        echo "$SYSTEM_USER:$SYSTEM_PASSWORD" | chpasswd
        log_success "User $SYSTEM_USER created"
    fi

    # Create directories
    mkdir -p /home/$SYSTEM_USER/ots/{ca,logs,uploads}
    mkdir -p /home/$SYSTEM_USER/ots/mediamtx
    chown -R $SYSTEM_USER:$SYSTEM_USER /home/$SYSTEM_USER/ots
    log_success "Directories created"
}

# ==========================================
# CONFIGURE DATABASE
# ==========================================

configure_database() {
    header "CONFIGURING DATABASE"

    systemctl start postgresql
    systemctl enable postgresql >> "$LOGFILE" 2>&1

    # Create database and user
    sudo -u postgres psql -c "CREATE USER $DB_USER WITH PASSWORD '$DB_PASSWORD';" 2>/dev/null || log_warn "User $DB_USER may already exist"
    sudo -u postgres psql -c "CREATE DATABASE $DB_NAME OWNER $DB_USER;" 2>/dev/null || log_warn "Database $DB_NAME may already exist"
    sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE $DB_NAME TO $DB_USER;" >> "$LOGFILE" 2>&1

    log_success "PostgreSQL configured"
}

# ==========================================
# CONFIGURE RABBITMQ
# ==========================================

configure_rabbitmq() {
    header "CONFIGURING RABBITMQ"

    systemctl start rabbitmq-server
    systemctl enable rabbitmq-server >> "$LOGFILE" 2>&1

    log_success "RabbitMQ configured"
}

# ==========================================
# INSTALL MEDIAMTX
# ==========================================

install_mediamtx() {
    header "INSTALLING MEDIAMTX"

    MEDIAMTX_VERSION="v1.15.3"
    MEDIAMTX_URL="https://github.com/bluenviron/mediamtx/releases/download/${MEDIAMTX_VERSION}/mediamtx_${MEDIAMTX_VERSION}_linux_arm64v8.tar.gz"

    cd /tmp
    wget -q "$MEDIAMTX_URL" -O mediamtx.tar.gz >> "$LOGFILE" 2>&1
    tar -xzf mediamtx.tar.gz
    mv mediamtx /home/$SYSTEM_USER/ots/mediamtx/
    mv mediamtx.yml /home/$SYSTEM_USER/ots/mediamtx/
    chown -R $SYSTEM_USER:$SYSTEM_USER /home/$SYSTEM_USER/ots/mediamtx
    rm mediamtx.tar.gz

    log_success "MediaMTX installed"
}

# ==========================================
# INSTALL OPENTAKSERVER
# ==========================================

install_opentakserver() {
    header "INSTALLING OPENTAKSERVER"

    # Create virtual environment
    sudo -u $SYSTEM_USER python3 -m venv /home/$SYSTEM_USER/.opentakserver_venv

    # Install OpenTAKServer
    sudo -u $SYSTEM_USER /home/$SYSTEM_USER/.opentakserver_venv/bin/pip install --upgrade pip >> "$LOGFILE" 2>&1
    sudo -u $SYSTEM_USER /home/$SYSTEM_USER/.opentakserver_venv/bin/pip install OpenTAKServer >> "$LOGFILE" 2>&1

    log_success "OpenTAKServer installed"
}

# ==========================================
# GENERATE CONFIGURATION FILES
# ==========================================

generate_config_files() {
    header "GENERATING CONFIGURATION FILES"

    # Generate OTS config
    log "Creating config.yml..."
    sed -e "s|{{MAIL_PASSWORD}}|$MAIL_PASSWORD|g" \
        -e "s|{{MAIL_USERNAME}}|$MAIL_USERNAME|g" \
        -e "s|{{AIRPLANES_LAT}}|$AIRPLANES_LAT|g" \
        -e "s|{{AIRPLANES_LON}}|$AIRPLANES_LON|g" \
        -e "s|{{CA_CITY}}|$CA_CITY|g" \
        -e "s|{{CA_COUNTRY}}|$CA_COUNTRY|g" \
        -e "s|{{CA_NAME}}|$CA_NAME|g" \
        -e "s|{{CA_ORGANIZATION}}|$CA_ORGANIZATION|g" \
        -e "s|{{CA_PASSWORD}}|$CA_PASSWORD|g" \
        -e "s|{{CA_STATE}}|$CA_STATE|g" \
        -e "s|{{ENABLE_EMAIL}}|$ENABLE_EMAIL|g" \
        -e "s|{{MEDIAMTX_TOKEN}}|$MEDIAMTX_TOKEN|g" \
        -e "s|{{NODE_ID}}|$NODE_ID|g" \
        -e "s|{{RABBITMQ_PASSWORD}}|$RABBITMQ_PASSWORD|g" \
        -e "s|{{RABBITMQ_USERNAME}}|$RABBITMQ_USERNAME|g" \
        -e "s|{{SECRET_KEY}}|$SECRET_KEY|g" \
        -e "s|{{PASSWORD_SALT}}|$PASSWORD_SALT|g" \
        -e "s|{{TOTP_SECRET}}|$TOTP_SECRET|g" \
        -e "s|{{DB_PASSWORD}}|$DB_PASSWORD|g" \
        "$INSTALLER_DIR/config/config.yml.template" > /home/$SYSTEM_USER/ots/config.yml

    chown $SYSTEM_USER:$SYSTEM_USER /home/$SYSTEM_USER/ots/config.yml
    chmod 600 /home/$SYSTEM_USER/ots/config.yml
    log_success "config.yml created"

    # Generate monitoring config
    log "Creating monitoring config..."
    mkdir -p /etc/gridbase
    sed -e "s|{{DISCORD_WEBHOOK}}|$DISCORD_WEBHOOK|g" \
        -e "s|{{ALERT_EMAIL}}|$ALERT_EMAIL|g" \
        -e "s|{{PUBLIC_IP}}|$PUBLIC_IP|g" \
        "$INSTALLER_DIR/config/monitoring.conf.template" > /etc/gridbase/monitoring.conf

    chmod 600 /etc/gridbase/monitoring.conf
    log_success "monitoring.conf created"
}

# ==========================================
# INSTALL SYSTEMD SERVICES
# ==========================================

install_services() {
    header "INSTALLING SYSTEMD SERVICES"

    # Copy service files
    cp "$INSTALLER_DIR/services/"*.service /etc/systemd/system/
    cp "$INSTALLER_DIR/services/"*.timer /etc/systemd/system/

    # Install monitoring scripts
    cp "$INSTALLER_DIR/scripts/sanity-check" /usr/local/bin/
    cp "$INSTALLER_DIR/scripts/alert-check" /usr/local/bin/
    chmod 755 /usr/local/bin/sanity-check
    chmod 755 /usr/local/bin/alert-check

    # Reload systemd
    systemctl daemon-reload

    # Enable and start services
    local services=(
        "opentakserver"
        "eud_handler"
        "eud_handler_ssl"
        "mediamtx"
        "sanity-check.timer"
        "alert-check.timer"
    )

    for service in "${services[@]}"; do
        log "Enabling $service..."
        systemctl enable "$service" >> "$LOGFILE" 2>&1
        systemctl start "$service" >> "$LOGFILE" 2>&1 || log_warn "Failed to start $service (may start after reboot)"
        log_success "$service enabled"
    done
}

# ==========================================
# CONFIGURE CLOUDFLARE
# ==========================================

setup_cloudflare() {
    if [[ "$SETUP_CLOUDFLARE" != "y" && "$SETUP_CLOUDFLARE" != "Y" ]]; then
        return
    fi

    header "SETTING UP CLOUDFLARE TUNNEL"

    # Download cloudflared
    wget -q https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64.deb -O /tmp/cloudflared.deb
    dpkg -i /tmp/cloudflared.deb >> "$LOGFILE" 2>&1
    rm /tmp/cloudflared.deb

    log ""
    log_warn "Cloudflare Tunnel requires manual configuration:"
    log "1. Run: cloudflared tunnel login"
    log "2. Run: cloudflared tunnel create gridbase-tak"
    log "3. Configure your tunnel in the Cloudflare dashboard"
    log ""
}

# ==========================================
# CONFIGURE ZEROTIER
# ==========================================

setup_zerotier() {
    if [[ "$SETUP_ZEROTIER" != "y" && "$SETUP_ZEROTIER" != "Y" ]]; then
        return
    fi

    header "SETTING UP ZEROTIER"

    curl -s https://install.zerotier.com | bash >> "$LOGFILE" 2>&1

    if [[ -n "$ZEROTIER_NETWORK_ID" ]]; then
        zerotier-cli join "$ZEROTIER_NETWORK_ID" >> "$LOGFILE" 2>&1
        log_success "Joined ZeroTier network: $ZEROTIER_NETWORK_ID"
    fi
}

# ==========================================
# CONFIGURE FIREWALL
# ==========================================

configure_firewall() {
    header "CONFIGURING FIREWALL"

    ufw --force enable >> "$LOGFILE" 2>&1

    # Allow SSH
    ufw allow 22/tcp >> "$LOGFILE" 2>&1

    # Allow TAK ports
    ufw allow 8080/tcp >> "$LOGFILE" 2>&1
    ufw allow 8081/tcp >> "$LOGFILE" 2>&1
    ufw allow 8088/tcp >> "$LOGFILE" 2>&1
    ufw allow 8089/tcp >> "$LOGFILE" 2>&1
    ufw allow 8443/tcp >> "$LOGFILE" 2>&1
    ufw allow 8554/tcp >> "$LOGFILE" 2>&1

    # Allow HTTP/HTTPS
    ufw allow 80/tcp >> "$LOGFILE" 2>&1
    ufw allow 443/tcp >> "$LOGFILE" 2>&1

    log_success "Firewall configured"
}

# ==========================================
# FINAL STEPS
# ==========================================

final_steps() {
    header "INSTALLATION COMPLETE"

    # Create state directory
    mkdir -p /var/lib/gridbase
    touch /var/lib/gridbase/monitor-state.json

    # Save credentials
    CREDS_FILE="/root/gridbase-credentials.txt"
    cat > "$CREDS_FILE" << EOF
================================
GRIDBASE TAK SERVER CREDENTIALS
================================
Installation Date: $(date)

SYSTEM USER:
Username: $SYSTEM_USER
Password: $SYSTEM_PASSWORD

DATABASE:
Name: $DB_NAME
User: $DB_USER
Password: $DB_PASSWORD

CERTIFICATE AUTHORITY:
CA Password: $CA_PASSWORD

SERVICES:
Web Interface: http://$(hostname -I | awk '{print $1}'):8080
HTTPS: https://$(hostname -I | awk '{print $1}'):8443

EMAIL:
From: $MAIL_USERNAME
To: $ALERT_EMAIL

DISCORD:
Webhook: $DISCORD_WEBHOOK

IMPORTANT:
- Keep this file secure
- Change default passwords
- Configure Cloudflare Tunnel (if needed)
- Authorize device in ZeroTier dashboard (if needed)

================================
EOF

    chmod 600 "$CREDS_FILE"

    # Display summary
    echo -e "\n${GREEN}╔════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║   INSTALLATION COMPLETED SUCCESSFULLY  ║${NC}"
    echo -e "${GREEN}╚════════════════════════════════════════╝${NC}\n"

    echo -e "System User: ${GREEN}$SYSTEM_USER${NC}"
    echo -e "Web Interface: ${GREEN}http://$(hostname -I | awk '{print $1}'):8080${NC}"
    echo -e "HTTPS: ${GREEN}https://$(hostname -I | awk '{print $1}'):8443${NC}"
    echo -e "\nCredentials saved to: ${YELLOW}$CREDS_FILE${NC}"
    echo -e "\nNext Steps:"
    echo -e "1. Create admin user: sudo -u $SYSTEM_USER /home/$SYSTEM_USER/.opentakserver_venv/bin/ots-manage user create admin"
    echo -e "2. Access web interface at http://$(hostname -I | awk '{print $1}'):8080"
    [[ "$SETUP_CLOUDFLARE" == "y" ]] && echo -e "3. Configure Cloudflare Tunnel"
    [[ "$SETUP_ZEROTIER" == "y" ]] && echo -e "4. Authorize device in ZeroTier dashboard"
    echo -e "\nView logs: tail -f $LOGFILE"
    echo -e "Check services: systemctl status opentakserver\n"
}

# ==========================================
# MAIN INSTALLATION FLOW
# ==========================================

main() {
    clear
    echo -e "${CYAN}"
    cat << "EOF"
╔═══════════════════════════════════════════╗
║                                           ║
║     GRIDBASE TAK SERVER INSTALLER         ║
║                                           ║
║   Automated OpenTAKServer Deployment      ║
║                                           ║
╚═══════════════════════════════════════════╝
EOF
    echo -e "${NC}"
    echo -e "Version: $VERSION\n"

    # Create log file
    touch "$LOGFILE"
    log "Installation started"

    # Run installation steps
    preflight_checks
    configuration_wizard
    update_system
    install_dependencies
    create_system_user
    configure_database
    configure_rabbitmq
    install_mediamtx
    install_opentakserver
    generate_config_files
    install_services
    setup_cloudflare
    setup_zerotier
    configure_firewall
    final_steps

    log "Installation completed successfully"
}

# Run main installation
main "$@"
