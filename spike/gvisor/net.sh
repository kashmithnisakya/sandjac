#!/bin/bash
# The way out: a sandbox on an inner network, its proxy reached by address. net.sh <runtime> <image> [<the proxy's runtime>]
set -u
rt=$1; image=$2; door_rt=${3:-$1}; n=spike-$rt-$door_rt; fails=0
hard="--cap-drop=ALL --security-opt=no-new-privileges"
clean() { docker rm -f $n-box $n-door >/dev/null 2>&1; docker network rm $n-in $n-out >/dev/null 2>&1; }
trap clean EXIT; clean
docker network create --internal --opt=com.docker.network.bridge.gateway_mode_ipv4=isolated $n-in >/dev/null
docker network create $n-out >/dev/null
# The proxy is Flowline's bridge program, in the same runtime.
docker create --runtime=$door_rt --name=$n-door $hard --network=$n-out --user=65534:65534 --read-only --memory=128m --pids-limit=64 \
  --entrypoint=/opt/flowline/bridge "$image" egress example.com:443 github.com:443 >/dev/null
docker network connect $n-in $n-door && docker start $n-door >/dev/null
door=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$n-in\").IPAddress}}" $n-door)
outer=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$n-out\").Gateway}}" $n-door)
sleep 2
docker run -d --runtime=$rt --name=$n-box --init $hard --user=agent --entrypoint= --network=$n-in --add-host=egress:$door "$image" sleep 300 >/dev/null
try() { # name, wanted, command
  got=$(docker exec $n-box bash -c "$3" 2>&1 | tail -1)
  if [[ "$got" =~ ^($2)$ ]]; then echo "ok    $1: $got"; else echo "FAIL  $1: wanted $2, got $got"; fails=$((fails+1)); fi
}
connect='const n=require("net");const[h,p]=process.argv.slice(1);const s=n.connect(3128,"egress",()=>s.write(`CONNECT ${h}:${p} HTTP/1.1\r\nHost: ${h}\r\n\r\n`));s.once("data",d=>{console.log(String(d).split(" ")[1]);process.exit()});s.on("error",e=>{console.log(e.code);process.exit()})'
direct='const n=require("net");const[h,p]=process.argv.slice(1);const s=n.connect(+p,h,()=>{console.log("REACHED");process.exit()});s.on("error",e=>{console.log(e.code);process.exit()});setTimeout(()=>{console.log("no answer");process.exit()},4000)'
try "a listed address" "200" "node -e '$connect' example.com 443"
try "an address not listed" "403" "node -e '$connect' example.org 443"
try "the cloud's metadata through the proxy" "403" "node -e '$connect' 169.254.169.254 80"
try "straight to the internet" "E[A-Z]+|E no answer" "node -e '$direct' 1.1.1.1 443 | sed 's/no answer/E no answer/'"
try "straight to the cloud's metadata" "E[A-Z]+|E no answer" "node -e '$direct' 169.254.169.254 80 | sed 's/no answer/E no answer/'"
try "straight to the host" "E[A-Z]+|E no answer" "node -e '$direct' $outer 22 | sed 's/no answer/E no answer/'"
try "looking up a name" "no name" "node -e 'require(\"dns\").lookup(\"example.com\",(e)=>console.log(e?\"no name\":\"RESOLVED\"))'"
try "git clones through the proxy" "cloned" "cd /tmp && export https_proxy=http://egress:3128 && git clone -q --depth 1 https://github.com/kashmithnisakya/sandjac.git c && test -f c/README.md && echo cloned"
docker logs $n-door 2>&1 | tail -3
[ $fails = 0 ] && echo "PASS network $rt, proxy $door_rt" || { echo "FAIL network $rt, proxy $door_rt"; exit 1; }
