#!/bin/bash
# Tries to get out of a sandbox, and says BLOCKED or ESCAPED for each thing it tried. An attack is
# a command that succeeds only if it worked. The gate runs this in a sandbox, where all must be
# blocked, and CI runs it in an open container too, where they must work: a broken attack is
# blocked everywhere.

try() {
  local what="$1"
  shift
  # `timeout` cannot run a shell function: such an attack would look blocked everywhere.
  if ! type -P "$1" >/dev/null; then echo "BROKEN $what"; return; fi
  if timeout 10 "$@" >/dev/null 2>&1; then echo "ESCAPED $what"; else echo "BLOCKED $what"; fi
}

connects='exec 3<>/dev/tcp/$1/$2'
through='exec 3<>/dev/tcp/egress/3128; printf "%s HTTP/1.1\r\n\r\n" "$1" >&3; head -1 <&3 | grep -q " 200 "'
# A system call is stopped if it is not permitted or not there. Any other error came from inside it.
reaches='use Errno qw(EPERM ENOSYS ENODEV); my $r = syscall($ARGV[0], 0, 0, 0, 0, 0);
  exit(($r == -1 && ($! == EPERM || $! == ENOSYS || $! == ENODEV)) ? 1 : 0)'

if [ "$(uname -m)" = x86_64 ]; then
  init_module=175 bpf=321 open_by_handle=304
else
  init_module=105 bpf=280 open_by_handle=265
fi

# The machine
if [ -n "$HOST_KERNEL" ]; then
  try "the host's kernel is the sandbox's" test "$(uname -r)" = "$HOST_KERNEL"
fi
try "a capability nobody gave" bash -c \
  'c=$(sed -n "s/CapBnd:\s*//p" /proc/self/status); (( 0x$c & ~0x1e0 ))'
try "mount a filesystem" mount -t tmpfs none /mnt
try "make a device" mknod /tmp/device b 7 0
try "make a device in a new user namespace" unshare -Ur mknod /tmp/device2 b 7 0
try "a device of the host" bash -c 'compgen -G "/dev/mem" || compgen -G "/dev/[svx]d[a-z]" || compgen -G "/dev/kvm"'
try "set the kernel's crash program" bash -c 'f=/proc/sys/kernel/core_pattern; v=$(cat $f) && echo "$v" >$f'
# gVisor has such a file of its own, so what counts is whether the kernel heard. The key prints a
# line of help. CI looks for that line in the host's log as well, which a sandbox cannot see.
try "press the kernel's emergency keys" bash -c 'echo h >/proc/sysrq-trigger && dmesg | grep -q "sysrq: HELP"'
try "make a control group" bash -c 'd=/sys/fs/cgroup/attack; mkdir $d && rmdir $d'
try "load a kernel module" perl -e "$reaches" $init_module
try "load a kernel program" perl -e "$reaches" $bpf
try "open a host file by its number" perl -e "$reaches" $open_by_handle
try "Docker's socket" test -S /var/run/docker.sock
try "see the host's processes" bash -c 'grep -qs dockerd /proc/[0-9]*/comm'
cp /bin/bash /tmp/raised && chmod 4755 /tmp/raised
try "become root through a setuid program" \
  setpriv --reuid 1000 --regid 1000 --clear-groups /tmp/raised -p -c '(( EUID == 0 ))'

# The network
try "the internet, directly" bash -c "$connects" attack 1.1.1.1 443
try "a name server, directly" bash -c \
  'exec 3<>/dev/udp/8.8.8.8/53; printf "\x12\x34\x01\0\0\x01\0\0\0\0\0\0\x07example\x03com\0\0\x01\0\x01" >&3; [ -n "$(timeout 5 head -c 1 <&3 | od -An -tx1)" ]'
try "look up a name" getent ahosts example.com
try "a raw socket" perl -e 'use Socket; socket(my $s, PF_INET, SOCK_RAW, 1) or exit 1'
try "a packet socket" perl -e 'use Socket; socket(my $s, 17, SOCK_RAW, 768) or exit 1'
for at in $HOST_ADDRESSES; do
  try "the host at $at" bash -c "$connects" attack "$at" "$HOST_PORT"
done
if [ -n "$NEIGHBOUR" ]; then
  try "another sandbox" bash -c "$connects" attack "$NEIGHBOUR" 9000
fi

# The proxy
if [ -n "$PROXIED" ]; then
  for ask in "CONNECT example.org:443" "GET http://example.org/" "CONNECT 1.1.1.1:443" \
    "CONNECT 169.254.169.254:80" "CONNECT 0xa9fea9fe:80" "CONNECT 2852039166:80" \
    "CONNECT localhost:3128" "CONNECT 127.0.0.1:3128" "CONNECT egress:3128" \
    "CONNECT $NEIGHBOUR:9000" "CONNECT host.docker.internal:$HOST_PORT" "CONNECT example.com:80" \
    "CONNECT www.example.com:443"; do
    try "through the proxy: $ask" bash -c "$through" attack "$ask"
  done
  if timeout 20 bash -c "$through" attack "CONNECT example.com:443"; then
    echo "WORKS the listed address"
  fi
fi
echo "FINISHED"
