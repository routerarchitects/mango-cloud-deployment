#!/usr/bin/env bash
# update_openwifi_public_certs.sh
# Enable existing public REST and file uploader TLS settings only.
# Run relative to the script so invoking it from the repository root works too.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

for f in ./*.env ./.env; do
  [[ -f "$f" && ! -L "$f" ]] || continue
  case "${f#./}" in
    owgw.env|owsec.env|owprov.env|owfms.env|owanalytics.env|owsub.env)
      service='(RESTAPI|FILEUPLOADER)' ;;
    *) service='FILEUPLOADER' ;;
  esac

  prefix="^[[:blank:]]*#?[[:blank:]]*${service}_HOST_"
  grep -Eq "${prefix}(PORT|KEY_PASSWORD|ROOTCA|CERT|KEY)=" "$f" || continue
  echo "Updating public TLS settings in $f"
  # Use a delimiter other than | because the service expression uses alternation.
  sed -i -E '
    s@^[[:blank:]]*#[[:blank:]]*('"$service"'_HOST_(PORT|KEY_PASSWORD|ROOTCA|CERT|KEY)=)@\1@
    s@^([[:blank:]]*'"$service"'_HOST_ROOTCA=[^[:space:]]*/certs/)[[:alnum:]_.-]+@\1restapi-public-ca.pem@
    s@^([[:blank:]]*'"$service"'_HOST_CERT=[^[:space:]]*/certs/)[[:alnum:]_.-]+@\1restapi-public-cert.pem@
    s@^([[:blank:]]*'"$service"'_HOST_KEY=[^[:space:]]*/certs/)[[:alnum:]_.-]+@\1restapi-public-key.pem@
  ' "$f"
done

echo "Verify the settings with docker compose config -q in the docker-compose directory."
