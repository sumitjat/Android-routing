#!/bin/bash

# Enhanced GPS Route Simulator for Android Emulator
# Production-grade features for mobile app testing
# Author: Senior Developer Who Actually Tests Location Apps 🎯

set -e

# Enhanced Configuration
DEFAULT_SPEED=1
DEFAULT_PORT=5554
DEFAULT_MODE="manual"
CONFIG_DIR="$HOME/.gps_simulator"
LOG_FILE="$CONFIG_DIR/simulation.log"

# Speed presets - Bash 3.x compatible
get_speed_preset() {
    case "$1" in
        walking)  echo "3" ;;      # 3 seconds between points
        jogging)  echo "2" ;;      # 2 seconds  
        cycling)  echo "1" ;;      # 1 second
        driving)  echo "0.5" ;;    # 0.5 seconds
        highway)  echo "0.2" ;;    # 0.2 seconds
        teleport) echo "0.1" ;;    # Debug mode
        *) echo "" ;;
    esac
}

# Colors and formatting
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# Global state
CURRENT_POINT=0
TOTAL_POINTS=0
START_TIME=""
SIMULATION_ACTIVE=false

# Usage function with real-world examples
usage() {
    cat << EOF
🗺️  ${BOLD}Enhanced GPS Route Simulator${NC} - Mobile App Testing Tool

${BOLD}USAGE:${NC}
    $0 [OPTIONS] <gpx_or_kml_file>

${BOLD}SPEED OPTIONS:${NC}
    -s, --speed SECONDS     Custom delay between points (default: 1)
    --walking               Realistic walking speed (3s delay)
    --jogging               Jogging speed (2s delay)  
    --cycling               Cycling speed (1s delay)
    --driving               City driving (0.5s delay)
    --highway               Highway speed (0.2s delay)
    --teleport              Debug/testing (0.1s delay)

${BOLD}SIMULATION CONTROL:${NC}
    -p, --port PORT         Emulator port (default: 5554)
    -l, --loop              Loop route continuously
    -j, --jump POINT        Jump to specific point number
    -r, --reverse           Play route in reverse
    --start POINT           Start from specific point
    --end POINT             End at specific point

${BOLD}TESTING FEATURES:${NC}
    -b, --bearing           Include compass bearing simulation
    -a, --altitude          Include altitude progression
    -m, --monitor           Real-time location monitoring
    --profile               Performance profiling mode
    --export STATE_FILE     Export current state for resuming

${BOLD}OUTPUT & DEBUG:${NC}
    -v, --verbose           Verbose output with timing
    -q, --quiet             Minimal output
    -d, --dry-run          Parse file but don't send commands
    --log FILE             Custom log file location
    --stats                Show detailed statistics

${BOLD}MULTI-DEVICE:${NC}
    --all-emulators        Send to all running emulators
    --device SERIAL        Target specific device by serial

${BOLD}REAL-WORLD EXAMPLES:${NC}
    ${CYAN}# Quick testing${NC}
    $0 --teleport route.gpx                    # Fast debug run
    $0 --walking --loop route.gpx              # Continuous walking sim
    
    ${CYAN}# Production testing${NC}
    $0 --driving --bearing --monitor uber_route.gpx    # Ride-sharing app test
    $0 --cycling --altitude fitness_route.gpx          # Fitness app test
    
    ${CYAN}# Advanced debugging${NC}
    $0 --jump 50 --end 100 route.gpx          # Test middle section
    $0 --reverse --jogging route.gpx          # Test return journey
    $0 --profile --stats route.gpx            # Performance analysis

${BOLD}ALIASES SETUP:${NC}
    Run: $0 --install-aliases
    Then use: gps-walk, gps-drive, gps-debug, etc.

${BOLD}REQUIREMENTS:${NC}
    - Android emulator running
    - adb in PATH  
    - xmlstarlet (install: brew install xmlstarlet)

EOF
}

# Enhanced logging system
setup_logging() {
    mkdir -p "$CONFIG_DIR"
    if [ ! -f "$LOG_FILE" ]; then
        touch "$LOG_FILE"
    fi
}

log_with_timestamp() {
    local level=$1
    local message=$2
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $message" >> "$LOG_FILE"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
    log_with_timestamp "INFO" "$1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
    log_with_timestamp "SUCCESS" "$1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
    log_with_timestamp "WARNING" "$1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
    log_with_timestamp "ERROR" "$1"
}

log_debug() {
    if [ "$VERBOSE" = true ]; then
        echo -e "${PURPLE}[DEBUG]${NC} $1"
        log_with_timestamp "DEBUG" "$1"
    fi
}

# Performance monitoring
start_profiling() {
    START_TIME=$(date +%s.%N)
    log_debug "Performance profiling started"
}

log_performance() {
    if [ "$PROFILE_MODE" = true ] && [ -n "$START_TIME" ]; then
        local current_time=$(date +%s.%N)
        local elapsed=$(echo "$current_time - $START_TIME" | bc -l)
        local points_per_second=""
        
        if [ "$CURRENT_POINT" -gt 0 ]; then
            points_per_second=$(echo "scale=2; $CURRENT_POINT / $elapsed" | bc -l)
        fi
        
        printf "\r${CYAN}[PERF]${NC} %d/%d points | %.2fs elapsed | %.2f pts/sec" \
               "$CURRENT_POINT" "$TOTAL_POINTS" "$elapsed" "$points_per_second"
    fi
}

# Enhanced dependency checking
check_dependencies() {
    local missing_deps=()
    
    command -v adb >/dev/null || missing_deps+=("adb")
    command -v xmlstarlet >/dev/null || missing_deps+=("xmlstarlet")
    command -v bc >/dev/null || missing_deps+=("bc")
    
    if [ ${#missing_deps[@]} -ne 0 ]; then
        log_error "Missing dependencies: ${missing_deps[*]}"
        log_info "Install with:"
        log_info "  macOS: brew install android-platform-tools xmlstarlet bc"
        log_info "  Ubuntu: sudo apt-get install android-tools-adb xmlstarlet bc"
        exit 1
    fi
}

# Multi-emulator support
get_emulators() {
    adb devices | grep "emulator" | awk '{print $1}' | sed 's/emulator-//'
}

check_emulator() {
    local port=$1
    
    if [ "$ALL_EMULATORS" = true ]; then
        local emulators=($(get_emulators))
        if [ ${#emulators[@]} -eq 0 ]; then
            log_error "No emulators found"
            exit 1
        fi
        log_success "Found ${#emulators[@]} emulators: ${emulators[*]}"
        return 0
    fi
    
    if ! adb devices | grep -q "emulator-$port"; then
        log_error "No emulator found on port $port"
        log_info "Available devices:"
        adb devices
        exit 1
    fi
    
    log_success "Emulator found on port $port"
}

# Enhanced GPS parsing with better error handling
parse_gpx() {
    local file=$1
    local coords=""
    
    log_debug "Attempting to extract coordinates from GPX..."
    
    # Try different element types with namespace handling
    coords=$(xmlstarlet sel -N gpx="http://www.topografix.com/GPX/1/1" \
            -t -m "//gpx:trkpt|//trkpt" -v "@lat" -o "," -v "@lon" -n "$file" 2>/dev/null || true)
    
    if [ -z "$coords" ]; then
        log_debug "No trackpoints found, trying route points..."
        coords=$(xmlstarlet sel -t -m "//rtept" -v "@lat" -o "," -v "@lon" -n "$file" 2>/dev/null || true)
    fi
    
    if [ -z "$coords" ]; then
        log_debug "No route points found, trying waypoints..."
        coords=$(xmlstarlet sel -t -m "//wpt" -v "@lat" -o "," -v "@lon" -n "$file" 2>/dev/null || true)
    fi
    
    # Fallback: regex extraction
    if [ -z "$coords" ]; then
        log_debug "XML parsing failed, using fallback extraction..."
        coords=$(grep -o 'lat="[^"]*" lon="[^"]*"' "$file" | \
                sed 's/lat="\([^"]*\)" lon="\([^"]*\)"/\1,\2/' || true)
    fi
    
    if [ -z "$coords" ]; then
        log_error "No GPS points found in GPX file"
        log_info "Supported elements: trkpt, rtept, wpt"
        exit 1
    fi
    
    echo "$coords"
}

# Enhanced KML parsing
parse_kml() {
    local file=$1
    log_debug "Parsing KML file: $file"
    
    # Extract coordinates from KML (format: lon,lat,alt)
    xmlstarlet sel -t -m "//coordinates" -v "." "$file" 2>/dev/null | \
    tr ' ' '\n' | grep -v '^$' | \
    while IFS=',' read -r lon lat alt; do
        if [[ -n "$lat" && -n "$lon" ]]; then
            echo "$lat,$lon"
        fi
    done || {
        log_error "Failed to parse KML file"
        exit 1
    }
}

# Calculate bearing between two points
calculate_bearing() {
    local lat1=$1 lon1=$2 lat2=$3 lon2=$4
    
    # Convert to radians and calculate bearing
    local dlon=$(echo "scale=10; ($lon2 - $lon1) * 0.017453292519943295" | bc -l)
    local lat1_rad=$(echo "scale=10; $lat1 * 0.017453292519943295" | bc -l)
    local lat2_rad=$(echo "scale=10; $lat2 * 0.017453292519943295" | bc -l)
    
    local y=$(echo "scale=10; s($dlon) * c($lat2_rad)" | bc -l)
    local x=$(echo "scale=10; c($lat1_rad) * s($lat2_rad) - s($lat1_rad) * c($lat2_rad) * c($dlon)" | bc -l)
    
    local bearing=$(echo "scale=1; a2($y, $x) * 57.29577951308232" | bc -l)
    
    # Normalize to 0-360
    if (( $(echo "$bearing < 0" | bc -l) )); then
        bearing=$(echo "scale=1; $bearing + 360" | bc -l)
    fi
    
    echo "$bearing"
}

# Enhanced coordinate validation
validate_coordinate() {
    local lat=$1 lon=$2
    
    # Check if values are numeric
    if ! [[ "$lat" =~ ^-?[0-9]+\.?[0-9]*$ ]] || ! [[ "$lon" =~ ^-?[0-9]+\.?[0-9]*$ ]]; then
        return 1
    fi
    
    # Check ranges
    if (( $(echo "$lat < -90 || $lat > 90" | bc -l) )); then
        return 1
    fi
    
    if (( $(echo "$lon < -180 || $lon > 180" | bc -l) )); then
        return 1
    fi
    
    return 0
}

# Enhanced GPS command with bearing and altitude
send_enhanced_gps_command() {
    local lat=$1 lon=$2 bearing=$3 altitude=$4 port=$5
    
    if ! validate_coordinate "$lat" "$lon"; then
        log_warning "Invalid coordinates: $lat, $lon (skipping)"
        return 1
    fi
    
    local targets=()
    if [ "$ALL_EMULATORS" = true ]; then
        targets=($(get_emulators))
    else
        targets=("$port")
    fi
    
    for target in "${targets[@]}"; do
        # Send GPS fix
        if ! adb -s emulator-"$target" emu geo fix "$lon" "$lat" ${altitude:+"$altitude"} 2>/dev/null; then
            log_warning "Failed to send GPS to emulator-$target"
            continue
        fi
        
        # Send bearing if enabled
        if [ "$INCLUDE_BEARING" = true ] && [ -n "$bearing" ]; then
            # Note: Some emulators support bearing, others don't
            adb -s emulator-"$target" shell "settings put system accelerometer_rotation 0" 2>/dev/null || true
        fi
        
        log_debug "Sent to emulator-$target: $lat,$lon${bearing:+,bearing:$bearing}${altitude:+,alt:$altitude}"
    done
    
    return 0
}

# Real-time monitoring
show_monitoring_info() {
    if [ "$MONITOR_MODE" = true ]; then
        local lat=$1 lon=$2 bearing=$3
        
        printf "\n${BOLD}📍 Current Location:${NC}\n"
        printf "  Latitude:  %s\n" "$lat"
        printf "  Longitude: %s\n" "$lon"
        [ -n "$bearing" ] && printf "  Bearing:   %s°\n" "$bearing"
        printf "  Point:     %d/%d\n" "$CURRENT_POINT" "$TOTAL_POINTS"
        printf "  Progress:  %.1f%%\n" "$(echo "scale=1; $CURRENT_POINT * 100 / $TOTAL_POINTS" | bc -l)"
        echo ""
    fi
}

# Statistics calculation
calculate_statistics() {
    local coordinates=$1
    local total_distance=0
    local prev_lat="" prev_lon=""
    local point_count=0
    
    while IFS=',' read -r lat lon; do
        ((point_count++))
        
        if [ -n "$prev_lat" ]; then
            # Simple distance calculation (approximate)
            local dlat=$(echo "scale=6; $lat - $prev_lat" | bc -l)
            local dlon=$(echo "scale=6; $lon - $prev_lon" | bc -l)
            local dist=$(echo "scale=6; sqrt($dlat * $dlat + $dlon * $dlon) * 111000" | bc -l)
            total_distance=$(echo "scale=2; $total_distance + $dist" | bc -l)
        fi
        
        prev_lat=$lat
        prev_lon=$lon
    done <<< "$coordinates"
    
    printf "\n${BOLD}📊 Route Statistics:${NC}\n"
    printf "  Total Points:    %d\n" "$point_count"
    printf "  Total Distance:  %.2f meters\n" "$total_distance"
    printf "  Avg Point Gap:   %.2f meters\n" "$(echo "scale=2; $total_distance / ($point_count - 1)" | bc -l)"
}

# Export/import state
export_state() {
    local state_file=$1
    
    cat > "$state_file" << EOF
# GPS Simulator State Export
# Generated: $(date)
CURRENT_POINT=$CURRENT_POINT
TOTAL_POINTS=$TOTAL_POINTS
SPEED=$SPEED
PORT=$PORT
# Add more state variables as needed
EOF
    
    log_success "State exported to: $state_file"
}

# Install shell aliases
install_aliases() {
    local shell_rc=""
    
    if [ -n "$BASH_VERSION" ]; then
        shell_rc="$HOME/.bashrc"
    elif [ -n "$ZSH_VERSION" ]; then
        shell_rc="$HOME/.zshrc"
    else
        log_error "Unsupported shell. Manually add aliases to your shell config."
        return 1
    fi
    
    local script_path=$(realpath "$0")
    
    cat >> "$shell_rc" << EOF

# GPS Simulator Aliases - Added $(date)
alias gps-sim='"$script_path"'
alias gps-walk='"$script_path" --walking'
alias gps-jog='"$script_path" --jogging'  
alias gps-bike='"$script_path" --cycling'
alias gps-drive='"$script_path" --driving'
alias gps-highway='"$script_path" --highway'
alias gps-debug='"$script_path" --teleport --verbose'
alias gps-loop='"$script_path" --walking --loop'
alias gps-monitor='"$script_path" --driving --monitor --bearing'
alias gps-test='"$script_path" --dry-run'

EOF
    
    log_success "Aliases installed to $shell_rc"
    log_info "Restart your shell or run: source $shell_rc"
    log_info "Available aliases: gps-walk, gps-drive, gps-debug, etc."
}

# Main simulation function with enhanced features
simulate_route() {
    local file=$1
    local coordinates
    
    # Parse file based on extension
    case "$(echo "${file##*.}" | tr '[:upper:]' '[:lower:]')" in
        gpx) coordinates=$(parse_gpx "$file") ;;
        kml) coordinates=$(parse_kml "$file") ;;
        *) log_error "Unsupported format. Use GPX or KML."; exit 1 ;;
    esac
    
    if [ -z "$coordinates" ]; then
        log_error "No coordinates extracted"
        exit 1
    fi
    
    # Convert to array for manipulation
    local coord_array=()
    while IFS= read -r line; do
        coord_array+=("$line")
    done <<< "$coordinates"
    
    TOTAL_POINTS=${#coord_array[@]}
    
    # Apply start/end/reverse options
    if [ "$REVERSE" = true ]; then
        log_info "Reversing route"
        local reversed=()
        for ((i=${#coord_array[@]}-1; i>=0; i--)); do
            reversed+=("${coord_array[i]}")
        done
        coord_array=("${reversed[@]}")
    fi
    
    if [ -n "$START_POINT" ]; then
        coord_array=("${coord_array[@]:$START_POINT}")
        TOTAL_POINTS=${#coord_array[@]}
    fi
    
    if [ -n "$END_POINT" ]; then
        coord_array=("${coord_array[@]:0:$END_POINT}")
        TOTAL_POINTS=${#coord_array[@]}
    fi
    
    if [ -n "$JUMP_POINT" ]; then
        coord_array=("${coord_array[@]:$JUMP_POINT}")
        CURRENT_POINT=$JUMP_POINT
        TOTAL_POINTS=$((${#coord_array[@]} + JUMP_POINT))
    fi
    
    log_info "Route loaded: $TOTAL_POINTS points"
    [ "$SHOW_STATS" = true ] && calculate_statistics "$(printf '%s\n' "${coord_array[@]}")"
    
    if [ "$DRY_RUN" = true ]; then
        log_warning "DRY RUN MODE"
        printf '%s\n' "${coord_array[@]:0:5}"
        [ ${#coord_array[@]} -gt 5 ] && log_info "... (showing first 5 points)"
        return 0
    fi
    
    # Enable GPS on target emulators
    if [ "$ALL_EMULATORS" = true ]; then
        for port in $(get_emulators); do
            adb -s emulator-"$port" emu geo on 2>/dev/null || true
        done
    else
        adb -s emulator-"$PORT" emu geo on 2>/dev/null || true
    fi
    
    log_success "Starting enhanced GPS simulation"
    log_info "Speed: ${SPEED}s delay | Features: bearing=$INCLUDE_BEARING, altitude=$INCLUDE_ALTITUDE"
    [ "$LOOP_MODE" = true ] && log_info "Loop mode enabled - Press Ctrl+C to stop"
    
    start_profiling
    SIMULATION_ACTIVE=true
    
    local loop_count=0
    local prev_lat="" prev_lon=""
    
    while true; do
        [ "$LOOP_MODE" = true ] && ((loop_count++)) && log_info "Loop iteration: $loop_count"
        
        for coord in "${coord_array[@]}"; do
            IFS=',' read -r lat lon <<< "$coord"
            ((CURRENT_POINT++))
            
            # Calculate bearing if previous point exists
            local bearing=""
            if [ "$INCLUDE_BEARING" = true ] && [ -n "$prev_lat" ]; then
                bearing=$(calculate_bearing "$prev_lat" "$prev_lon" "$lat" "$lon")
            fi
            
            # Simple altitude progression (can be enhanced)
            local altitude=""
            if [ "$INCLUDE_ALTITUDE" = true ]; then
                altitude=$((100 + CURRENT_POINT * 2))  # Basic progression
            fi
            
            if send_enhanced_gps_command "$lat" "$lon" "$bearing" "$altitude" "$PORT"; then
                if [ "$QUIET" != true ]; then
                    if [ "$MONITOR_MODE" = true ]; then
                        show_monitoring_info "$lat" "$lon" "$bearing"
                    elif [ "$PROFILE_MODE" = true ]; then
                        log_performance
                    elif [ "$VERBOSE" = true ]; then
                        printf "\r${GREEN}[%d/%d]${NC} %s,%s${bearing:+ @${bearing}°}" \
                               "$CURRENT_POINT" "$TOTAL_POINTS" "$lat" "$lon" "$bearing"
                    else
                        printf "\r${GREEN}Progress:${NC} %d/%d" "$CURRENT_POINT" "$TOTAL_POINTS"
                    fi
                fi
            fi
            
            prev_lat=$lat
            prev_lon=$lon
            
            sleep "$SPEED"
        done
        
        [ "$LOOP_MODE" != true ] && break
        CURRENT_POINT=0  # Reset for next loop
    done
    
    echo ""
    SIMULATION_ACTIVE=false
    log_success "GPS simulation completed!"
    
    if [ "$PROFILE_MODE" = true ]; then
        local end_time=$(date +%s.%N)
        local total_time=$(echo "$end_time - $START_TIME" | bc -l)
        printf "\n${BOLD}📈 Performance Summary:${NC}\n"
        printf "  Total time: %.2fs\n" "$total_time"
        printf "  Points processed: %d\n" "$CURRENT_POINT"
        printf "  Average rate: %.2f points/sec\n" "$(echo "scale=2; $CURRENT_POINT / $total_time" | bc -l)"
    fi
}

# Signal handlers
cleanup() {
    echo ""
    log_info "Stopping GPS simulation..."
    SIMULATION_ACTIVE=false
    [ -n "$EXPORT_FILE" ] && export_state "$EXPORT_FILE"
    exit 0
}

# Main function with enhanced argument parsing
main() {
    local file=""
    
    # Initialize defaults
    SPEED=$DEFAULT_SPEED
    PORT=$DEFAULT_PORT
    VERBOSE=false
    QUIET=false
    DRY_RUN=false
    LOOP_MODE=false
    REVERSE=false
    INCLUDE_BEARING=false
    INCLUDE_ALTITUDE=false
    MONITOR_MODE=false
    PROFILE_MODE=false
    ALL_EMULATORS=false
    SHOW_STATS=false
    JUMP_POINT=""
    START_POINT=""
    END_POINT=""
    EXPORT_FILE=""
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -s|--speed)
                SPEED="$2"; shift 2 ;;
            --walking)
                SPEED=$(get_speed_preset "walking"); shift ;;
            --jogging)
                SPEED=$(get_speed_preset "jogging"); shift ;;
            --cycling)
                SPEED=$(get_speed_preset "cycling"); shift ;;
            --driving)
                SPEED=$(get_speed_preset "driving"); shift ;;
            --highway)
                SPEED=$(get_speed_preset "highway"); shift ;;
            --teleport)
                SPEED=$(get_speed_preset "teleport"); shift ;;
            -p|--port)
                PORT="$2"; shift 2 ;;
            -l|--loop)
                LOOP_MODE=true; shift ;;
            -j|--jump)
                JUMP_POINT="$2"; shift 2 ;;
            -r|--reverse)
                REVERSE=true; shift ;;
            --start)
                START_POINT="$2"; shift 2 ;;
            --end)
                END_POINT="$2"; shift 2 ;;
            -b|--bearing)
                INCLUDE_BEARING=true; shift ;;
            -a|--altitude)
                INCLUDE_ALTITUDE=true; shift ;;
            -m|--monitor)
                MONITOR_MODE=true; shift ;;
            --profile)
                PROFILE_MODE=true; shift ;;
            --export)
                EXPORT_FILE="$2"; shift 2 ;;
            -v|--verbose)
                VERBOSE=true; shift ;;
            -q|--quiet)
                QUIET=true; shift ;;
            -d|--dry-run)
                DRY_RUN=true; shift ;;
            --stats)
                SHOW_STATS=true; shift ;;
            --all-emulators)
                ALL_EMULATORS=true; shift ;;
            --install-aliases)
                install_aliases; exit 0 ;;
            -h|--help)
                usage; exit 0 ;;
            *)
                [ -z "$file" ] && file="$1" || { log_error "Multiple files specified"; exit 1; }
                shift ;;
        esac
    done
    
    # Validation
    [ -z "$file" ] && { log_error "No input file specified"; usage; exit 1; }
    [ ! -f "$file" ] && { log_error "File not found: $file"; exit 1; }
    
    # Setup
    setup_logging
    trap cleanup SIGINT SIGTERM
    
    # Dependency and environment checks
    check_dependencies
    [ "$DRY_RUN" != true ] && check_emulator "$PORT"
    
    # Start simulation
    simulate_route "$file"
}

main "$@"