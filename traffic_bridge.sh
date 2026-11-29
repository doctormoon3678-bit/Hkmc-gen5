#!/system/bin/sh
# ============================================================
# HKMC GEN5 Navigation - ITS 교통정보 브릿지
# 공공데이터포털 (data.go.kr) ITS API를 사용한 실시간 교통정보
# ============================================================
#
# 사용법:
#   1. Termux 설치 (F-Droid 또는 GitHub에서 다운로드)
#   2. Termux에서: pkg install termux-api curl jq bc
#   3. 이 스크립트를 폰에 복사: /sdcard/HKMC/traffic_bridge.sh
#   4. API_KEY를 아래에 입력 (공공데이터포털 ITS API 키)
#   5. 네비 앱 실행 후 Termux에서: sh /sdcard/HKMC/traffic_bridge.sh
#
# 동작 방식:
#   - GPS 위치 기반으로 ITS API에서 실시간 교통정보를 가져옴
#   - JSON 파일로 변환하여 네비 앱에 브로드캐스트로 전달
#   - NaviGISRecevier가 RESPONSE 브로드캐스트를 수신
#   - nativeSCPATHPostMessage(11, filePath, 200)으로 네이티브 엔진에 전달
#
# 참고:
#   - 네비 앱의 네이티브 엔진은 HKMC 고유의 binary MCP 형식을 기대합니다
#   - ITS API의 JSON 데이터를 직접 사용하므로 완벽한 호환은 보장되지 않습니다
#   - 교통 정보 표시가 작동하지 않을 경우, 네이티브 엔진의 파서가
#     ITS JSON 형식을 인식하지 못하는 것입니다
# ============================================================

# ===== 설정 =====
API_KEY="YOUR_ITS_API_KEY_HERE"
UPDATE_INTERVAL=180
TRAFFIC_DIR="/data/data/com.mnsoft.navi/files/traffic"
FALLBACK_DIR="/sdcard/HKMC/traffic"
LOG_FILE="/sdcard/HKMC/traffic_bridge.log"
NAVI_PKG="com.mnsoft.navi"
RECEIVER="com.mnsoft.navi/.message.NaviGISRecevier"

# ===== 함수 =====
log() {
    local msg="[$(date '+%H:%M:%S')] $1"
    echo "$msg" >> "$LOG_FILE" 2>/dev/null
    echo "$msg"
}

# 디렉토리 생성
setup_dirs() {
    mkdir -p "$TRAFFIC_DIR" 2>/dev/null
    if [ ! -d "$TRAFFIC_DIR" ]; then
        TRAFFIC_DIR="$FALLBACK_DIR"
        mkdir -p "$TRAFFIC_DIR"
    fi
    echo "" > "$LOG_FILE" 2>/dev/null
}

# GPS 위치 가져오기
get_gps() {
    if command -v termux-location >/dev/null 2>&1; then
        local loc
        loc=$(termux-location -p gps -r once 2>/dev/null)
        if [ -n "$loc" ]; then
            local lat lon
            lat=$(echo "$loc" | jq -r '.latitude // empty' 2>/dev/null)
            lon=$(echo "$loc" | jq -r '.longitude // empty' 2>/dev/null)
            if [ -n "$lat" ] && [ -n "$lon" ]; then
                echo "$lat $lon"
                return 0
            fi
        fi
        loc=$(termux-location -p network -r once 2>/dev/null)
        if [ -n "$loc" ]; then
            lat=$(echo "$loc" | jq -r '.latitude // empty' 2>/dev/null)
            lon=$(echo "$loc" | jq -r '.longitude // empty' 2>/dev/null)
            if [ -n "$lat" ] && [ -n "$lon" ]; then
                echo "$lat $lon"
                return 0
            fi
        fi
    fi
    # 기본: 서울시청
    echo "37.5665 126.9780"
    return 1
}

# ITS API 호출
fetch_its() {
    local lat="$1" lon="$2" outfile="$3"
    local delta="0.045"
    local minY maxY minX maxX

    if command -v bc >/dev/null 2>&1; then
        minY=$(echo "$lat - $delta" | bc -l)
        maxY=$(echo "$lat + $delta" | bc -l)
        minX=$(echo "$lon - $delta" | bc -l)
        maxX=$(echo "$lon + $delta" | bc -l)
    else
        minY="$lat"
        maxY="$lat"
        minX="$lon"
        maxX="$lon"
    fi

    local url="https://openapi.its.go.kr:9443/trafficInfo"
    url="${url}?apiKey=${API_KEY}"
    url="${url}&type=all&drctnType=all"
    url="${url}&minX=${minX}&maxX=${maxX}"
    url="${url}&minY=${minY}&maxY=${maxY}"
    url="${url}&getType=json"

    log "ITS API: lat=$lat lon=$lon"
    curl -s -k --connect-timeout 15 --max-time 30 "$url" > "$outfile" 2>/dev/null
    local rc=$?

    if [ $rc -ne 0 ] || [ ! -s "$outfile" ]; then
        log "ITS API 실패 (rc=$rc)"
        return 1
    fi

    local sz=$(wc -c < "$outfile")
    log "ITS API 응답: ${sz} bytes"
    return 0
}

# RESPONSE 브로드캐스트 전송
send_response() {
    local uri="$1" filepath="$2" errcode="${3:-200}"

    log "RESPONSE 전송: uri=$uri file=$filepath"
    am broadcast \
        -a "com.hkmc.telematics.gis.action.RESPONSE" \
        -n "$RECEIVER" \
        --es "com.hkmc.telematics.gis.extra.SERVICE_URI" "$uri" \
        --es "com.hkmc.telematics.gis.extra.FILE_PATH_URI" "$filepath" \
        --ei "com.hkmc.telematics.gis.extra.ERROR_CODE" "$errcode" \
        > /dev/null 2>&1

    # JSON 경로도 시도
    am broadcast \
        -a "com.hkmc.telematics.gis.action.RESPONSE_CENTER_JSON" \
        -n "$RECEIVER" \
        --es "com.hkmc.telematics.gis.extra.SERVICE_URI" "$uri" \
        --es "com.hkmc.telematics.gis.extra.FILE_PATH_URI" "$filepath" \
        --es "com.hkmc.telematics.gis.extra.JSON" "$(cat "$filepath" 2>/dev/null | head -c 50000)" \
        --ei "com.hkmc.telematics.gis.extra.ERROR_CODE" "$errcode" \
        > /dev/null 2>&1
}

# 서버 설정 전송 (동적 리시버이므로 앱 실행 후에만 동작)
send_server_config() {
    log "서버 설정 전송 시도..."
    am broadcast \
        -a "com.hkmc.intent.action.SET_STG_SERVER" \
        --es "com.hkmc.telematics.gis.extra.COMMON_HOST" "127.0.0.1" \
        --es "com.hkmc.telematics.gis.extra.COMMON_PORT" "8080" \
        --ei "com.hkmc.telematics.gis.extra.COMMON_SSL" 0 \
        > /dev/null 2>&1
}

# 오래된 파일 정리
cleanup() {
    find "$TRAFFIC_DIR" -name "tis_*" -mmin +10 -delete 2>/dev/null
}

# ===== 메인 =====
setup_dirs

log "============================================"
log "HKMC GEN5 ITS Traffic Bridge"
log "API Key: ${API_KEY:0:8}..."
log "갱신 주기: ${UPDATE_INTERVAL}초"
log "데이터 경로: $TRAFFIC_DIR"
log "============================================"

if [ "$API_KEY" = "YOUR_ITS_API_KEY_HERE" ]; then
    log ""
    log "!!! API 키를 설정해주세요 !!!"
    log "스크립트를 편집하여 API_KEY에 공공데이터포털 ITS API 키를 입력하세요."
    log "https://www.data.go.kr/ 에서 '국가교통정보센터 실시간 교통정보' API 신청"
    log ""
    exit 1
fi

# 네비 앱 실행 확인
pgrep -f "$NAVI_PKG" > /dev/null 2>&1
if [ $? -ne 0 ]; then
    log "네비 앱이 실행되지 않았습니다. 먼저 네비 앱을 실행하세요."
    log "5초 후 재확인..."
    sleep 5
fi

# 서버 설정 초기화
send_server_config
sleep 2

log "교통정보 브릿지 시작..."

while true; do
    # GPS 위치
    LOCATION=$(get_gps)
    LAT=$(echo "$LOCATION" | awk '{print $1}')
    LON=$(echo "$LOCATION" | awk '{print $2}')
    log "위치: $LAT, $LON"

    # 교통 데이터 파일
    TS=$(date +%s)
    TFILE="$TRAFFIC_DIR/tis_traffic_${TS}"

    if fetch_its "$LAT" "$LON" "$TFILE"; then
        # /tis/traffic 응답 전송 (serviceType=11)
        send_response "/tis/traffic" "$TFILE" 200
        sleep 1
        # /tis/eventinfo 도 전송 시도 (serviceType=12)
        send_response "/tis/eventinfo" "$TFILE" 200
    fi

    cleanup
    log "다음 갱신: ${UPDATE_INTERVAL}초 후"
    sleep "$UPDATE_INTERVAL"
done
