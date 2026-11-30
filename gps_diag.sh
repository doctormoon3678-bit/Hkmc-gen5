#!/data/data/com.termux/files/usr/bin/bash
# GPS 진단 스크립트 - Termux에서 실행
# 사용법: bash gps_diag.sh

echo "=== HKMC Navi GPS 진단 ==="
echo ""

# 1. 앱 위치 권한 확인
echo "[1] 위치 권한 확인:"
dumpsys package com.mnsoft.navi 2>/dev/null | grep -A2 "android.permission.ACCESS_FINE_LOCATION" | head -3
echo ""

# 2. GPS 상태 확인
echo "[2] GPS 상태:"
dumpsys location 2>/dev/null | grep -i "gps provider" | head -3
echo ""

# 3. 앱 로그 확인 (hkport 태그 - GPS 관련)
echo "[3] GPS 로그 (10초간 수집, 앱을 실행해주세요)..."
echo "    'GPS feed started' = GPS 초기화 성공"
echo "    'NMEA push' = GPS 데이터 전송 중"
echo "    'UpdateGPS bound' = 네이티브 연결 성공"
echo "    'UpdateGPS not found' = 네이티브 연결 실패"
echo "    'GPS start' (ERROR) = GPS 시작 실패"
echo ""
timeout 15 logcat -s hkport:* ExSLNavi:* System.err:* 2>&1 | head -50
echo ""
echo "=== 진단 완료 ==="
