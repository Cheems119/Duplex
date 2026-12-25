#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/bin
export LC_ALL=C

./configure --without-sctp --without-openssl --disable-shared --enable-static \
    --disable-dependency-tracking

gcc -O2 -static-libgcc -pthread -Wl,--no-insert-timestamp -Isrc -o iperf3.exe \
    src/main.c src/cjson.c src/iperf_api.c src/iperf_auth.c src/iperf_client_api.c \
    src/iperf_error.c src/iperf_locale.c src/iperf_pthread.c src/iperf_sctp.c \
    src/iperf_server_api.c src/iperf_tcp.c src/iperf_time.c src/iperf_udp.c \
    src/iperf_udp_windows.c src/iperf_util.c src/dscp.c src/net.c src/tcp_info.c \
    src/timer.c src/units.c
# Cygwin strip normally replaces the PE timestamp with the current time.
# Use the pinned 3.21 engine's build epoch (2026-12-22 07:49:04 UTC).
SOURCE_DATE_EPOCH=1797925744 strip iperf3.exe
objdump -p iperf3.exe | sed -n '/DLL Name/p'
