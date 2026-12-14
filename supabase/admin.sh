#!/bin/bash
# Bug Reporter admin: add a tester (creates the login, adds them to a project). Uses the project's secret key from the macOS Keychain.
# usage: admin.sh add <project> <email> [tester|admin]     -> prints a generated first password once
#        admin.sh remove <project> <email>
set -euo pipefail
URL=https://pxilvnnbngghehxdnear.supabase.co
KEY=$(security find-generic-password -s supabase-bugreporter-secret -a bug-reporter -w)
SBQ=/Users/venu/Desktop/KalyanSVN/worker-kit/sbq.sh
cmd=$1; proj=$2; email=$(echo "$3" | tr 'A-Z' 'a-z'); role=${4:-tester}
[[ "$email" =~ ^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$ ]] || { echo "bad email"; exit 1; }
[[ "$proj" =~ ^[a-z0-9-]+$ && "$role" =~ ^(tester|admin)$ ]] || { echo "bad project/role"; exit 1; }
if [ "$cmd" = add ]; then
  PW=$(openssl rand -base64 12 | tr -d '/+=' | cut -c1-12)
  body=$(python3 -c 'import json,sys;print(json.dumps({"email":sys.argv[1],"password":sys.argv[2],"email_confirm":True}))' "$email" "$PW")
  out=$(curl -s -X POST "$URL/auth/v1/admin/users" -H "apikey: $KEY" -H "Content-Type: application/json" -d "$body")
  if echo "$out" | grep -q '"id"'; then echo "login created: $email  first password: $PW  (they can change it with Forgot password)"
  elif [ "${ALLOW_EXISTING:-}" = 1 ]; then echo "login exists already - password unchanged (ALLOW_EXISTING=1)"
  else echo "STOP: $(echo "$out" | head -c 160)"; echo "If this person's login really exists already, re-run with ALLOW_EXISTING=1."; exit 1; fi
  bash $SBQ sql "insert into members(project_id,email,role) values ('$proj','$email','$role') on conflict (project_id,email) do update set role=excluded.role" >/dev/null
  echo "member of $proj as $role"
elif [ "$cmd" = remove ]; then
  bash $SBQ sql "delete from members where project_id='$proj' and email='$email'" >/dev/null; echo "removed from $proj"
fi
