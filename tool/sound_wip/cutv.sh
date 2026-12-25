# json, webm, from (ms after the talk opened), seconds, out
V=$(python3 -c "import json;print(json.load(open('$1'))['vid'])"); read A B < <(python3 -c "
import json;j=json.load(open('$1'));w=dict(j['at'])['vote']+($3);print((w+230)/1000,(w-j['rec'])/1000)")
ffmpeg -y -v error -ss $A -t $4 -i "$V" -ss $B -t $4 -i "$2" -map 0:v -map 1:a -vf "crop=412:838:0:0,fps=25" -af "afade=t=in:d=0.15,areverse,afade=t=in:d=0.15,areverse,apad" -c:v libx264 -crf 24 -pix_fmt yuv420p -preset slow -c:a aac -b:a 128k -t $4 -movflags +faststart $5
