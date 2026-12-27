cd "$(dirname "$0")"; for z in ${@:-desk phone port tab}; do ../bin/bin/lune run run $z 2>&1 | grep -v "^hint" ; done; node shot.js
