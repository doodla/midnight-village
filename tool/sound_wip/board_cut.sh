set -e
# name file start len fadeout extra
c(){ ffmpeg -v error -y -ss $3 -t $4 -i "raw/$2" -af "highpass=f=${7:-70},lowpass=f=11000,afftdn=nr=10:nf=-45,$6areverse,afade=t=in:d=$5:curve=qsin,areverse,afade=t=in:d=0.004" -ac 1 -ar 48000 cut/$1.a.wav
 L=$(ffmpeg -v info -i cut/$1.a.wav -af apad=pad_dur=1,ebur128 -f null - 2>&1 | grep -A3 "Integrated" | grep "I:" | awk '{print $2}')
 G=$(python3 -c "print(-17-($L))"); ffmpeg -v error -y -i cut/$1.a.wav -af "volume=${G}dB,alimiter=limit=0.84:attack=2:release=60:level=0" -ac 1 -ar 48000 cut/$1.wav
 ffmpeg -v error -y -i cut/$1.wav -c:a libmp3lame -q:a 5 page/$1.mp3; ffmpeg -v error -y -i cut/$1.wav -ar 24000 -c:a libvorbis -q:a 3 cut/$1.ogg; }
on(){ python3 -I - "$1" "$2" "$3" <<'P'
import subprocess,array,sys,math
f,s,th=sys.argv[1],float(sys.argv[2]),float(sys.argv[3]); a=array.array('h'); a.frombytes(subprocess.run(['ffmpeg','-v','error','-ss',str(s),'-t','8','-i','raw/'+f,'-ac','1','-ar','8000','-f','s16le','-'],capture_output=True).stdout)
w=80; e=[math.sqrt(sum(x*x for x in a[i:i+w])/w) for i in range(0,len(a)-w,w)]; m=max(e[:300]); i=next(i for i,x in enumerate(e) if x>m*th); print(round(max(0,s+i*.01-.02),3))
P
}
H=ANMLWdog-Wolf-howls-with-reverb-CS-USC.flac; c howl $H $(on $H 0 .15) 4.4 1.6
F=R27-20-Small-Crowd-Gasps.flac; c gasp $F $(on $F 0 .15) 2.0 0.7
F=R07-20-Chorus-of-Boos.flac; c boo $F $(on $F 0 .3) 2.9 1.0
F=R01-48-Steady-Cricket-Chirps.flac; c crickets $F 2 3.8 0.9 "" 1200
F=G19-15-Single-Clock-Tower-Hits.flac; c bell $F $(on $F 1.5 .4) 3.6 1.8
F=R09-15-Creaky-Door.flac; c door $F $(on $F .6 .12) 3.0 0.5
F=R16-11-Snare-Drum-Roll.flac; c drum $F 6.6 2.3 0.03 "volume='0.25+0.75*pow(t/2.2,1.6)':eval=frame," 
F=R19-54-Mystery-Violin-Music.flac; c violin $F $(on $F 0 .2) 4.0 1.2
