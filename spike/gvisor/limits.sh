#!/bin/bash
# Limits, files and endings, as a driver needs them. limits.sh <runtime> <image>
set -u
rt=$1; image=$2; fails=0; n=spike-limits-$rt
say() { if [[ "$2" =~ ^($3)$ ]]; then echo "ok    $1: $2"; else echo "FAIL  $1: wanted $3, got $2"; fails=$((fails+1)); fi; }
box="docker run --rm --runtime=$rt --network=none --cap-drop=ALL --security-opt=no-new-privileges --entrypoint= --user=agent"
trap 'docker rm -f $n >/dev/null 2>&1' EXIT
docker rm -f $n >/dev/null 2>&1
$box --memory=256m --memory-swap=256m "$image" node -e 'const a=[];for(let i=0;i<40;i++){a.push(Buffer.alloc(25e6,1))};console.log("took 1 GB")' >/tmp/$n.mem 2>&1
say "1 GB in a sandbox of 256 MB ends with" "$?" "137"
many='const{spawn}=require("child_process");let up=0,no=0;for(let i=0;i<400;i++){try{const c=spawn("sleep",["20"]);c.on("error",()=>no++);if(c.pid)up++}catch{no++}}setTimeout(()=>{console.log(up);process.exit()},3000)'
say "processes started, of 400 with a limit of 100" "$($box --memory=1g --pids-limit=100 "$image" node -e "$many" 2>&1 | tail -1 | cut -c1-90)" "[0-9]|[0-9][0-9]|100"
spin='const e=Date.now()+4000;while(Date.now()<e);const u=process.cpuUsage();console.log((u.user+u.system)/1e6)'
say "CPU seconds used by 4 busy loops in 4 s with a limit of 1" "$($box --cpus=1 "$image" bash -c "for i in 1 2 3 4; do node -e '$spin' & done; wait" | awk '{s+=$1} END {printf "%.0f", s}')" "[345]"
docker create --runtime=$rt --name=$n --network=none --entrypoint= --user=agent "$image" sh -c 'cat /run/job/a && stat -c "%U %a" /run/job/a; exit 7' >/dev/null
python3 -c '
import io, sys, tarfile
t = tarfile.open(fileobj=sys.stdout.buffer, mode="w|")
for name, body in (("job", None), ("job/a", b"hello\n")):
    i = tarfile.TarInfo(name); i.uid = i.gid = 10002; i.mode = 0o500
    if body is None: i.type = tarfile.DIRTYPE; t.addfile(i)
    else: i.size = len(body); t.addfile(i, io.BytesIO(body))
t.close()' | docker cp --archive - $n:/run
say "a file copied in before the start" "$(docker start -a $n | tr '\n' ' ')" "hello agent 500 "
say "its exit code" "$(docker inspect -f '{{.State.ExitCode}}' $n)" "7"
docker rm -f $n >/dev/null
docker run -d --runtime=$rt --name=$n --network=none --entrypoint= "$image" sleep 300 >/dev/null
docker rm -f $n >/dev/null; say "after removal" "$(docker ps -aq -f name=^$n$ | wc -l | tr -d ' ')" "0"
time_of() { local s=$(date +%s%N); "$@" >/dev/null 2>&1; echo $(( ($(date +%s%N)-s)/1000000 )); }
echo "time  start and end, ms: $(time_of $box "$image" true) $(time_of $box "$image" true) $(time_of $box "$image" true)"
echo "time  git: init, 2000 files, add, commit, status, ms: $(time_of $box "$image" bash -c 'cd /tmp && git init -q g && cd g && for i in $(seq 2000); do echo $i > f$i; done; git add . && git -c user.name=a -c user.email=a@example.com commit -qm x && git status')"
[ $fails = 0 ] && echo "PASS limits $rt" || { echo "FAIL limits $rt"; exit 1; }
