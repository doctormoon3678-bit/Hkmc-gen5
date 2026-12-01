#!/data/data/com.termux/files/usr/bin/bash
# GPS 진단 스크립트 - Termux에서 실행
# 사용법: bash gps_diag.sh
# 앱을 먼저 실행한 상태에서 돌려주세요

echo "=== HKMC Navi GPS 진단 ==="
echo ""

echo "[1] 위치 권한:"
dumpsys package com.mnsoft.navi 2>/dev/null | grep -A2 "ACCESS_FINE_LOCATION" | head -3
echo ""

echo "[2] GPS 상태:"
dumpsys location 2>/dev/null | grep -i "gps" | head -5
echo ""

echo "[3] 앱 프로세스:"
ps -A 2>/dev/null | grep mnsoft || echo "(앱 미실행)"
echo ""

echo "[4] 로그 수집 20초... 앱을 사용해보세요"
echo "찾는 메시지:"
echo "  GPS feed started = 리스너 등록 성공"
echo "  GPS start ERROR = 리스너 등록 실패"
echo "  UpdateGPS bound = 네이티브 연결 성공"
echo "  loadNavi ERROR = 엔진 로딩 실패"
echo "  UnsatisfiedLinkError = 라이브러리 로딩 실패"
echo ""
logcat -c 2>/dev/null
timeout 20 logcat -v time 2>&1 | grep -iE "hkport|GPS.start|UpdateGPS|loadNavi|UnsatisfiedLink|nPush|ExSLNavi|libhkport|SecurityException|com.mnsoft.navi" | head -80
echo ""
echo "=== 완료 ==="
