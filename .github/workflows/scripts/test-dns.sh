#!/usr/bin/env bash
set -euo pipefail
image="$OBRAZ:$TAG"
expected_id=$(docker image inspect "$image" --format '{{.Id}}')
running_id=$(docker inspect serwer-dns --format '{{.Image}}')
[[ "$expected_id" == "$running_id" ]] || { echo "Wrong image deployed"; exit 1; }

# Test the published port from the runner's network, using dig from the image.
query() {
  docker run --rm --network host --entrypoint dig "$image" \
    @"$DNS_IP" "$@" +norecurse +short +time=2 +tries=1
}
assert_equal() {
  local actual="$1" expected="$2" label="$3"
  [[ "$actual" == "$expected" ]] || {
    echo "::error::$label expected '$expected', received '$actual'"
    return 1
  }
  printf 'OK %s = %s\n' "$label" "$actual"
}
ready=0
for attempt in {1..15}; do
  if answer=$(query gajda.lan SOA) && [[ -n "$answer" ]]; then
    ready=1
    break
  fi
  sleep 2
done
[[ "$ready" == 1 ]] || { echo "::error::DNS did not become ready"; docker logs serwer-dns; exit 1; }

while read -r host ip; do
  assert_equal "$(query "$host.gajda.lan" A)" "$ip" "$host A"
done <<'RECORDS'
ns1 10.0.60.103
jenkins 10.0.60.100
agent 10.0.60.101
test 10.0.60.102
prod 10.0.60.103
agh 10.0.60.104
gitlab 10.0.60.105
www 10.0.60.103
www-test 10.0.60.102
RECORDS

while read -r ip host; do
  assert_equal "$(query -x "$ip")" "$host.gajda.lan." "$ip PTR"
done <<'RECORDS'
10.0.60.100 jenkins
10.0.60.101 agent
10.0.60.102 test
10.0.60.103 prod
10.0.60.104 agh
10.0.60.105 gitlab
RECORDS

for zone in gajda.lan 60.0.10.in-addr.arpa; do
  case "$zone" in
    gajda.lan) file=db.gajda.lan ;;
    *) file=db.60.0.10 ;;
  esac
  output=$(docker run --rm "$image" named-checkzone "$zone" "/etc/bind/$file")
  expected=$(awk '/loaded serial/ {print $NF}' <<< "$output")
  [[ "$expected" =~ ^[0-9]+$ ]] || { echo "Missing expected serial"; exit 1; }
  actual=$(query "$zone" SOA | awk '{print $3}')
  assert_equal "$actual" "$expected" "$zone SOA UDP"
  actual_tcp=$(query "$zone" SOA +tcp | awk '{print $3}')
  assert_equal "$actual_tcp" "$expected" "$zone SOA TCP"
done
echo "TEST DNS OK: $image @ $DNS_IP"
