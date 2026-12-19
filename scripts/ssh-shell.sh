#!/bin/sh
# sshd starts this login shell with -c for commands; restore only the explicitly
# selected container environment before delegating to Bash.
if [ -r /run/uri-proxy/ssh-env.sh ]; then . /run/uri-proxy/ssh-env.sh; fi
if [ "${1:-}" = -c ]; then
  shift
  exec /bin/bash -c "$@"
fi
exec /bin/bash -l "$@"
