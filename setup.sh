#!/bin/bash

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_header() {
    echo ""
    echo "=================================================="
    echo "  DC Network Monitoring Stack Setup"
    echo "=================================================="
    echo ""
}

check_dependencies() {
    print_info "Checking dependencies..."
    
    if ! command -v docker &> /dev/null; then
        print_error "Docker is not installed. Please install Docker first."
        exit 1
    fi
    
    if ! command -v docker-compose &> /dev/null; then
        print_error "Docker Compose is not installed. Please install Docker Compose first."
        exit 1
    fi
    
    if ! command -v python3 &> /dev/null; then
        print_error "Python3 is not installed. Please install Python3 first."
        exit 1
    fi
    
    if ! docker info &> /dev/null; then
        print_error "Docker daemon is not running. Please start Docker first."
        exit 1
    fi
    
    print_success "All dependencies are available"
}

install_python_deps() {
    print_info "Installing Python dependencies for air-gapped operation..."
    
    if command -v pip3 &> /dev/null; then
        print_info "Downloading Python packages for offline use..."
        mkdir -p python-deps
        
        # Download packages to local directory for air-gapped use
        pip3 download pyyaml configparser -d python-deps/ 2>/dev/null || {
            print_warning "Could not download Python packages. Trying direct install..."
            pip3 install --user pyyaml configparser 2>/dev/null || {
                print_warning "Could not install Python packages. Please install python3-yaml manually."
            }
        }
        
        # Install from downloaded packages
        if [ -d "python-deps" ] && [ "$(ls -A python-deps)" ]; then
            print_info "Installing from downloaded packages..."
            pip3 install --user --find-links python-deps --no-index pyyaml configparser 2>/dev/null || {
                print_warning "Offline install failed, trying online install..."
                pip3 install --user pyyaml configparser 2>/dev/null || {
                    print_warning "Could not install Python packages. Please install python3-yaml manually."
                }
            }
        fi
    else
        print_warning "pip3 not found. Please install python3-yaml and python3-configparser packages manually"
    fi
}

setup_permissions() {
    print_info "Setting up file permissions..."
    
    chmod +x scripts/generate-configs.py
    chmod +x scripts/iperf-runner.sh
    
    mkdir -p data/{prometheus,grafana,alertmanager}
    mkdir -p exports/{iperf-results,metrics-exports,reports}
    
    chown -R $USER:$USER data/ exports/ 2>/dev/null || true
    
    print_success "Permissions configured"
}

generate_configs() {
    print_info "Generating monitoring configurations..."
    
    if python3 scripts/generate-configs.py; then
        print_success "Configuration files generated successfully"
    else
        print_error "Failed to generate configuration files"
        exit 1
    fi
}

start_stack() {
    print_info "Starting the monitoring stack..."
    
    print_info "Pulling Docker images..."
    docker-compose pull
    
    print_info "Starting services..."
    if docker-compose up -d; then
        print_success "Monitoring stack started successfully"
    else
        print_error "Failed to start monitoring stack"
        exit 1
    fi
    
    print_info "Waiting for services to initialize..."
    sleep 10
    
    print_info "Checking service status..."
    docker-compose ps
}


show_access_info() {
    echo ""
    print_success "Setup completed successfully!"
    echo ""
    echo "Access your monitoring stack:"
    echo "  Grafana Dashboard: http://localhost:3000 (admin/admin)"
    echo "  Prometheus:        http://localhost:9090"
    echo "  File Server:       http://localhost:8080"
    echo ""
    echo "Auto-start configuration:"
    echo "  Containers will automatically restart on boot (restart: always)"
    echo "  Ensure Docker starts on boot: sudo systemctl enable docker"
    echo ""
    echo "Useful commands:"
    echo "  Run iperf3 test:   ./scripts/iperf-runner.sh -p quick <target>"
    echo "  List endpoints:    ./scripts/iperf-runner.sh -l"
    echo "  View logs:         docker-compose logs"
    echo "  Restart services:  docker-compose restart"
    echo ""
    echo "Configuration:"
    echo "  Edit endpoints in: config/monitoring.ini"
    echo "  After changes run: python3 scripts/generate-configs.py && docker-compose restart"
    echo ""
}

main() {
    print_header
    
    if [[ ! -f "docker-compose.yml" ]] || [[ ! -f "config/monitoring.ini" ]]; then
        print_error "Please run this script from the dc-stack directory"
        exit 1
    fi
    
    check_dependencies
    install_python_deps
    setup_permissions
    generate_configs
    start_stack
    show_access_info
}

case "${1:-}" in
    --help|-h)
        echo "Usage: $0 [OPTIONS]"
        echo ""
        echo "Setup and deploy the DC Network Monitoring Stack"
        echo ""
        echo "OPTIONS:"
        echo "  --help, -h     Show this help message"
        echo "  --no-start     Generate configs but don't start services"
        echo ""
        exit 0
        ;;
    --no-start)
        print_header
        check_dependencies
        install_python_deps
        setup_permissions
        generate_configs
        print_success "Configuration generated. Run 'docker-compose up -d' to start services."
        exit 0
        ;;
    *)
        main
        ;;
esac
