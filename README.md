# DC Network Monitoring Stack

A comprehensive Docker-based network monitoring solution for infrastructure devices, focusing on bandwidth and latency monitoring with minimal maintenance overhead.

## Features

- **Real-time Network Monitoring**: Ping latency, packet loss, and connectivity status
- **Bandwidth Monitoring**: SNMP-based interface utilization tracking
- **On-demand Testing**: iperf3 bandwidth testing with custom parameters
- **Historical Data**: 3+ months of metrics retention
- **Web Dashboards**: Grafana-based visualization
- **File Access**: Simple web-based file browser for logs and results
- **Auto-start**: Systemd service for boot-time startup
- **Configuration-driven**: Single INI file for all settings

## Architecture

The stack consists of the following Docker containers:

- **Prometheus**: Metrics collection and storage
- **Grafana**: Dashboard and visualization (Port 3000)
- **Blackbox Exporter**: Ping/connectivity monitoring
- **SNMP Exporter**: Network device bandwidth monitoring
- **iperf3 Server/Client**: Bandwidth testing
- **nginx**: Simple file server for logs/results (Port 8080)
- **Alertmanager**: Optional alerting system

## Quick Start

### 1. Initial Setup

```bash
# Clone the repository (requires internet connection)
git clone <repository-url>
cd dc-stack

# Run automated setup (downloads dependencies for air-gapped operation)
./setup.sh
```

**Note:** This stack is designed for air-gapped deployment. The setup script downloads all required Docker images and Python dependencies during initial setup, then the stack runs completely offline.

### 2. Configure Your Network

Edit `config/monitoring.ini` to specify your network endpoints:

```ini
[endpoints]
router1 = 192.168.1.1
router2 = 192.168.1.2
switch1 = 192.168.1.10
gateway = 8.8.8.8
```

### 3. Manual Setup (Alternative)

If you prefer manual setup or the automated script fails:

```bash
# Make scripts executable
chmod +x scripts/generate-configs.py
chmod +x scripts/iperf-runner.sh

# Install Python dependencies
pip3 install --user pyyaml configparser

# Generate configurations
python3 scripts/generate-configs.py

# Start the stack
docker-compose up -d
```

### 5. Access the Dashboards

- **Grafana Dashboard**: http://localhost:3000 (admin/admin)
- **Prometheus**: http://localhost:9090
- **File Server**: http://localhost:8080

## Configuration

### Main Configuration File

The `config/monitoring.ini` file is your primary configuration interface:

```ini
[general]
retention_days = 90
ping_interval = 30
snmp_interval = 60

[endpoints]
# Add your network devices here
router1 = 192.168.1.1
switch1 = 192.168.1.10

[snmp]
community = public
port = 161
version = 2c

[ping_thresholds]
warning_latency = 100
critical_latency = 500

[iperf3_profiles]
quick = -t 5 -P 1
standard = -t 10 -P 1
stress = -t 30 -P 4
```

After editing the configuration, regenerate the configs:

```bash
python3 scripts/generate-configs.py
docker-compose restart
```

## Usage

### Viewing Dashboards

1. Open Grafana at http://localhost:3000
2. Login with admin/admin (change password on first login)
3. Navigate to the "Network Monitoring Dashboard"
4. View real-time metrics for:
   - Network latency
   - Endpoint status (UP/DOWN)
   - Bandwidth utilization
   - Packet loss

### Running iperf3 Tests

The `scripts/iperf-runner.sh` script provides easy bandwidth testing:

```bash
# List available endpoints
./scripts/iperf-runner.sh -l

# Quick test to router1
./scripts/iperf-runner.sh -p quick router1

# Custom 30-second test with 4 parallel streams
./scripts/iperf-runner.sh -t 30 -P 4 192.168.1.1

# UDP test at 100 Mbps
./scripts/iperf-runner.sh -u -b 100M switch1

# Reverse mode test (server sends to client)
./scripts/iperf-runner.sh -R -t 60 gateway

# JSON output for automation
./scripts/iperf-runner.sh -J -f m router2
```

Test results are automatically saved to `exports/iperf-results/`.

### Accessing Files

Browse logs, configurations, and test results at http://localhost:8080:

- `/data/` - Prometheus metrics data, Grafana configs
- `/exports/` - iperf3 results, exported reports
- `/config/` - Current configuration files

## Auto-Start on Boot

The stack is configured with `restart: always` in docker-compose.yml, which means:

- **Containers auto-restart** if they crash or are stopped
- **Auto-start on boot** if Docker daemon starts automatically (default on most systems)

To ensure Docker starts on boot (usually already enabled):
```bash
# Enable Docker to start on boot (if not already)
sudo systemctl enable docker

# Check Docker auto-start status
sudo systemctl is-enabled docker
```

**Note:** The `restart: always` policy ensures containers automatically restart even if manually stopped, providing robust auto-recovery.

## Maintenance

### Updating Endpoints

1. Edit `config/monitoring.ini`
2. Run `python3 scripts/generate-configs.py`
3. Restart services: `docker-compose restart`

### Viewing Logs

```bash
# View all container logs
docker-compose logs

# View specific service logs
docker-compose logs prometheus
docker-compose logs grafana

# Follow logs in real-time
docker-compose logs -f
```

### Backup and Restore

```bash
# Backup data
tar -czf dc-monitoring-backup.tar.gz data/ config/ exports/

# Restore data
tar -xzf dc-monitoring-backup.tar.gz
```

### Updating the Stack

```bash
# Pull latest images
docker-compose pull

# Restart with new images
docker-compose up -d
```

## Troubleshooting

### Common Issues

1. **Containers not starting**
   ```bash
   # Check Docker daemon
   sudo systemctl status docker
   
   # Check logs
   docker-compose logs
   ```

2. **No metrics appearing**
   - Verify endpoints are reachable: `ping <endpoint>`
   - Check Prometheus targets: http://localhost:9090/targets
   - Verify SNMP community strings in config

3. **iperf3 tests failing**
   ```bash
   # Check if iperf3 containers are running
   docker ps | grep iperf3
   
   # Test connectivity manually
   docker exec dc-iperf3-client ping <target>
   ```

4. **Permission issues**
   ```bash
   # Fix ownership of data directories
   sudo chown -R $USER:$USER data/ exports/
   ```

### Performance Tuning

- **High CPU usage**: Increase monitoring intervals in `monitoring.ini`
- **Disk space**: Reduce retention period or enable log rotation
- **Memory usage**: Limit Prometheus memory in docker-compose.yml

## Customization

### Adding Custom Dashboards

1. Create dashboard in Grafana UI
2. Export JSON from Grafana
3. Save to `config/grafana/dashboards/`
4. Restart Grafana container

### Custom Alerting

1. Enable alerting in `config/monitoring.ini`
2. Configure SMTP settings
3. Regenerate configs and restart

### Additional Metrics

The SNMP exporter can be extended to collect additional metrics by modifying the `generate_snmp_config()` function in `scripts/generate-configs.py`.

## Security Considerations

- Change default Grafana admin password
- Use secure SNMP community strings
- Consider firewall rules for exposed ports
- Regular security updates for Docker images

## Support

For issues and questions:

1. Check the troubleshooting section above
2. Review container logs: `docker-compose logs`
3. Verify configuration: `python3 scripts/generate-configs.py`

## License

This monitoring stack uses open-source components under their respective licenses.
