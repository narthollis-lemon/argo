#!/bin/sh
# Keeps the lists of who owns each address, and its country, up to date. Akvorado notices
# when they change. Free from https://db-ip.com (CC BY 4.0), and updated monthly.

fetch() { # <asn or country> <year-month>
  curl -fsSL --retry 3 -m 120 -o "/tmp/$1.gz" "https://download.db-ip.com/free/dbip-$1-lite-$2.mmdb.gz" &&
    gunzip -c "/tmp/$1.gz" > "/geoip/$1.new" &&
    mv "/geoip/$1.new" "/geoip/$1.mmdb" &&
    echo "$2" > "/tmp/$1.version" &&
    echo "Downloaded $1 for $2"
  result=$?
  rm -f "/tmp/$1.gz"
  return $result
}

trap exit TERM
while true; do
  year=$(date +%Y)
  month=$(date +%m)
  this=$year-$month
  month=${month#0}
  if [ "$month" = 1 ]; then
    last=$((year - 1))-12
  else
    last=$year-$(printf %02d $((month - 1)))
  fi
  for db in asn country; do
    [ "$(cat /tmp/$db.version 2>/dev/null)" = "$this" ] && continue
    # The new month's may not be out yet
    fetch $db "$this" || [ -f /geoip/$db.mmdb ] || fetch $db "$last"
  done
  # Lets Akvorado start, even if that failed: flows matter more than names
  touch /tmp/tried
  sleep 86400 &
  wait $!
done
