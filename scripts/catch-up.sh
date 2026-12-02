#!/usr/bin/env bash
# Catch up to the start of a module: copies the finished files of every earlier challenge
# into your repository, then tells you what to apply, push and set in GitHub.
#
#   scripts/catch-up.sh 4      # start Module 4 with Modules 2 and 3 done
#
# Module 1 (your repository, settings.tfvars, the runner) can't be skipped: do it first.
set -euo pipefail

MODULE="${1:-}"
case "$MODULE" in
  3 | 4 | 5 | 6 | 7) ;;
  *) echo "Usage: scripts/catch-up.sh <module>   (3, 4, 5, 6, or 7 for the optional containers module)" >&2; exit 1 ;;
esac

cd "$(git rev-parse --show-toplevel)"
SNAPSHOT="solutions/catch-up/module-$MODULE"
[ -d "$SNAPSHOT" ] || { echo "Can't find $SNAPSHOT. Run this from your commit-to-cloud-app repository." >&2; exit 1; }

if grep -q REPLACE_WITH infra/settings.tfvars; then
  echo "infra/settings.tfvars still has placeholders. Do \"Create your repository\" (Module 1) first." >&2
  exit 1
fi
[ -n "${TF_VAR_terraform_role_arn:-}" ] || { echo "TF_VAR_terraform_role_arn isn't set. Do \"Create your repository\" (Module 1) first, then run: source ~/.bashrc" >&2; exit 1; }

FILES=$(cd "$SNAPSHOT" && find . -type f | sed 's|^\./||' | sort)
echo "Catching up to the start of Module $MODULE. These files will be replaced:"
for f in $FILES; do
  if [ -f "$f" ] && ! cmp -s "$SNAPSHOT/$f" "$f"; then echo "  $f   (your version is different and will be overwritten)"; else echo "  $f"; fi
done
read -r -p "Continue? [y/N] " answer
[ "$answer" = "y" ] || [ "$answer" = "Y" ] || { echo "Nothing changed."; exit 0; }

for f in $FILES; do
  mkdir -p "$(dirname "$f")"
  cp "$SNAPSHOT/$f" "$f"
done
echo "Done. Copied $(echo "$FILES" | wc -l | tr -d ' ') files."

cat <<'EOF'

Next, in this order:

1. Apply the GitHub roles (they include every earlier challenge):

     terraform -chdir=infra/github-oidc init
     terraform -chdir=infra/github-oidc apply -var-file=../settings.tfvars

2. Commit and push:

     git add -A && git commit -m "Catch up" && git push

3. Check these GitHub settings (Settings > Secrets and variables > Actions > Variables):
EOF
echo "   - Repository variables AWS_ROLE_ARN (the github_actions_role_arn output) and AWS_REGION ($AWS_REGION)."
if [ "$MODULE" -ge 4 ]; then
  echo "   - Repository variable AWS_PR_ROLE_ARN (the github_pull_request_role_arn output)."
fi
if [ "$MODULE" -ge 5 ]; then
  echo "   - Environments dev and prod (Settings > Environments). prod has you as a required reviewer."
  echo "   - In each environment, the variable AWS_ROLE_ARN with that environment's role from the github_deploy_role_arns output."
fi
echo
echo "To print the role ARNs after step 1: terraform -chdir=infra/github-oidc output"
if [ "$MODULE" -ge 4 ]; then
  echo "The push in step 2 runs your Deploy workflow. Wait for it to finish (and approve prod, from Module 5 on) before you start Module $MODULE."
fi
