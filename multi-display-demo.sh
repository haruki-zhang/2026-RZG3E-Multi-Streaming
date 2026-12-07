#!/bin/sh

# Copyright (c) 2025 Renesas Electronics Corporation and/or its affiliates
# SPDX-License-Identifier: MIT
#
# RZ/G3E GStreamer Demo
# Multi-Video Playback on Multi-Display
#
# Video-1: bbb_sunflower_h265_2160p_30fps_30s.mp4
# Video-2: sintel_trailer-720p.mp4
#
# How to use:
#   ./multi-display-demo.sh
#
# To overwrite Video file(s)
#   Overwrite Video-1:
#     ./multi-display-demo.sh <path-to-video-1>
#   Overwrite Video-2:
#      ./multi-display-demo.sh d <path-to-video-2>
#   Overwrite Video-1 and Video-2:
#     ./multi-display-demo.sh <path-to-video-1> <path-to-video-2>
#   Show Video information overlay:
#     ./multi-display-demo.sh d d 1
#   -or-
#     ./multi-display-demo.sh d d true
#
# d means default

if [ $(ls /sys/class/drm | grep card0-HDMI | wc -l) -lt 2 ]; then
	echo "Monitor-2 not exist"
	exit 1;
elif [[ $(cat /sys/class/drm/card0-HDMI-A-1/modes | wc -l) -eq 0
	|| $(cat /sys/class/drm/card0-HDMI-A-2/modes | wc -l) -eq 0 ]]; then
	echo "Monitor-1 and/or Monitor-2 not connected"
	exit 1;
else

	# Check display resolution and position
	# =====================================

	IFS_backup=$IFS
	IFS=$'\n'
	
	logical_xy=($(wayland-info | grep logical_x))
	logical_wh=($(wayland-info | grep logical_width))
	
	IFS=$','
	
	display_0_xy=(${logical_xy[1]})
	display_1_xy=(${logical_xy[0]})
	
	display_0_wh=(${logical_wh[1]})
	display_1_wh=(${logical_wh[0]})
	
	IFS=$IFS_backup
	
	display_0_x=(${display_0_xy[0]})
	display_0_x=(${display_0_x[1]})
	display_1_x=(${display_1_xy[0]})
	display_1_x=(${display_1_x[1]})
	
	display_0_w=(${display_0_wh[0]})
	display_0_w=(${display_0_w[1]})
	display_1_w=(${display_1_wh[0]})
	display_1_w=(${display_1_w[1]})
	
	display_0_h=(${display_0_wh[1]})
	display_0_h=(${display_0_h[1]})
	display_1_h=(${display_1_wh[1]})
	display_1_h=(${display_1_h[1]})
	
	echo "Monitor-1: $display_0_x $display_0_w $display_0_h"
	echo "Monitor-2: $display_1_x $display_1_w $display_1_h"

	# Check video files
	# =====================================
	
	if [[ -z "$1" || $1 == "d" ]]; then
		video_0="bbb_sunflower_h265_2160p_30fps_30s.mp4"
	elif [[ -f "$1" ]]; then
		video_0=$1
	else
		echo "$1 not exist, rollback to default"
		video_0="bbb_sunflower_h265_2160p_30fps_30s.mp4"
	fi
	
	if [[ -z "$2" || $2 == "d" ]]; then
		video_1="sintel_trailer-720p.mp4"
	elif [[ -f "$2" ]]; then
		video_1=$2
	else
		echo "$2 not exist, rollback to default"
		video_1="sintel_trailer-720p.mp4"
	fi
	
	echo "Video-1: $video_0"
	echo "Video-2: $video_1"
	
	if [[ -f "$video_0" && -f "$video_1" ]]; then

		video_0_c=$(gst-discoverer-1.0 $video_0 | grep "video #1: ")
		video_0_w=$(gst-discoverer-1.0 $video_0 | grep "Width: ")
		video_0_h=$(gst-discoverer-1.0 $video_0 | grep "Height: ")

		video_1_c=$(gst-discoverer-1.0 $video_1 | grep "video #1: ")
		video_1_w=$(gst-discoverer-1.0 $video_1 | grep "Width: ")
		video_1_h=$(gst-discoverer-1.0 $video_1 | grep "Height: ")

		video_0_c=($video_0_c)
		video_1_c=($video_1_c)

		temp_video_0_c=""
		temp_video_1_c=""

		for ((i = 2; i < ${#video_0_c[@]}; i++)); do
			if [[ -z $temp_video_0_c ]]; then
				temp_video_0_c=${video_0_c[$i]}
			else
				temp_video_0_c="$temp_video_0_c ${video_0_c[$i]}"
			fi
		done
		
		for ((i = 2; i < ${#video_1_c[@]}; i++)); do
			if [[ -z $temp_video_1_c ]]; then
				temp_video_1_c=${video_1_c[$i]}
			else
				temp_video_1_c="$temp_video_1_c ${video_1_c[$i]}"
			fi
		done
		
		video_0_c=$temp_video_0_c
		video_1_c=$temp_video_1_c

		video_0_w=($video_0_w)
		video_0_w=(${video_0_w[1]})
		video_0_h=($video_0_h)
		video_0_h=(${video_0_h[1]})
		
		video_1_w=($video_1_w)
		video_1_w=(${video_1_w[1]})
		video_1_h=($video_1_h)
		video_1_h=(${video_1_h[1]})

		echo "Video-1: $video_0_c $video_0_w $video_0_h"
		echo "Video-2: $video_1_c $video_1_w $video_1_h"
	
	else
	
		echo "$video_0 and/or $video_1 not exist"
		exit 1;
		
	fi
	
	# Play GStreamer
	# =====================================
	
	if [ $display_0_w -lt $video_0_w ]; then
		video_0_out_w=$display_0_w
		video_0_out_h=$display_0_h
		
		video_0_out_x=$display_0_x
		video_0_out_y=0
	else
		video_0_out_w=$video_0_w
		video_0_out_h=$video_0_h
		
		video_0_out_x=$((display_0_x+(display_0_w-video_0_w)/2))
		video_0_out_y=$(((display_0_h-video_0_h)/2))
	fi
	
	if [ $display_1_w -lt $video_1_w ]; then
		video_1_out_w=$display_1_w
		video_1_out_h=$display_1_h
		
		video_1_out_x=$display_1_x
		video_1_out_y=0
	else
		video_1_out_w=$video_1_w
		video_1_out_h=$video_1_h
		
		video_1_out_x=$((display_1_x+(display_1_w-video_1_w)/2))
		video_1_out_y=$(((display_1_h-video_1_h)/2))
	fi
	
	show_information="false"
	if ! [[ -z "$3" ]]; then
		show_information="$3"
	else
		show_information="false"
	fi
	
	if [[ $show_information == "true" || $show_information -eq 1 ]]; then
	
		# With overlay: bit slow for H265 4K -> fps down to 20fps (from 30fps)
		# =====================================
		
		gst-launch-1.0 -q --no-position filesrc location=$video_0 ! decodebin ! \
			textoverlay text="$video_0 $video_0_c $video_0_w $video_0_h" ! \
			waylandsink position-x=$video_0_out_x position-y=$video_0_out_y \
						out-w=$video_0_out_w out-h=$video_0_out_h > /dev/null &

		echo "Video-1: $!"
		
		gst-launch-1.0 -q --no-position filesrc location=$video_1 ! decodebin ! \
			textoverlay text="$video_1 $video_1_c $video_1_w $video_1_h" ! \
			waylandsink position-x=$video_1_out_x position-y=$video_1_out_y \
						out-w=$video_1_out_w out-h=$video_1_out_h > /dev/null &

		echo "Video-2: $!"
	
	else
	
		# Without overlay
		# =====================================
		
		gst-launch-1.0 -q --no-position filesrc location=$video_0 ! decodebin ! \
			waylandsink position-x=$video_0_out_x position-y=$video_0_out_y \
						out-w=$video_0_out_w out-h=$video_0_out_h > /dev/null &
		
		echo "Video-1: $!"
		
		gst-launch-1.0 -q --no-position filesrc location=$video_1 ! decodebin ! \
			waylandsink position-x=$video_1_out_x position-y=$video_1_out_y \
						out-w=$video_1_out_w out-h=$video_1_out_h > /dev/null &

		echo "Video-2: $!"
	
	fi

fi
