#!/bin/bash
# Clips of our own for bs_video_self_test, coded like the game's: clip.sh folder
make() { ffmpeg -v error -y -f lavfi -i "color=red:s=$1:r=$2:d=1" -f lavfi -i "color=blue:s=$1:r=$2:d=1" -f lavfi -i "color=lime:s=$1:r=$2:d=1" "${@:5}" -filter_complex \
  "[1][2]overlay=enable='gte(t,0.5)'[b];[0][b]overlay=y=main_h/2,scale=out_color_matrix=$3:out_range=tv,format=yuv420p[v]" -map '[v]' $( [ $# -gt 4 ] && echo "-map 3 -c:a aac" ) \
  -c:v libx264 -profile:v high -g 60 "$4"; }
make 640x480 30 bt601 "$1/test-small.mp4" -f lavfi -i "sine=440:r=48000:d=1,volume=2,aformat=channel_layouts=stereo"
make 1280x720 24 bt709 "$1/test-large.mp4"
