#!/bin/bash
# What a process limit does under gVisor. procs.sh <image>
set -u
image=$1
many='const{spawn}=require("child_process");const want=+process.argv[1];let up=0,no=0;for(let i=0;i<want;i++){try{const c=spawn("sleep",["20"]);c.on("error",()=>no++);if(c.pid)up++}catch{no++}}console.log("started",up);setTimeout(()=>{console.log("still here");process.exit()},3000)'
for row in "100 50" "100 400" "512 100" "512 200" "512 450" "512 2000" "2048 400" "4096 1000" "none 400" "none 3000"; do
  read -r limit want <<< "$row"
  [ $limit = none ] && l="" || l="--pids-limit=$limit"
  out=$(timeout 60 docker run --name=procs --runtime=runsc --network=none --cap-drop=ALL --security-opt=no-new-privileges --entrypoint= --user=agent \
    --memory=2g --memory-swap=2g $l "$image" node -e "$many" $want 2>&1 | tail -3 | tr '\n' ' ' | cut -c1-260); 
  echo "limit $limit, asked $want: exit $(docker inspect -f '{{.State.ExitCode}} oom={{.State.OOMKilled}} {{.State.Error}}' procs) | $out"
  docker rm -f procs >/dev/null
done
echo "--- a limit set inside the sandbox instead (ulimit -u), host limit 4096"
docker run --rm --runtime=runsc --network=none --cap-drop=ALL --security-opt=no-new-privileges --entrypoint= --user=agent --ulimit nproc=100:100 --pids-limit=4096 --memory=2g "$image" node -e "$many" 400 2>&1 | tail -3 | cut -c1-260
echo "--- host processes and threads one idle sandbox takes"
docker run -d --name=idle --runtime=runsc --network=none --entrypoint= "$image" sleep 60 >/dev/null; sleep 1
cat /sys/fs/cgroup/system.slice/docker-$(docker inspect -f '{{.Id}}' idle).scope/pids.current; docker rm -f idle >/dev/null
echo "--- after a fork bomb, the host still answers and the sandbox can be removed"
docker run -d --name=bomb --runtime=runsc --network=none --cap-drop=ALL --entrypoint= --user=agent --pids-limit=512 --memory=512m --memory-swap=512m "$image" bash -c 'f() { f | f & }; f; sleep 60' >/dev/null
sleep 8; docker inspect -f '{{.State.Status}} {{.State.ExitCode}} oom={{.State.OOMKilled}}' bomb; s=$(date +%s%N); docker rm -f bomb >/dev/null; echo "removed in $(( ($(date +%s%N)-s)/1000000 )) ms"; uptime
