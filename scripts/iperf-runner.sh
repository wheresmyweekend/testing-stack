#!/bin/bash

CONFIG_FILE="config/monitoring.ini"
RESULTS_DIR="exports/iperf-results"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")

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

show_usage() {
    echo "Usage: $0 [OPTIONS] TARGET"
    echo ""
    echo "Run iperf3 bandwidth tests against network endpoints"
    echo ""
    echo "OPTIONS:"
    echo "  -p, --profile PROFILE    Use predefined test profile (quick|standard|stress|bandwidth)"
    echo "  -t, --time SECONDS       Test duration in seconds (default: 10)"
    echo "  -P, --parallel STREAMS   Number of parallel streams (default: 1)"
    echo "  -w, --window SIZE        TCP window size (default: 64K)"
    echo "  -u, --udp                Use UDP instead of TCP"
    echo "  -R, --reverse            Run in reverse mode (server sends)"
    echo "  -b, --bandwidth RATE     Target bandwidth for UDP tests"
    echo "  -i, --interval SECONDS   Interval between periodic reports (default: 1)"
    echo "  -f, --format FORMAT      Output format (k|m|g for Kbits, Mbits, Gbits)"
    echo "  -J, --json               Output in JSON format"
    echo "  -l, --list               List available endpoints from config"
    echo "  -h, --help               Show this help message"
    echo ""
    echo "TARGET:"
    echo "  Can be an IP address, hostname, or endpoint name from config"
    echo ""
    echo "EXAMPLES:"
    echo "  $0 -p quick router1                    # Quick test to router1"
    echo "  $0 -t 30 -P 4 192.168.1.1             # 30s test with 4 streams"
    echo "  $0 -u -b 100M -t 10 switch1           # UDP test at 100 Mbps"
    echo "  $0 -R -t 60 gateway                   # Reverse mode test"
    echo "  $0 -J -f m router2                    # JSON output in Mbits"
}

list_endpoints() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        print_error "Configuration file not found: $CONFIG_FILE"
        exit 1
    fi
    
    print_info "Available endpoints from $CONFIG_FILE:"
    echo ""
    
    awk '/^\[endpoints\]/{flag=1;next}/^\[/{flag=0}flag && /=/{print "  " $0}' "$CONFIG_FILE" | \
    while IFS='=' read -r name ip; do
        name=$(echo "$name" | xargs)
        ip=$(echo "$ip" | xargs)
        printf "  %-15s %s\n" "$name" "$ip"
    done
}

resolve_endpoint() {
    local target="$1"
    
    if [[ "$target" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || [[ "$target" =~ ^[a-zA-Z] ]]; then
        echo "$target"
        return
    fi
    
    if [[ -f "$CONFIG_FILE" ]]; then
        local ip=$(awk -F'=' -v name="$target" '
            /^\[endpoints\]/{flag=1;next}
            /^\[/{flag=0}
            flag && $1 ~ "^[[:space:]]*" name "[[:space:]]*$" {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2)
                print $2
                exit
            }
        ' "$CONFIG_FILE")
        
        if [[ -n "$ip" ]]; then
            echo "$ip"
        else
            print_error "Endpoint '$target' not found in configuration"
            exit 1
        fi
    else
        echo "$target"
    fi
}

get_profile_settings() {
    local profile="$1"
    
    if [[ ! -f "$CONFIG_FILE" ]]; then
        print_error "Configuration file not found: $CONFIG_FILE"
        exit 1
    fi
    
    local profile_args=$(awk -F'=' -v profile="$profile" '
        /^\[iperf3_profiles\]/{flag=1;next}
        /^\[/{flag=0}
        flag && $1 ~ "^[[:space:]]*" profile "[[:space:]]*$" {
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2)
            print $2
            exit
        }
    ' "$CONFIG_FILE")
    
    if [[ -n "$profile_args" ]]; then
        echo "$profile_args"
    else
        print_error "Profile '$profile' not found in configuration"
        list_available_profiles
        exit 1
    fi
}

list_available_profiles() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        print_error "Configuration file not found: $CONFIG_FILE"
        return
    fi
    
    print_info "Available profiles from $CONFIG_FILE:"
    echo ""
    
    awk '/^\[iperf3_profiles\]/{flag=1;next}/^\[/{flag=0}flag && /=/{print "  " $1 " = " $2}' "$CONFIG_FILE" | \
    while IFS='=' read -r name args; do
        name=$(echo "$name" | xargs)
        args=$(echo "$args" | xargs)
        printf "  %-12s %s\n" "$name" "$args"
    done
}

run_iperf3_test() {
    local target="$1"
    local iperf_args="$2"
    local test_name="$3"
    
    local resolved_target=$(resolve_endpoint "$target")
    print_info "Resolved target: $target -> $resolved_target"
    
    mkdir -p "$RESULTS_DIR"
    local result_file="${RESULTS_DIR}/iperf3_${test_name}_${TIMESTAMP}.txt"
    local json_file="${RESULTS_DIR}/iperf3_${test_name}_${TIMESTAMP}.json"
    
    print_info "Starting iperf3 test to $resolved_target"
    print_info "Command: iperf3 -c $resolved_target $iperf_args"
    print_info "Results will be saved to: $result_file"
    
    if docker exec dc-iperf3-client iperf3 -c "$resolved_target" $iperf_args > "$result_file" 2>&1; then
        print_success "Test completed successfully"
        
        if [[ "$iperf_args" != *"-J"* ]]; then
            print_info "Generating JSON results..."
            docker exec dc-iperf3-client iperf3 -c "$resolved_target" $iperf_args -J > "$json_file" 2>/dev/null
        fi
        
        echo ""
        print_info "Test Summary:"
        if [[ "$iperf_args" == *"-J"* ]]; then
            if command -v jq >/dev/null 2>&1; then
                local bandwidth=$(jq -r '.end.sum_received.bits_per_second // .end.sum_sent.bits_per_second' "$result_file" 2>/dev/null)
                if [[ "$bandwidth" != "null" && -n "$bandwidth" ]]; then
                    local mbps=$(echo "scale=2; $bandwidth / 1000000" | bc 2>/dev/null || echo "N/A")
                    echo "  Bandwidth: ${mbps} Mbps"
                fi
            fi
        else
            grep -E "(sender|receiver)" "$result_file" | tail -2
        fi
        
        echo ""
        print_info "Full results available at: $result_file"
        
    else
        print_error "Test failed. Check the results file for details: $result_file"
        exit 1
    fi
}

main() {
    local profile=""
    local time_duration=""
    local parallel=""
    local window=""
    local udp=false
    local reverse=false
    local bandwidth=""
    local interval=""
    local format=""
    local json=false
    local target=""
    local custom_args=""
    
    while [[ $# -gt 0 ]]; do
        case $1 in
            -p|--profile)
                profile="$2"
                shift 2
                ;;
            -t|--time)
                time_duration="$2"
                shift 2
                ;;
            -P|--parallel)
                parallel="$2"
                shift 2
                ;;
            -w|--window)
                window="$2"
                shift 2
                ;;
            -u|--udp)
                udp=true
                shift
                ;;
            -R|--reverse)
                reverse=true
                shift
                ;;
            -b|--bandwidth)
                bandwidth="$2"
                shift 2
                ;;
            -i|--interval)
                interval="$2"
                shift 2
                ;;
            -f|--format)
                format="$2"
                shift 2
                ;;
            -J|--json)
                json=true
                shift
                ;;
            -l|--list)
                list_endpoints
                exit 0
                ;;
            -h|--help)
                show_usage
                exit 0
                ;;
            -*)
                print_error "Unknown option: $1"
                show_usage
                exit 1
                ;;
            *)
                if [[ -z "$target" ]]; then
                    target="$1"
                else
                    print_error "Multiple targets specified"
                    show_usage
                    exit 1
                fi
                shift
                ;;
        esac
    done
    
    if [[ -z "$target" ]]; then
        print_error "No target specified"
        show_usage
        exit 1
    fi
    
    local iperf_args=""
    if [[ -n "$profile" ]]; then
        iperf_args=$(get_profile_settings "$profile")
        print_info "Using profile: $profile ($iperf_args)"
    fi
    
    [[ -n "$time_duration" ]] && iperf_args="$iperf_args -t $time_duration"
    [[ -n "$parallel" ]] && iperf_args="$iperf_args -P $parallel"
    [[ -n "$window" ]] && iperf_args="$iperf_args -w $window"
    [[ "$udp" == true ]] && iperf_args="$iperf_args -u"
    [[ "$reverse" == true ]] && iperf_args="$iperf_args -R"
    [[ -n "$bandwidth" ]] && iperf_args="$iperf_args -b $bandwidth"
    [[ -n "$interval" ]] && iperf_args="$iperf_args -i $interval"
    [[ -n "$format" ]] && iperf_args="$iperf_args -f $format"
    [[ "$json" == true ]] && iperf_args="$iperf_args -J"
    
    local test_name="${target}"
    [[ -n "$profile" ]] && test_name="${test_name}_${profile}"
    [[ "$udp" == true ]] && test_name="${test_name}_udp"
    [[ "$reverse" == true ]] && test_name="${test_name}_reverse"
    
    test_name=$(echo "$test_name" | sed 's/[^a-zA-Z0-9_-]/_/g')
    if ! docker ps | grep -q "dc-iperf3-client"; then
        print_error "iperf3 client container is not running"
        print_info "Please start the monitoring stack first: docker-compose up -d"
        exit 1
    fi
    
    run_iperf3_test "$target" "$iperf_args" "$test_name"
}

main "$@"
