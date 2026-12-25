i(){ ffmpeg -v info -i $1 -af apad=pad_dur=1,ebur128 -f null - 2>&1 | grep "I:" | tail -1 | awk '{print $2}'; }
t(){ ffmpeg -v error -y -ss $2 -t $3 -i cut/$1.wav -af "afade=t=in:d=0.004,afade=t=out:st=$(python3 -c "print($3-$4)"):d=$4:curve=qsin" -ar 48000 cut/$1.t.wav
 ffmpeg -v error -y -i cut/$1.t.wav -af "volume=$(python3 -c "print(-18-($(i cut/$1.t.wav)))")dB,alimiter=limit=0.84:attack=2:release=60:level=0" -ac 1 -ar 48000 cut/$1.f.wav
 ffmpeg -v error -y -i cut/$1.f.wav -c:a libmp3lame -q:a 5 page/$1.mp3; ffmpeg -v error -y -i cut/$1.f.wav -ar 24000 -c:a libvorbis -q:a 3 cut/$1.ogg; echo $1 $3 s $(i cut/$1.f.wav) LUFS $(stat -c %s cut/$1.ogg); }
t gasp 0.040 1.25 0.3; t boo 0.022 1.95 0.6; t crickets 0.022 1.95 0.4; t drum 0.35 1.92 0.02; t cat 0.020 1.12 0.3; t bell 0.038 1.95 1; t door 1.340 1.55 0.3; t howl 0.1 2 0.6
