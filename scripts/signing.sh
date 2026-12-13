# Picks the certificate SafeClean is signed with. Sourced by build-app.sh and make-dmg.sh.
#
#   (nothing set)                     the "Developer ID Application" certificate in your keychain from
#                                     the team in Packaging/Signing.env, or a local (ad-hoc)
#                                     signature if there is none
#   SAFECLEAN_SIGN_IDENTITY="…"       the certificate whose name or SHA-1 contains this text
#   SAFECLEAN_SIGN_IDENTITY=-         always a local (ad-hoc) signature
#   SAFECLEAN_TEAM_ID="…"             use this team instead of the one in Packaging/Signing.env
#
# Sets SIGN_ID (certificate SHA-1, or "-") and SIGN_NAME (its name, for messages).

TEAM_ID=""
TEAM_NAME=""
SIGNING_ENV="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/Packaging/Signing.env"
if [ -f "$SIGNING_ENV" ]; then
  # shellcheck source=../Packaging/Signing.env
  source "$SIGNING_ENV"
fi
if [ -n "${SAFECLEAN_TEAM_ID:-}" ]; then
  TEAM_ID="$SAFECLEAN_TEAM_ID"
fi

choose_signing_identity() {
  local wanted="${SAFECLEAN_SIGN_IDENTITY:-}"
  if [ "$wanted" = "-" ]; then
    SIGN_ID="-"; SIGN_NAME="local (ad-hoc)"; return 0
  fi

  # Lines look like:   1) 6972436615D940C42F0DC334E6C80A41AC966300 "Apple Development: …"
  local all matches team=""
  all="$(security find-identity -v -p codesigning 2>/dev/null | grep -E '^ *[0-9]+\) [0-9A-F]{40} "' || true)"
  if [ -n "$wanted" ]; then
    matches="$(printf '%s\n' "$all" | grep -F -- "$wanted" || true)"
    if [ -z "$matches" ]; then
      echo "No signing certificate in your keychain matches \"$wanted\"." >&2
      return 1
    fi
  else
    matches="$(printf '%s\n' "$all" | grep -F '"Developer ID Application: ' || true)"
    # Only the assigned team's certificate: its name ends in "(TEAMID)" and holds the team name.
    if [ -n "$TEAM_ID" ]; then
      team="team ${TEAM_NAME:+$TEAM_NAME }($TEAM_ID)"
      matches="$(printf '%s\n' "$matches" | grep -F "($TEAM_ID)\"" || true)"
    elif [ -n "$TEAM_NAME" ]; then
      team="team \"$TEAM_NAME\""
      matches="$(printf '%s\n' "$matches" | grep -F -- "$TEAM_NAME" || true)"
    fi
    if [ -z "$matches" ]; then
      if [ -n "$team" ]; then
        echo "Note: no Developer ID Application certificate for $team in your keychain, so this build gets a local (ad-hoc) signature." >&2
      fi
      SIGN_ID="-"; SIGN_NAME="local (ad-hoc)"; return 0
    fi
  fi

  if [ "$(printf '%s\n' "$matches" | grep -c .)" -gt 1 ]; then
    echo "More than one certificate fits. Choose one, for example:" >&2
    printf '%s\n' "$matches" | sed -E 's/^ *[0-9]+\) ([0-9A-F]{40}) "(.*)"$/  SAFECLEAN_SIGN_IDENTITY=\1   (\2)/' >&2
    return 1
  fi
  SIGN_ID="$(printf '%s\n' "$matches" | sed -E 's/^ *[0-9]+\) ([0-9A-F]{40}) .*/\1/')"
  SIGN_NAME="$(printf '%s\n' "$matches" | sed -E 's/^[^"]*"(.*)"$/\1/')"
}
