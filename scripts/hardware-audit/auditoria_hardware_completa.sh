#!/bin/bash
# Script para obtener información de hardware del equipo en Linux

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m' # Sin color

# Función para mostrar errores
show_error() {
    echo -e "${RED}ERROR: $1${NC}" >&2
}

# Función para mostrar advertencias
show_warning() {
    echo -e "${YELLOW}ADVERTENCIA: $1${NC}" >&2
}

# Función para mostrar información
show_info() {
    echo -e "${CYAN}$1${NC}"
}

# Función para verificar si el comando existe
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Función para formatear el tamaño en GB
format_size() {
    local size=$1
    if [ -z "$size" ] || [ "$size" -eq 0 ]; then
        echo "0 GB"
    else
        echo "$(awk "BEGIN {printf \"%.2f\", $size / 1024 / 1024 / 1024}") GB"
    fi
}

# Función para convertir bytes a MB/s
convert_to_mbspeed() {
    local bytes=$1
    local seconds=$2
    if [ -z "$bytes" ] || [ -z "$seconds" ] || [ "$(awk "BEGIN {print ($seconds == 0)}")" = "1" ]; then
        echo "0.00"
    else
        echo "$(awk "BEGIN {printf \"%.2f\", ($bytes / 1048576) / $seconds}")"
    fi
}

# Función para convertir bytes a Mbps
convert_to_mbps() {
    local bytes=$1
    local seconds=$2
    if [ -z "$bytes" ] || [ -z "$seconds" ] || [ "$(awk "BEGIN {print ($seconds == 0)}")" = "1" ]; then
        echo "0.00"
    else
        awk "BEGIN {printf \"%.2f\", ($bytes * 8 / 1048576) / $seconds}"
    fi
}

# Verificar dependencias críticas
check_dependencies() {
    local missing_deps=()
    
    if ! command_exists "lscpu"; then missing_deps+=("util-linux"); fi
    if ! command_exists "free"; then missing_deps+=("procps"); fi
    if ! command_exists "lsblk"; then missing_deps+=("util-linux"); fi
    if ! command_exists "ping"; then missing_deps+=("iputils-ping"); fi
    if ! command_exists "curl"; then missing_deps+=("curl"); fi
    
    if [ ${#missing_deps[@]} -gt 0 ]; then
        show_error "Faltan dependencias: ${missing_deps[*]}"
        echo "Instala con: sudo apt update && sudo apt install ${missing_deps[*]}"
        exit 1
    fi
}

# Encabezado del informe
print_header() {
    echo -e "${GREEN}===== Informe de hardware del equipo =====${NC}"
    echo -e "${GREEN}Fecha: $(date)${NC}"
    echo -e "${GREEN}Usuario: $(whoami)${NC}"
    echo -e "${GREEN}Hostname: $(hostname)${NC}"
    echo -e "${GREEN}=======================================${NC}"
    echo ""
}

# Información del SO
get_os_info() {
    echo -e "${CYAN}Sistema Operativo:${NC}"
    
    local os_name=""
    local os_version=""
    local os_arch=""
    
    # Intentar múltiples métodos para obtener información del SO
    if command_exists "lsb_release"; then
        os_name=$(lsb_release -d 2>/dev/null | cut -f2- || echo "Desconocido")
    elif [ -f "/etc/os-release" ]; then
        os_name=$(grep "PRETTY_NAME" /etc/os-release | cut -d'"' -f2 || echo "Desconocido")
    else
        os_name="Desconocido"
    fi
    
    os_version=$(uname -r 2>/dev/null || echo "Desconocido")
    os_arch=$(uname -m 2>/dev/null || echo "Desconocido")
    
    echo "  Nombre: $os_name"
    echo "  Versión del Kernel: $os_version"
    echo "  Arquitectura: $os_arch"
    echo ""
}

# Información del procesador
get_cpu_info() {
    echo -e "${CYAN}Procesador:${NC}"
    
    if ! command_exists "lscpu"; then
        show_error "lscpu no disponible"
        return 1
    fi
    
    # Extracción de información de CPU
    local cpu_name=$(lscpu 2>/dev/null | grep "Model name" | cut -d':' -f2- | sed 's/^[ \t]*//' | sed 's/[ \t]*$//')
    local cpu_cores=$(lscpu 2>/dev/null | grep "^CPU(s):" | awk -F: '{print $2}' | xargs)
    local cpu_threads_per_core=$(lscpu 2>/dev/null | grep "^Thread(s) per core:" | awk -F: '{print $2}' | xargs)
    local cpu_sockets=$(lscpu 2>/dev/null | grep "^Socket(s):" | awk -F: '{print $2}' | xargs)
    local cpu_cores_per_socket=$(lscpu 2>/dev/null | grep "^Core(s) per socket:" | awk -F: '{print $2}' | xargs)
    
    # Obtener velocidad de múltiples formas
    local cpu_speed=""
    # Método 1: CPU MHz actual
    cpu_speed=$(lscpu 2>/dev/null | grep "CPU MHz" | head -1 | awk -F: '{print $2}' | xargs | cut -d'.' -f1)
    
    # Método 2: Si no hay MHz actual, usar CPU max MHz
    if [ -z "$cpu_speed" ] || [ "$cpu_speed" = "0" ]; then
        cpu_speed=$(lscpu 2>/dev/null | grep "CPU max MHz" | awk -F: '{print $2}' | xargs | cut -d'.' -f1)
    fi
    
    # Método 3: Si aún no hay velocidad, extraer de Model name
    if [ -z "$cpu_speed" ] || [ "$cpu_speed" = "0" ]; then
        cpu_speed=$(echo "$cpu_name" | grep -oE '[0-9]+\.[0-9]+GHz' | sed 's/GHz//' | awk '{printf "%.0f", $1 * 1000}')
        if [ -n "$cpu_speed" ]; then
            cpu_speed="${cpu_speed} (extraída del modelo)"
        fi
    fi
    
    cpu_name=$(echo "$cpu_name" | sed 's/Intel(R) Core(TM) i7-14700K Intel(R) Core(TM) i7-14700K/Intel(R) Core(TM) i7-14700K/g')
    cpu_name=$(echo "$cpu_name" | sed 's/To Be Filled By O\.E\.M\.//g' | sed 's/CPU @.*//g' | xargs)
    
    # Calcular núcleos reales vs hilos
    local physical_cores=$((cpu_sockets * cpu_cores_per_socket))
    local logical_cores=$cpu_cores
    
    echo "  Nombre: $cpu_name"
    echo "  Núcleos físicos: $physical_cores"
    echo "  Núcleos lógicos (con HT): $logical_cores"
    echo "  Hilos por núcleo: $cpu_threads_per_core"
    echo "  Sockets: $cpu_sockets"
    if [ -n "$cpu_speed" ] && [ "$cpu_speed" != "0" ]; then
        echo "  Velocidad: $cpu_speed MHz"
    else
        echo "  Velocidad: No disponible"
    fi
    echo ""
}

# Información de memoria RAM
get_memory_info() {
    echo -e "${CYAN}Memoria RAM:${NC}"
    
    if ! command_exists "free"; then
        show_error "Comando 'free' no disponible"
        return 1
    fi
    
    local total_memory=$(free -b 2>/dev/null | grep Mem | awk '{print $2}' || echo "0")
    local used_memory=$(free -b 2>/dev/null | grep Mem | awk '{print $3}' || echo "0")
    local available_memory=$(free -b 2>/dev/null | grep Mem | awk '{print $7}' || echo "0")
    
    echo "  Total: $(format_size $total_memory)"
    echo "  Usado: $(format_size $used_memory)"
    echo "  Disponible: $(format_size $available_memory)"
    
    # Información detallada de módulos RAM
    echo "  Detalles de módulos:"
    
    # Método 1: dmidecode (requiere root)
    if command_exists "dmidecode" && [ "$(id -u)" -eq 0 ]; then
        local module_info=$(dmidecode -t memory 2>/dev/null | grep -E "Size:|Speed:" | grep -v "No Module Installed" | grep -v "Not Specified" | grep -v "Unknown")
        if [ -n "$module_info" ]; then
            echo "$module_info" | while IFS= read -r line; do
                if [[ $line =~ "Size:" ]]; then
                    local size=$(echo "$line" | awk -F: '{print $2}' | xargs)
                    if [[ $size != "No Module Installed" ]] && [[ $size != *"Not Specified"* ]] && [[ $size != "Unknown" ]]; then
                        echo -n "    Módulo: $size"
                    fi
                elif [[ $line =~ "Speed:" ]]; then
                    local speed=$(echo "$line" | awk -F: '{print $2}' | xargs)
                    if [[ $speed != "Unknown" ]] && [[ $speed != *"Not Specified"* ]]; then
                        echo " @ $speed"
                    else
                        echo ""
                    fi
                fi
            done
        else
            echo "    No se pudo obtener información de módulos"
        fi
    else
        echo "    Se requieren permisos de root para información detallada"
        echo "    Ejecuta: sudo dmidecode -t memory"
        
        # Información básica alternativa
        local mem_info=$(cat /proc/meminfo 2>/dev/null | grep MemTotal | awk '{print $2}')
        if [ -n "$mem_info" ]; then
            echo "    Memoria total del sistema: $(($mem_info / 1024)) MB"
        fi
    fi
    
    echo ""
}

# Función de almacenamiento

get_complete_storage_info() {
    echo -e "${CYAN}=== INFORMACIÓN COMPLETA DE ALMACENAMIENTO ===${NC}"
    
    # 1. Información general de discos físicos
    echo -e "${BLUE}1. Discos físicos:${NC}"
    if command_exists "lsblk"; then
        lsblk -d -o NAME,MODEL,SIZE,TYPE,VENDOR 2>/dev/null | grep -E "(NAME|disk)" | while read -r line; do
            if [[ $line == *"NAME"* ]]; then
                echo "  $line"
            elif [[ $line == *"disk"* ]]; then
                echo "  $line"
            fi
        done
    fi
    echo ""
    
    # 2. Árbol completo de particiones
    echo -e "${BLUE}2. Árbol de particiones y montajes:${NC}"
    if command_exists "lsblk"; then
        lsblk -f 2>/dev/null | while read -r line; do
            echo "  $line"
        done
    fi
    echo ""
    
    # 3. Información detallada por dispositivo (incluyendo seriales) - VERSIÓN COMPLETA
    echo -e "${BLUE}3. Información detallada por dispositivo:${NC}"
    
    # Obtener lista de dispositivos de almacenamiento
    local storage_devices=()
    if [ -d /sys/block ]; then
        for device in /sys/block/*; do
            local dev_name=$(basename "$device")
            # Filtrar solo discos reales
            if [[ "$dev_name" =~ ^(sd[a-z]|hd[a-z]|nvme[0-9]n[0-9]|vd[a-z]|mmcblk[0-9])$ ]]; then
                storage_devices+=("$dev_name")
            fi
        done
    fi
    
    for device in "${storage_devices[@]}"; do
        echo "  ┌─ DISCO: /dev/$device"
        
        # Información básica del disco
        local size=$(lsblk -d -n -o SIZE "/dev/$device" 2>/dev/null || echo "Desconocido")
        local model=$(lsblk -d -n -o MODEL "/dev/$device" 2>/dev/null || echo "Desconocido")
        echo "  │  Tamaño: $size"
        echo "  │  Modelo: $model"
        
        # Verificar tipo (SSD/HDD)
        local rotation=$(cat "/sys/block/$device/queue/rotational" 2>/dev/null)
        if [ "$rotation" = "0" ]; then
            echo -e "  │  Tipo: ${GREEN}SSD${NC}"
        elif [ "$rotation" = "1" ]; then
            echo -e "  │  Tipo: ${YELLOW}HDD${NC}"
        else
            echo "  │  Tipo: Desconocido"
        fi
        
        # Serial con múltiples métodos
        local serial_found=false
        
        # Método 1: smartctl (el más confiable)
        if command_exists "smartctl"; then
            local serial_smart=$(smartctl -i "/dev/$device" 2>/dev/null | grep -i "serial number" | awk -F: '{print $2}' | xargs)
            if [ -n "$serial_smart" ] && [ "$serial_smart" != "Not Available" ] && [ "$serial_smart" != "Unavailable" ]; then
                echo "  │  Serial: $serial_smart"
                serial_found=true
            fi
        fi
        
        # Método 2: udevadm
        if [ "$serial_found" = false ] && command_exists "udevadm"; then
            local serial_udev=$(udevadm info --query=property --name="/dev/$device" 2>/dev/null | grep "ID_SERIAL_SHORT" | cut -d'=' -f2)
            if [ -n "$serial_udev" ]; then
                echo "  │  Serial: $serial_udev"
                serial_found=true
            fi
        fi
        
        # Método 3: hdparm
        if [ "$serial_found" = false ] && command_exists "hdparm"; then
            local serial_hdparm=$(hdparm -I "/dev/$device" 2>/dev/null | grep -i "serial number" | awk -F: '{print $2}' | xargs)
            if [ -n "$serial_hdparm" ] && [ "$serial_hdparm" != "not specified" ]; then
                echo "  │  Serial: $serial_hdparm"
                serial_found=true
            fi
        fi
        
        # Método 4: lshw (si tenemos permisos root)
        if [ "$serial_found" = false ] && command_exists "lshw" && [ "$(id -u)" -eq 0 ]; then
            local serial_lshw=$(lshw -class disk 2>/dev/null | grep -A 20 "/dev/$device" | grep -i "serial:" | awk -F: '{print $2}' | xargs | head -1)
            if [ -n "$serial_lshw" ]; then
                echo "  │  Serial: $serial_lshw"
                serial_found=true
            fi
        fi
        
        # Método 5: /sys/block
        if [ "$serial_found" = false ] && [ -r "/sys/block/$device/device/serial" ]; then
            local serial_sys=$(cat "/sys/block/$device/device/serial" 2>/dev/null | xargs)
            if [ -n "$serial_sys" ]; then
                echo "  │  Serial: $serial_sys"
                serial_found=true
            fi
        fi
        
        if [ "$serial_found" = false ]; then
            echo -e "  │  Serial: ${YELLOW}No disponible${NC}"
        fi
        
        # Estado de salud (SMART)
        if command_exists "smartctl"; then
            local health=$(smartctl -H "/dev/$device" 2>/dev/null | grep -i "overall-health" | awk -F: '{print $2}' | xargs)
            if [ -n "$health" ]; then
                if [[ "$health" == *"PASSED"* ]]; then
                    echo -e "  │  Salud SMART: ${GREEN}$health${NC}"
                else
                    echo -e "  │  Salud SMART: ${RED}$health${NC}"
                fi
            fi
            
            # Temperatura
            local temp=$(smartctl -A "/dev/$device" 2>/dev/null | grep -i temperature | awk '{print $10}' | head -1)
            if [ -n "$temp" ] && [[ "$temp" =~ ^[0-9]+$ ]]; then
                if [ "$temp" -lt 45 ]; then
                    echo -e "  │  Temperatura: ${GREEN}${temp}°C${NC}"
                elif [ "$temp" -lt 65 ]; then
                    echo -e "  │  Temperatura: ${YELLOW}${temp}°C${NC}"
                else
                    echo -e "  │  Temperatura: ${RED}${temp}°C${NC}"
                fi
            fi
            
            # Horas de uso
            local power_on_hours=$(smartctl -A "/dev/$device" 2>/dev/null | grep -i "power_on_hours" | awk '{print $10}')
            if [ -n "$power_on_hours" ] && [[ "$power_on_hours" =~ ^[0-9]+$ ]]; then
                local days=$((power_on_hours / 24))
                echo "  │  Horas de uso: $power_on_hours ($days días)"
            fi
        fi
        
        # Particiones del disco
        echo "  │"
        echo "  └─ PARTICIONES:"
        
        local partitions=$(lsblk -n -o NAME "/dev/$device" 2>/dev/null | grep -v "^$device$")
        if [ -n "$partitions" ]; then
            echo "$partitions" | while read -r partition; do
                if [ -n "$partition" ]; then
                    local part_size=$(lsblk -n -o SIZE "/dev/$partition" 2>/dev/null || echo "?")
                    local part_fstype=$(lsblk -n -o FSTYPE "/dev/$partition" 2>/dev/null || echo "sin formato")
                    local part_mountpoint=$(lsblk -n -o MOUNTPOINT "/dev/$partition" 2>/dev/null || echo "no montado")
                    local part_label=$(lsblk -n -o LABEL "/dev/$partition" 2>/dev/null || echo "sin etiqueta")
                    local part_uuid=$(lsblk -n -o UUID "/dev/$partition" 2>/dev/null || echo "sin UUID")
                    
                    echo "     ├─ /dev/$partition"
                    echo "     │  Tamaño: $part_size"
                    echo "     │  Sistema de archivos: $part_fstype"
                    echo "     │  Etiqueta: $part_label"
                    echo "     │  UUID: ${part_uuid:0:8}..."
                    echo "     │  Punto de montaje: $part_mountpoint"
                    
                    # Si está montado, mostrar uso de espacio
                    if [ "$part_mountpoint" != "no montado" ] && [ -n "$part_mountpoint" ]; then
                        local usage=$(df -h "/dev/$partition" 2>/dev/null | tail -1)
                        if [ -n "$usage" ]; then
                            local used=$(echo "$usage" | awk '{print $3}')
                            local available=$(echo "$usage" | awk '{print $4}')
                            local percent=$(echo "$usage" | awk '{print $5}')
                            
                            echo "     │  Usado: $used"
                            echo "     │  Disponible: $available"
                            
                            # Colorear según el porcentaje de uso
                            local percent_num=$(echo "$percent" | sed 's/%//')
                            if [ "$percent_num" -lt 80 ]; then
                                echo -e "     │  Uso: ${GREEN}$percent${NC}"
                            elif [ "$percent_num" -lt 90 ]; then
                                echo -e "     │  Uso: ${YELLOW}$percent${NC}"
                            else
                                echo -e "     │  Uso: ${RED}$percent${NC}"
                            fi
                        fi
                    fi
                    echo "     │"
                fi
            done
        else
            echo "     └─ Sin particiones"
        fi
        echo ""
    done
    
    # 4. Resumen de uso de espacio por punto de montaje
    echo -e "${BLUE}4. Resumen de uso de espacio:${NC}"
    if command_exists "df"; then
        echo "  Punto de Montaje    Tamaño  Usado  Disp  Uso%"
        echo "  ──────────────────  ──────  ─────  ────  ────"
        df -h 2>/dev/null | grep -E "^/dev/" | while read -r line; do
            local filesystem=$(echo "$line" | awk '{print $1}')
            local size=$(echo "$line" | awk '{print $2}')
            local used=$(echo "$line" | awk '{print $3}')
            local avail=$(echo "$line" | awk '{print $4}')
            local percent=$(echo "$line" | awk '{print $5}')
            local mountpoint=$(echo "$line" | awk '{print $6}')
            
            # Formatear la salida
            printf "  %-18s  %6s  %5s  %4s  " "$mountpoint" "$size" "$used" "$avail"
            
            # Colorear el porcentaje
            local percent_num=$(echo "$percent" | sed 's/%//')
            if [ "$percent_num" -lt 80 ]; then
                echo -e "${GREEN}$percent${NC}"
            elif [ "$percent_num" -lt 90 ]; then
                echo -e "${YELLOW}$percent${NC}"
            else
                echo -e "${RED}$percent${NC}"
            fi
        done
    fi
    echo ""
    
    # 5. Información de SWAP
    echo -e "${BLUE}5. Memoria de intercambio (SWAP):${NC}"
    if command_exists "swapon"; then
        local swap_info=$(swapon --show 2>/dev/null)
        if [ -n "$swap_info" ]; then
            echo "  $swap_info" | while read -r line; do
                echo "  $line"
            done
        else
            echo -e "  ${YELLOW}No hay SWAP configurado${NC}"
        fi
    fi
    
    # Mostrar uso actual de SWAP
    local swap_total=$(free -h 2>/dev/null | grep Swap | awk '{print $2}')
    local swap_used=$(free -h 2>/dev/null | grep Swap | awk '{print $3}')
    local swap_free=$(free -h 2>/dev/null | grep Swap | awk '{print $4}')
    
    if [ "$swap_total" != "0B" ] && [ -n "$swap_total" ]; then
        echo "  Total SWAP: $swap_total"
        echo "  SWAP usado: $swap_used"
        echo "  SWAP libre: $swap_free"
    fi
    echo ""
    
    # 6. Verificar herramientas y permisos
    echo -e "${BLUE}6. Estado de herramientas de análisis:${NC}"
    local missing_tools=()
    
    if ! command_exists "smartctl"; then missing_tools+=("smartmontools"); fi
    if ! command_exists "hdparm"; then missing_tools+=("hdparm"); fi
    if ! command_exists "lshw"; then missing_tools+=("lshw"); fi
    
    if [ ${#missing_tools[@]} -gt 0 ]; then
        show_warning "Para información más completa, instala: sudo apt install ${missing_tools[*]}"
    else
        echo -e "  ${GREEN}✓ Todas las herramientas de análisis están disponibles${NC}"
    fi
    
    if [ "$(id -u)" -eq 0 ]; then
        echo -e "  ${GREEN}✓ Ejecutándose con permisos de administrador${NC}"
    else
        show_warning "Algunos datos requieren permisos de root"
    fi
    
    echo ""
}


# Información de tarjetas de red
get_network_info() {
    echo -e "${CYAN}Tarjetas de red:${NC}"
    
    if ! command_exists "ip"; then
        show_error "Comando 'ip' no disponible"
        return 1
    fi
    
    ip link show 2>/dev/null | grep -E "^[0-9]+:" | while read -r line; do
        local iface=$(echo $line | cut -d':' -f2 | xargs)
        local state=$(echo $line | grep -o "state [A-Z]*" | cut -d' ' -f2 || echo "DESCONOCIDO")
        
        if [[ "$iface" == "lo" ]]; then
            continue
        fi
        
        echo "  Interfaz: $iface"
        echo "  Estado: $state"
        
        local mac=$(ip link show "$iface" 2>/dev/null | grep "link/ether" | awk '{print $2}' || echo "No disponible")
        echo "  MAC: $mac"
        
        local ip_addr=$(ip addr show "$iface" 2>/dev/null | grep "inet " | awk '{print $2}' | cut -d'/' -f1 || echo "No asignada")
        echo "  IP: $ip_addr"
        
        echo ""
    done
}

# Test de velocidad de disco
test_disk_speed() {
    echo -e "${GREEN}===== Test de velocidad de disco =====${NC}"
    
    local test_file="/tmp/DiskTest_$$.dat"
    local file_size_mb=100
    local buffer_size_kb=1024
    
    local available_space=$(df /tmp 2>/dev/null | tail -1 | awk '{print $4}' || echo "0")
    local required_space=$((file_size_mb * 1024))
    
    if [ "$available_space" -lt "$required_space" ]; then
        show_error "Espacio insuficiente en /tmp para la prueba"
        return 1
    fi
    
    echo "Iniciando prueba de escritura..."
    local start_time=$(date +%s.%N)
    
    if dd if=/dev/zero of="$test_file" bs=${buffer_size_kb}k count=$((file_size_mb*1024/buffer_size_kb)) conv=fdatasync 2>/dev/null; then
        local end_time=$(date +%s.%N)
        local write_time=$(awk "BEGIN {printf \"%.2f\", $end_time - $start_time}")
        local write_speed=$(convert_to_mbspeed $((file_size_mb * 1048576)) $write_time)
        
        echo "Iniciando prueba de lectura..."
        start_time=$(date +%s.%N)
        
        if dd if="$test_file" of=/dev/null bs=${buffer_size_kb}k 2>/dev/null; then
            end_time=$(date +%s.%N)
            local read_time=$(awk "BEGIN {printf \"%.2f\", $end_time - $start_time}")
            local read_speed=$(convert_to_mbspeed $((file_size_mb * 1048576)) $read_time)
            
            echo -e "\n${GREEN}Resultados de la prueba de disco:${NC}"
            echo "----------------------------"
            echo "Tamaño del archivo: $file_size_mb MB"
            echo "Tiempo de escritura: $write_time segundos"
            echo "Velocidad de escritura: $write_speed MB/s"
            echo "Tiempo de lectura: $read_time segundos"
            echo "Velocidad de lectura: $read_speed MB/s"
            echo "----------------------------"
        else
            show_error "Fallo en la prueba de lectura"
        fi
    else
        show_error "Fallo en la prueba de escritura"
    fi
    
    rm -f "$test_file" 2>/dev/null
}

# Monitor de rendimiento
monitor_performance() {
    local duration_seconds=30
    local interval_seconds=2
    local cpu_samples=()
    local ram_samples=()
    local start_time=$(date +%s)
    
    echo -e "\n${GREEN}=== Monitoreando rendimiento durante $duration_seconds segundos ===${NC}"
    
    while [ $(date +%s) -lt $((start_time + duration_seconds)) ]; do
        local cpu=$(top -bn1 2>/dev/null | grep "%Cpu(s)" | awk '{print $2}' | sed 's/%us,//' || echo "0")
        if [[ "$cpu" =~ ^[0-9]+\.?[0-9]*$ ]]; then
            cpu_samples+=($cpu)
        fi
        
        local total_memory=$(free -k 2>/dev/null | grep Mem | awk '{print $2}' || echo "1")
        local used_memory=$(free -k 2>/dev/null | grep Mem | awk '{print $3}' || echo "0")
        local used_memory_percent=$(awk "BEGIN {printf \"%.2f\", ($used_memory / $total_memory) * 100}")
        
        if [[ "$used_memory_percent" =~ ^[0-9]+\.?[0-9]*$ ]]; then
            ram_samples+=($used_memory_percent)
        fi
        
        echo -ne "\rCPU: ${cpu}% | RAM: ${used_memory_percent}%        "
        sleep $interval_seconds
    done
    echo ""
    
    if [ ${#cpu_samples[@]} -gt 0 ]; then
        local cpu_avg=$(printf '%s\n' "${cpu_samples[@]}" | awk '{sum+=$1; count++} END {printf "%.2f", sum/count}')
        local cpu_max=$(printf '%s\n' "${cpu_samples[@]}" | sort -nr | head -1)
        local cpu_min=$(printf '%s\n' "${cpu_samples[@]}" | sort -n | head -1)
        
        echo -e "\n${GREEN}=== Resultados del monitoreo CPU ===${NC}"
        echo "Uso Promedio CPU: $cpu_avg%"
        echo "Uso Mínimo CPU: $cpu_min%"
        echo "Pico Máximo CPU: $cpu_max%"
    fi
    
    if [ ${#ram_samples[@]} -gt 0 ]; then
        local ram_avg=$(printf '%s\n' "${ram_samples[@]}" | awk '{sum+=$1; count++} END {printf "%.2f", sum/count}')
        local ram_max=$(printf '%s\n' "${ram_samples[@]}" | sort -nr | head -1)
        local ram_min=$(printf '%s\n' "${ram_samples[@]}" | sort -n | head -1)
        
        echo -e "\n${GREEN}=== Resultados del monitoreo RAM ===${NC}"
        echo "Uso Promedio RAM: $ram_avg%"
        echo "Uso Mínimo RAM: $ram_min%"
        echo "Pico Máximo RAM: $ram_max%"
    fi
}

# Test de red
test_network_performance() {
    echo -e "\n${GREEN}===== Test de rendimiento de red =====${NC}"
    
    local ping_host="8.8.8.8"
    local backup_ping_host="1.1.1.1"
    
    # URLs funcionales
    local download_urls=(
        "https://speed.cloudflare.com/__down?bytes=25000000"
        "http://speedtest.ftp.otenet.gr/files/test10Mb.db"
        "https://proof.ovh.net/files/10Mb.dat"
    )
    
    local iterations=3
    local test_folder="/tmp/NetworkTest_$$"
    
    mkdir -p "$test_folder" || {
        show_error "No se pudo crear la carpeta de prueba"
        return 1
    }
    
    # Test de conectividad
    echo "Verificando conectividad a Internet..."
    if ping -c 1 -W 3 "$ping_host" >/dev/null 2>&1; then
        echo "✓ Conectividad OK con $ping_host"
    elif ping -c 1 -W 3 "$backup_ping_host" >/dev/null 2>&1; then
        ping_host="$backup_ping_host"
        echo "✓ Conectividad OK con $ping_host"
    else
        show_error "No hay conectividad a Internet"
        rm -rf "$test_folder"
        return 1
    fi
    
    # Test de latencia
    echo "Midiendo latencia..."
    local latency_results=()
    
    for ((i=1; i<=iterations; i++)); do
        echo -ne "\r  Ping $i/$iterations...        "
        local ping_result=$(ping -c 1 -W 3 "$ping_host" 2>/dev/null | grep 'time=' | awk -F'time=' '{print $2}' | cut -d' ' -f1)
        
        if [ -n "$ping_result" ] && [[ "$ping_result" =~ ^[0-9]+\.?[0-9]*$ ]]; then
            latency_results+=("$ping_result")
        fi
    done
    echo ""
    
    if [ ${#latency_results[@]} -gt 0 ]; then
        local latency_avg=$(printf '%s\n' "${latency_results[@]}" | awk '{sum+=$1; count++} END {printf "%.2f", sum/count}')
        local latency_min=$(printf '%s\n' "${latency_results[@]}" | sort -n | head -1)
        local latency_max=$(printf '%s\n' "${latency_results[@]}" | sort -nr | head -1)
        
        echo "Latencia promedio: $latency_avg ms"
        echo "Latencia mínima: $latency_min ms"
        echo "Latencia máxima: $latency_max ms"
    fi
    
    # Test de velocidad de descarga
    echo -e "\nProbando velocidad de descarga..."
    local download_speeds=()
    local successful_downloads=0
    
    for ((i=1; i<=iterations; i++)); do
        echo -ne "\r  Descarga $i/$iterations...        "
        
        local test_file="$test_folder/download_test_$i.dat"
        local download_successful=false
        
        for url in "${download_urls[@]}"; do
            local start_time=$(date +%s.%N)
            
            if curl -L -s --max-time 20 --connect-timeout 5 -o "$test_file" "$url" 2>/dev/null; then
                local end_time=$(date +%s.%N)
                local file_size=$(stat -c %s "$test_file" 2>/dev/null || echo "0")
                
                if [ "$file_size" -gt 1000000 ]; then
                    local time_diff=$(awk "BEGIN {printf \"%.3f\", $end_time - $start_time}")
                    
                    if [ "$(awk "BEGIN {print ($time_diff > 0.1) ? 1 : 0}")" = "1" ]; then
                        local speed=$(convert_to_mbps "$file_size" "$time_diff")
                        download_speeds+=("$speed")
                        successful_downloads=$((successful_downloads + 1))
                        download_successful=true
                        echo -ne " (${speed} Mbps)        "
                        break
                    fi
                fi
            fi
            rm -f "$test_file" 2>/dev/null
        done
        
        if [ "$download_successful" = false ]; then
            echo -ne " (falló)        "
            download_speeds+=("0")
        fi
    done
    echo ""
    
    # Mostrar resultados
    if [ "$successful_downloads" -gt 0 ]; then
        local valid_speeds=()
        for speed in "${download_speeds[@]}"; do
            if [ "$(awk "BEGIN {print ($speed > 0) ? 1 : 0}")" = "1" ]; then
                valid_speeds+=("$speed")
            fi
        done
        
        if [ ${#valid_speeds[@]} -gt 0 ]; then
            local download_avg=$(printf '%s\n' "${valid_speeds[@]}" | awk '{sum+=$1; count++} END {printf "%.2f", sum/count}')
            local download_min=$(printf '%s\n' "${valid_speeds[@]}" | sort -n | head -1)
            local download_max=$(printf '%s\n' "${valid_speeds[@]}" | sort -nr | head -1)
            
            echo -e "${GREEN}Resultados de velocidad de descarga:${NC}"
            echo "Velocidad promedio: $download_avg Mbps"
            echo "Velocidad mínima: $download_min Mbps"
            echo "Velocidad máxima: $download_max Mbps"
            echo "Descargas exitosas: $successful_downloads de $iterations"
        fi
    else
        show_error "No se completaron descargas válidas"
        echo -e "${YELLOW}Usa speedtest-cli para mejores resultados: speedtest-cli --simple${NC}"
    fi
    
    rm -rf "$test_folder" 2>/dev/null
}

# Función principal
main() {
    check_dependencies
    
    print_header
    get_os_info
    get_cpu_info
    get_memory_info
    get_complete_storage_info
    get_network_info
    
    test_disk_speed
    monitor_performance
    test_network_performance
    
    echo -e "\n${GREEN}===== Análisis completado =====${NC}"
    echo ""
}

# Ejecutar script principal
main "$@"

