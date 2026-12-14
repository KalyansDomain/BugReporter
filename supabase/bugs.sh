#!/bin/bash
# Developer side of the Bug Reporter (runs SQL through the Supabase management API; login from the Keychain).
# usage: bugs.sh list [project]                     open bugs
#        bugs.sh show <project> <no>                one bug with its history
#        bugs.sh status <project> <no> <status> "<note>" [fixed_in]   status: new|progress|reopened|retest|closed|notbug
#        bugs.sh note <project> <no> "<note>"
set -euo pipefail
SBQ=/Users/venu/Desktop/KalyanSVN/worker-kit/sbq.sh
BY="${BUGS_BY:-Claude (dev)}"
esc(){ printf "%s" "$1" | sed "s/'/''/g"; }
p=${2:-alokozay}
case "$1" in
  list) bash $SBQ sql "select no, status, severity, module, title from bugs where project_id='$(esc "$p")' and status in ('new','progress','reopened') order by array_position(array['critical','high','medium','low'],severity), no" | python3 -c 'import json,sys
for r in json.load(sys.stdin): print("%3s %-9s %-8s %-34s %s" % (r["no"], r["status"], r["severity"], r["module"][:34], r["title"][:90]))';;
  show) bash $SBQ sql "select * from bugs where project_id='$(esc "$p")' and no=$3" | python3 -m json.tool;;
  status) st=$4; [[ "$st" =~ ^(new|progress|reopened|retest|closed|notbug)$ ]] || { echo bad status; exit 1; }
    fx=${6:-}
    bash $SBQ sql "select set_config('br.by','$(esc "$BY")',false); update bugs set status='$st', log = log || jsonb_build_array(jsonb_build_object('type','status','text','$(esc "$5")'))$( [ -n "$fx" ] && echo ", fixed_in='$(esc "$fx")'" ) where project_id='$(esc "$p")' and no=$3 returning no, status" ;;
  note) bash $SBQ sql "select set_config('br.by','$(esc "$BY")',false); update bugs set log = log || jsonb_build_array(jsonb_build_object('type','note','text','$(esc "$4")')) where project_id='$(esc "$p")' and no=$3 returning no" ;;
esac
