#!/usr/bin/env bash
# Checks that each server answers over HTTP with the page Ansible deployed.
set -u

SERVERS=(app1 app2)
failed=0

for host in "${SERVERS[@]}"; do
  if curl -sf --max-time 3 "http://$host" | grep -q 'Managed by Ansible'; then
    echo "OK:   $host is serving the Ansible-managed page"
  else
    echo "FAIL: $host is not responding correctly"
    failed=1
  fi
done

exit $failed