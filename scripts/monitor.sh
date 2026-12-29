# server health monitoring 

set -u

# Project configuration
PROJECT_NAME="DataDrop"
CPU_THRESHOLD="${CPU_THRESHOLD:-85}"
MEMORY_THRESHOLD="${MEMORY_THRESHOLD:-85}"
DISK_THRESHOLD="${DISK_THRESHOLD:-85}"

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

LOG_DIR="$BASE_DIR/logs"
REPORT_DIR="$BASE_DIR/reports"

mkdir -p "$LOG_DIR" "$REPORT_DIR"

LOG_FILE="$LOG_DIR/monitor.log"
TIMESTAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
REPORT_FILE="$REPORT_DIR/health_${TIMESTAMP}.txt"

OS="$(uname -s)"
HOST="$(hostname)"
ERROR_COUNT=0

# Check required commands

check_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "ERROR: Required command '$1' is missing." >&2
        return 1
    fi
}

for cmd in awk df ps sort head date hostname uname; do
    if ! check_command "$cmd"; then
        exit 1
    fi
done

# Get CPU usage


get_cpu_usage() {
    if [[ "$OS" == "Linux" ]]; then

        local first second
        local total1 idle1 total2 idle2

        first=$(awk '/^cpu / {
            print $2+$3+$4+$5+$6+$7+$8+$9, $5
        }' /proc/stat)

        sleep 1

        second=$(awk '/^cpu / {
            print $2+$3+$4+$5+$6+$7+$8+$9, $5
        }' /proc/stat)

        read -r total1 idle1 <<< "$first"
        read -r total2 idle2 <<< "$second"

        local total_diff=$((total2-total1))
        local idle_diff=$((idle2-idle1))

        if (( total_diff > 0 )); then
            echo $(((total_diff-idle_diff)*100/total_diff))
        else
            echo 0
        fi

    elif [[ "$OS" == "Darwin" ]]; then

        top -l 2 -n 0 | awk '
            /CPU usage/ {line=$0}
            END {
                if (match(line, /[0-9.]+% idle/)) {
                    idle=substr(line,RSTART,RLENGTH)
                    sub(/% idle/, "", idle)
                    printf "%.0f\n", 100-idle
                } else {
                    print 0
                }
            }'

    else
        echo 0
    fi
}


# Get memory usage

get_memory_usage() {
    if [[ "$OS" == "Linux" ]]; then

        free | awk '/^Mem:/ {
            if ($2 > 0) {
                printf "%.0f\n", ($2-$7)/$2*100
            } else {
                print 0
            }
        }'

    elif [[ "$OS" == "Darwin" ]]; then

        local total_memory page_size

        total_memory=$(sysctl -n hw.memsize)
        page_size=$(pagesize)

        vm_stat | awk -v total="$total_memory" -v page="$page_size" '
            /Pages active/ {active=$3}
            /Pages wired down/ {wired=$4}
            /Pages occupied by compressor/ {compressed=$5}
            END {
                gsub(/\./, "", active)
                gsub(/\./, "", wired)
                gsub(/\./, "", compressed)

                used=(active+wired+compressed)*page

                if (total > 0) {
                    printf "%.0f\n", used/total*100
                } else {
                    print 0
                }
            }'

    else
        echo 0
    fi
}

# Get disk usage

get_disk_usage() {
    df -P / | awk 'NR==2 {
        gsub("%", "", $5)
        print $5
    }'
}

# Get uptime

get_uptime() {
    uptime
}

# Get top 5 processes

get_top_processes() {
    ps -Ao pid,comm,%cpu,%mem | sort -k3 -nr | head -6
}

# Validate metric values

validate_metric() {
    local value="$1"
    local metric="$2"

    if [[ ! "$value" =~ ^[0-9]+$ ]] || (( value > 100 )); then
        echo "ERROR: Invalid $metric value: $value" >&2
        return 1
    fi
}

# Collect metrics

CPU=$(get_cpu_usage) || exit 1
MEMORY=$(get_memory_usage) || exit 1
DISK=$(get_disk_usage) || exit 1
UPTIME=$(get_uptime) || exit 1
PROCESSES=$(get_top_processes) || exit 1

validate_metric "$CPU" "CPU" || exit 1
validate_metric "$MEMORY" "Memory" || exit 1
validate_metric "$DISK" "Disk" || exit 1

# Determine system health

STATUS="HEALTHY"

if (( CPU >= CPU_THRESHOLD )); then
    STATUS="WARNING"
    ERROR_COUNT=$((ERROR_COUNT+1))
fi

if (( MEMORY >= MEMORY_THRESHOLD )); then
    STATUS="WARNING"
    ERROR_COUNT=$((ERROR_COUNT+1))
fi

if (( DISK >= DISK_THRESHOLD )); then
    STATUS="WARNING"
    ERROR_COUNT=$((ERROR_COUNT+1))
fi

# Generate report

{
    echo "=========================================="
    echo "          DATADROP HEALTH REPORT"
    echo "=========================================="
    echo ""
    echo "Project: $PROJECT_NAME"
    echo "Hostname: $HOST"
    echo "Operating System: $OS"
    echo "Generated: $(date)"
    echo ""
    echo "--------------- METRICS -----------------"
    echo "CPU Usage:       ${CPU}%"
    echo "Memory Usage:    ${MEMORY}%"
    echo "Disk Usage:      ${DISK}%"
    echo "Uptime:          $UPTIME"
    echo ""
    echo "-------------- THRESHOLDS ---------------"
    echo "CPU Threshold:    ${CPU_THRESHOLD}%"
    echo "Memory Threshold: ${MEMORY_THRESHOLD}%"
    echo "Disk Threshold:   ${DISK_THRESHOLD}%"
    echo ""
    echo "--------------- PROCESSES ---------------"
    echo "$PROCESSES"
    echo ""
    echo "--------------- HEALTH STATUS -----------"
    echo "System Status: $STATUS"
    echo "Warning Count: $ERROR_COUNT"
    echo ""
    echo "=========================================="

} > "$REPORT_FILE" || {
    echo "ERROR: Could not create report." >&2
    exit 1
}

# Save monitoring log

echo "$(date '+%Y-%m-%d %H:%M:%S') | HOST=$HOST | OS=$OS | CPU=$CPU% | MEMORY=$MEMORY% | DISK=$DISK% | STATUS=$STATUS" >> "$LOG_FILE" || {
    echo "ERROR: Could not write monitoring log." >&2
    exit 1
}

# Display results

cat "$REPORT_FILE"

echo ""
echo "Report saved: $REPORT_FILE"
echo "Log saved: $LOG_FILE"

if [[ "$STATUS" == "WARNING" ]]; then
    exit 2
fi

exit 0
