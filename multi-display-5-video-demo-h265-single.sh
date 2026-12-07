#!/bin/bash

# Copyright (c) 2025 Renesas Electronics Corporation and/or its affiliates
# SPDX-License-Identifier: MIT
#
# RZ/G3E GStreamer Demo
# Multi-Video Playback on Multi-Display (2)
#
# Exactly five MP4 files must be in the directory containing this script:
# one H.265 file and four H.264 files. The H.265 file gets Monitor-1 to
# itself; the four H.264 files share Monitor-2 as a 2x2 grid.
#
# Unlike multi-display-5-video-demo.sh, the display assignment is derived
# from the codec of each file, not from the (locale-dependent) filename
# order, so the H.265 file always lands on its own monitor.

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

# Classify a file as h265/h264/unknown. The codec string reported by
# gst-discoverer-1.0 is authoritative; if the tool is missing or silent,
# fall back to the MP4 sample entry boxes. moov may sit at either end of
# the file, so both ends are inspected.
codec_kind()
{
    local video=$1 codec=$2 boxes

    case ${codec,,} in
        *h.265*|*h265*|*hevc*) echo h265; return ;;
        *h.264*|*h264*|*avc*)  echo h264; return ;;
    esac

    boxes=$({ head -c 1048576 -- "$video"; tail -c 1048576 -- "$video"; } 2>/dev/null |
            grep -aoE 'hev1|hvc1|hvcC|avc1|avcC' | sort -u | tr '\n' ' ')
    case $boxes in
        *hev1*|*hvc1*|*hvcC*) echo h265 ;;
        *avc1*|*avcC*)        echo h264 ;;
        *)                    echo unknown ;;
    esac
}

# Probe every file once. The results drive both the assignment below and
# the info printed before playback starts.
video_codecs=() video_widths=() video_heights=() video_kinds=()

for index in "${!video_files[@]}"; do
    info=$(gst-discoverer-1.0 "${video_files[index]}" 2>/dev/null)
    video_codecs[index]=$(sed -n 's/.*video #1: //p' <<< "$info" | head -n 1)
    video_widths[index]=$(sed -n 's/^[[:space:]]*Width: //p' <<< "$info" | head -n 1)
    video_heights[index]=$(sed -n 's/^[[:space:]]*Height: //p' <<< "$info" | head -n 1)
    video_kinds[index]=$(codec_kind "${video_files[index]}" "${video_codecs[index]}")

    # Keep the printout useful even when gst-discoverer is unavailable.
    if [[ -z ${video_codecs[index]} ]]; then
        case ${video_kinds[index]} in
            h265) video_codecs[index]="H.265" ;;
            h264) video_codecs[index]="H.264" ;;
            *)    video_codecs[index]="unknown codec" ;;
        esac
    fi
done

h265_indexes=() h264_indexes=()
for index in "${!video_files[@]}"; do
    case ${video_kinds[index]} in
        h265) h265_indexes+=("$index") ;;
        h264) h264_indexes+=("$index") ;;
    esac
done

if (( ${#h265_indexes[@]} != 1 || ${#h264_indexes[@]} != 4 )); then
    echo "Expected 1 H.265 and 4 H.264 MP4 files in: $SCRIPT_DIR" >&2
    echo "Found ${#h265_indexes[@]} H.265 and ${#h264_indexes[@]} H.264:" >&2
    for index in "${!video_files[@]}"; do
        echo "  $(basename -- "${video_files[index]}") -> ${video_kinds[index]}" >&2
    done
    exit 1
fi

# The H.265 file is shown alone on Monitor-1. The four H.264 files form a
# 2x2 grid on Monitor-2, filled in the order they were globbed.
video_0_index=${h265_indexes[0]}
video_1_0_index=${h264_indexes[0]}
video_1_1_index=${h264_indexes[1]}
video_1_2_index=${h264_indexes[2]}
video_1_3_index=${h264_indexes[3]}

video_0=${video_files[video_0_index]}
video_1_0=${video_files[video_1_0_index]}
video_1_1=${video_files[video_1_1_index]}
video_1_2=${video_files[video_1_2_index]}
video_1_3=${video_files[video_1_3_index]}

print_video_info()
{
    local number=$1 index=$2

    echo "Video-$number: $(basename -- "${video_files[index]}")" \
         "${video_codecs[index]} ${video_widths[index]} ${video_heights[index]}"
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
print_video_info 1 "$video_0_index"
print_video_info 2 "$video_1_0_index"
print_video_info 3 "$video_1_1_index"
print_video_info 4 "$video_1_2_index"
print_video_info 5 "$video_1_3_index"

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
