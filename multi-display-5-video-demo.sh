#!/bin/bash

# Copyright (c) 2025 Renesas Electronics Corporation and/or its affiliates
# SPDX-License-Identifier: MIT
#
# RZ/G3E GStreamer Demo
# Multi-Video Playback on Multi-Display (2)
#
# Exactly five MP4 files must be in the directory containing this script.
# The files are assigned to the five display positions in filename order.

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)

shopt -s nullglob nocaseglob
mp4_candidates=("$SCRIPT_DIR"/*.mp4)
shopt -u nullglob nocaseglob

video_files=()
for video in "${mp4_candidates[@]}"; do
    [[ -f "$video" ]] && video_files+=("$video")
done

if (( ${#video_files[@]} != 5 )); then
    echo "Expected exactly 5 MP4 files in: $SCRIPT_DIR" >&2
    echo "Found ${#video_files[@]}." >&2
    exit 1
fi

# Video-1 is shown on Monitor-1. Videos 2-5 form a 2x2 grid on Monitor-2.
video_0=${video_files[0]}
video_1_0=${video_files[1]}
video_1_1=${video_files[2]}
video_1_2=${video_files[3]}
video_1_3=${video_files[4]}

print_video_info()
{
    local number=$1 video=$2 info codec width height

    info=$(gst-discoverer-1.0 "$video" 2>/dev/null)
    codec=$(sed -n 's/.*video #1: //p' <<< "$info" | head -n 1)
    width=$(sed -n 's/^[[:space:]]*Width: //p' <<< "$info" | head -n 1)
    height=$(sed -n 's/^[[:space:]]*Height: //p' <<< "$info" | head -n 1)
    echo "Video-$number: $(basename -- "$video") $codec $width $height"
}

# Each loop owns one gst-launch process. On termination it relays SIGTERM to
# its current child, allowing the parent to stop all playback reliably.
play_video_loop()
{
    local video=$1 out_x=$2 out_y=$3 out_w=$4 out_h=$5
    local gst_pid="" gst_status

    stop_current_player()
    {
        if [[ -n $gst_pid ]]; then
            kill -TERM "$gst_pid" 2>/dev/null || true
            wait "$gst_pid" 2>/dev/null || true
        fi
        exit 0
    }

    trap 'stop_current_player' INT TERM

    while :; do
        gst-launch-1.0 -q --no-position filesrc location="$video" ! decodebin ! \
            waylandsink position-x="$out_x" position-y="$out_y" \
                        out-w="$out_w" out-h="$out_h" > /dev/null &
        gst_pid=$!

        wait "$gst_pid"
        gst_status=$?
        gst_pid=""

        # A normal EOS exits with 0 and restarts immediately. Back off after
        # an error to avoid a busy loop if a source cannot be played.
        if (( gst_status != 0 )); then
            echo "Playback stopped for $(basename -- "$video"); retrying..." >&2
            sleep 1
        fi
    done
}

loop_pids=()

cleanup()
{
    local exit_status=${1:-0} pid

    trap - INT TERM EXIT
    echo
    echo "Stopping video playback..."

    for pid in "${loop_pids[@]}"; do
        kill -TERM "$pid" 2>/dev/null || true
    done
    for pid in "${loop_pids[@]}"; do
        wait "$pid" 2>/dev/null || true
    done

    exit "$exit_status"
}

if [ "$(ls /sys/class/drm | grep card0-HDMI | wc -l)" -lt 2 ]; then
    echo "Monitor-2 not exist"
    exit 1
elif [[ $(cat /sys/class/drm/card0-HDMI-A-1/modes | wc -l) -eq 0 ||
        $(cat /sys/class/drm/card0-HDMI-A-2/modes | wc -l) -eq 0 ]]; then
    echo "Monitor-1 and/or Monitor-2 not connected"
    exit 1
fi

# Check display resolution and position.
IFS_backup=$IFS
IFS=$'\n'
logical_xy=($(wayland-info | grep logical_x))
logical_wh=($(wayland-info | grep logical_width))
IFS=','
display_0_xy=(${logical_xy[1]})
display_1_xy=(${logical_xy[0]})
display_0_wh=(${logical_wh[1]})
display_1_wh=(${logical_wh[0]})
IFS=$IFS_backup

display_0_x=(${display_0_xy[0]}); display_0_x=(${display_0_x[1]})
display_1_x=(${display_1_xy[0]}); display_1_x=(${display_1_x[1]})
display_0_w=(${display_0_wh[0]}); display_0_w=(${display_0_w[1]})
display_1_w=(${display_1_wh[0]}); display_1_w=(${display_1_w[1]})
display_0_h=(${display_0_wh[1]}); display_0_h=(${display_0_h[1]})
display_1_h=(${display_1_wh[1]}); display_1_h=(${display_1_h[1]})

echo "Monitor-1: $display_0_x $display_0_w $display_0_h"
echo "Monitor-2: $display_1_x $display_1_w $display_1_h"
print_video_info 1 "$video_0"
print_video_info 2 "$video_1_0"
print_video_info 3 "$video_1_1"
print_video_info 4 "$video_1_2"
print_video_info 5 "$video_1_3"

# Monitor-1: one full-screen video.
video_0_out_w=$display_0_w
video_0_out_h=$display_0_h
video_0_out_x=$display_0_x
video_0_out_y=0

# Monitor-2: four equally sized videos.
video_1_0_out_w=$((display_1_w / 2)); video_1_0_out_h=$((display_1_h / 2))
video_1_0_out_x=$display_1_x; video_1_0_out_y=0
video_1_1_out_w=$((display_1_w / 2)); video_1_1_out_h=$((display_1_h / 2))
video_1_1_out_x=$((display_1_x + display_1_w / 2)); video_1_1_out_y=0
video_1_2_out_w=$((display_1_w / 2)); video_1_2_out_h=$((display_1_h / 2))
video_1_2_out_x=$display_1_x; video_1_2_out_y=$((display_1_h / 2))
video_1_3_out_w=$((display_1_w / 2)); video_1_3_out_h=$((display_1_h / 2))
video_1_3_out_x=$((display_1_x + display_1_w / 2)); video_1_3_out_y=$((display_1_h / 2))

# Keep the script in the foreground so Ctrl+C can stop every playback loop.
trap 'cleanup 130' INT
trap 'cleanup 143' TERM
trap 'cleanup "$?"' EXIT

play_video_loop "$video_0" "$video_0_out_x" "$video_0_out_y" "$video_0_out_w" "$video_0_out_h" &
pid=$!; loop_pids+=("$pid"); echo "Video-1 loop PID: $pid"
play_video_loop "$video_1_0" "$video_1_0_out_x" "$video_1_0_out_y" "$video_1_0_out_w" "$video_1_0_out_h" &
pid=$!; loop_pids+=("$pid"); echo "Video-2 loop PID: $pid"
play_video_loop "$video_1_1" "$video_1_1_out_x" "$video_1_1_out_y" "$video_1_1_out_w" "$video_1_1_out_h" &
pid=$!; loop_pids+=("$pid"); echo "Video-3 loop PID: $pid"
play_video_loop "$video_1_2" "$video_1_2_out_x" "$video_1_2_out_y" "$video_1_2_out_w" "$video_1_2_out_h" &
pid=$!; loop_pids+=("$pid"); echo "Video-4 loop PID: $pid"
play_video_loop "$video_1_3" "$video_1_3_out_x" "$video_1_3_out_y" "$video_1_3_out_w" "$video_1_3_out_h" &
pid=$!; loop_pids+=("$pid"); echo "Video-5 loop PID: $pid"

echo "Press Ctrl+C to stop playback."
wait "${loop_pids[@]}"
