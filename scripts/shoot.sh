#!/bin/zsh
# Remakes the web page's video, GIF and screenshots after the page's demo changes. Takes about a minute.
# Needs ffmpeg, and playwright-cli installed with npm in ~/.local.
set -euo pipefail
cd "${0:A:h}/.."
node scripts/shoot.js
frames=.build/shoot/frames/%04d.jpg
ffmpeg -v error -y -framerate 25 -i $frames -c:v libx264 -crf 19 -pix_fmt yuv420p -movflags +faststart site/media/demo.mp4 &
ffmpeg -v error -y -framerate 25 -i $frames -t 15 -vf "fps=10,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" docs/images/demo.gif &
wait
ffmpeg -v error -y -i .build/shoot/frames/0040.jpg site/media/poster.png
cp docs/images/{voice,agent}.png site/media/
