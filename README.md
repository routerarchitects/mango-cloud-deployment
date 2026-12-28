# Mango Cloud - Open-Source TIP OpenLAN/OpenWiFi Cloud Controller

[Mango Cloud](https://www.mangowifi.cloud/), developed by [Router Architects](https://www.routerarchitects.com/), provides self-hosted device provisioning, monitoring, firmware management, subscriber operations, network topology and analytics for managed OpenLAN/OpenWiFi networks.

![Mango Cloud component architecture](./mango-cloud-components.drawio.png)

| Component | Role |
| --- | --- |
| [OWGW](https://github.com/routerarchitects/ra-wlan-cloud-ucentralgw) | Gateway and device communication |
| [OWGW UI](https://github.com/routerarchitects/ra-wlan-cloud-ucentralgw-ui) | Controller UI |
| [OWPROV](https://github.com/routerarchitects/ra-wlan-cloud-owprov) | Provisioning and inventory |
| [OWPROV UI](https://github.com/routerarchitects/ra-wlan-cloud-owprov-ui) | Provisioning UI |
| [OWSEC](https://github.com/routerarchitects/ra-wlan-cloud-ucentralsec) | Security and authentication |
| [OWFMS](https://github.com/routerarchitects/ra-wlan-cloud-ucentralfms) | Firmware management |
| [OWAnalytics](https://github.com/routerarchitects/ra-wlan-cloud-analytics) | Monitoring and analytics |
| [OWSUB](https://github.com/routerarchitects/ra-wlan-cloud-userportal) | Subscriber operations |
| [Network Topology](https://github.com/routerarchitects/ra-openlan-nw-topology) | Connectivity and topology |
| Kafka | Inter-service messaging |
| PostgreSQL | Persistent data |

## Deployment

- **Fresh installation:** follow this README for local or remote setup.
- **Existing installation:** follow the [v1.0.1 upgrade guide](release-notes/v1.0.1.md#upgrade-an-existing-deployment) to retain data and configuration.
- [Release notes and component versions](release-notes/v1.0.1.md)

## Prerequisites

Use Ubuntu 22.04 or later, Bash, a sudo-enabled deployment account and Docker Compose V2 (remote: at least 8 GB RAM). Choose one Docker package source. For Ubuntu packages (enable Universe and updates if needed):

```bash
sudo apt update &&
  sudo apt install -y git openssl docker.io docker-compose-v2 &&
  sudo systemctl enable --now docker
```

For Docker CE, follow the [Docker installation guide](https://docs.docker.com/engine/install/ubuntu/) and install `docker-compose-plugin`, Git and OpenSSL instead. Do not mix package sources.

Allow the trusted deployment account to access Docker (root-level access), then log out and back in.

```bash
sudo usermod -aG docker "$(id -un)"
```

```bash
docker info >/dev/null && docker compose version
```

Use `docker compose`, not the legacy `docker-compose`. If you get an unknown command or `unknown shorthand flag: 'q'`, install the Compose V2 plugin for your Docker package source.

## Clone the release

```bash
mkdir -p "$HOME/openwifi-sdk"
cd "$HOME/openwifi-sdk"
git clone --branch release-mango/v1.0.1 https://github.com/routerarchitects/mango-cloud-deployment.git
cd mango-cloud-deployment/docker-compose
```

Run remaining commands from this directory. Stop on errors. Keep credentials and private keys out of Git. Use the same Compose project name throughout (export `COMPOSE_PROJECT_NAME` if using a custom name).

## Common configuration

**Firmware storage:** uncomment and configure the firmware bucket in `owfms.env`.

```dotenv
S3_BUCKETNAME=<firmware-bucket-name>
S3_REGION=<aws-region>
S3_SECRET=<s3-secret-key>
S3_KEY=<s3-access-key>
S3_BUCKET_URI=s3.<aws-region>.amazonaws.com/<firmware-bucket-name>
FIRMWAREDB_MAXAGE=365
```

**Subscriber verification email (optional):** uncomment and configure `owsec.env` if email verification is required.

```dotenv
MAILER_ENABLED=true
MAILER_HOSTNAME=smtp.gmail.com
MAILER_USERNAME=sender@example.com
MAILER_PASSWORD=<app-password>
MAILER_SENDER=Mango Cloud <sender@example.com>
MAILER_PORT=587
MAILER_TEMPLATES=$OWSEC_ROOT/templates
```

**Device certificates:** follow the [certificate generation guide](https://github.com/routerarchitects/mango_cloud_cert_generation) and place these files in `certs/`:

- `clientcas.pem`, `issuer.pem`, `root.pem`
- `websocket-cert.pem`, `websocket-key.pem`

Keep the internal REST certificates. Review database and service credentials before allowing external access. Choose local or remote setup below.

## Local setup

On the browser's machine, edit `/etc/hosts` (e.g. `sudo nano /etc/hosts`) and add or update the entry below (replace loopback with the Docker host IP if different).

```text
127.0.0.1 openwifi.wlan.local
```

```bash
getent hosts openwifi.wlan.local
```

Trust the local CA and continue to [start and verify](#start-and-verify).

## Remote setup

Point your public DNS hostname at the server (including IPv6 if configured). Replace the examples below.

```bash
PUBLIC_HOSTNAME=cloud.example.com
EMAIL=admin@example.com
getent ahosts "$PUBLIC_HOSTNAME"
sudo apt install -y certbot python3
```

Configure the firewall and cloud security group. Restrict published Docker ports to the required sources.

| Purpose | Ports | Sources |
| --- | --- | --- |
| SSH | TCP 22 | Administrators |
| Certbot standalone HTTP validation | TCP 80 | Public during issuance and renewal. Keep the port free for Certbot. |
| Controller and provisioning UIs | TCP 443, 8443 | Authorized users |
| Device connections | TCP 15002 | Managed devices |
| Service APIs and uploads | TCP 16001–16007, 16009 | Required clients and devices only |
| Optional remote terminal | TCP 5912, 5913 | Authorized operators and devices |
| Optional RADIUS | UDP 1812, 1813, 3799 | Trusted RADIUS peers only |

### Configure the public hostname

Back up configuration before editing. For a fresh installation, run:

```bash
bash update_openwifi_public_certs.sh &&
  sed -i "s|openwifi\.wlan\.local|$PUBLIC_HOSTNAME|g" ./*.env
```

In `docker-compose.yml`, replace the existing REST certificate and key mounts of **both** `owgw-ui` and `owprov-ui`:

```yaml
      - "./certs/restapi-public-cert.pem:/etc/nginx/restapi-cert.pem:ro"
      - "./certs/restapi-public-key.pem:/etc/nginx/restapi-key.pem:ro"
```

### Obtain and deploy the public certificate

If the certificate already exists, reuse it; otherwise issue one:

```bash
sudo certbot certonly --standalone --key-type rsa \
  --cert-name "$PUBLIC_HOSTNAME" -d "$PUBLIC_HOSTNAME" \
  -m "$EMAIL" --agree-tos --non-interactive
```

Check `sudo certbot certificates`. Use the matching certificate name for `PUBLIC_HOSTNAME`.

Install the renewal hook and its four-line configuration as the deployment account. This supports one deployment per host. Use the existing project name, live Compose directory and a Compose V2 plugin supporting dry-run.

```bash
test -f docker-compose.yml && test -d certs && test -n "$PUBLIC_HOSTNAME" &&
  project_name=$(docker compose config --format json | python3 -c 'import json,sys; print(json.load(sys.stdin)["name"])') &&
  [[ $project_name =~ ^[a-z0-9][a-z0-9_-]*$ ]] &&
  sudo install -d -m 0755 /etc/mango-cloud /etc/letsencrypt/renewal-hooks/deploy &&
  printf '%s\n' "$(id -un)" "$(pwd -P)" "$PUBLIC_HOSTNAME" "$project_name" |
    sudo install -m 0600 /dev/stdin /etc/mango-cloud/deployment.conf &&
  sudo install -m 0755 mango-cert-deploy.sh /etc/letsencrypt/renewal-hooks/deploy/mango-cloud &&
  sudo env RENEWED_LINEAGE="/etc/letsencrypt/live/$PUBLIC_HOSTNAME" \
    /etc/letsencrypt/renewal-hooks/deploy/mango-cloud
```

For fresh installation, leave services stopped until this succeeds. Reinstall both the hook and its configuration when updating the script or changing the deployment details. The hook installs the key with mode 0600; verify container access. If a non-root service requires access, configure a dedicated group and mode 0640 in the hook before use. Never make the key world-readable.

### Automatic renewal

Check the existing scheduler. For apt-based Certbot, enable its timer if needed. Do not add another scheduler.

```bash
systemctl list-timers --all | grep certbot
sudo systemctl enable --now certbot.timer
```

Certbot renews certificates before expiry using its normal renewal policy. After successful renewal, the hook validates the certificate, key and chain, then recreates only the running REST services and UIs, checking their TLS endpoints. Expect a brief interruption; stopped services, PostgreSQL, Kafka and Network Topology are unchanged.

## Start and verify

If GHCR requires authentication, log in with your GitHub username and a [classic PAT](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) with `read:packages` (SSO-authorized if required). Paste the token at the password prompt.

```bash
read -rp "GitHub username: " github_user
docker login ghcr.io -u "$github_user"
```

Keep external writers and users disconnected until database checks pass.

```bash
docker compose config -q &&
  docker compose pull &&
  docker compose up -d &&
  docker compose ps -a &&
  docker compose logs --tail=50
```

If a pull reports `denied: denied`, check GHCR login, package access and image tags, then retry the block. For live logs, use `docker compose logs -f`.

### Required PostgreSQL checks for fresh installations

Wait for OWAnalytics to create the boards table. Then install the required venue rules with all board writers paused:

```bash
docker compose exec -T postgresql sh -ec 'psql -X -v ON_ERROR_STOP=1 -U "$OWANALYTICS_DB_USER" -d "$OWANALYTICS_DB" -c "SELECT 1 FROM public.boards LIMIT 0"' &&
  docker compose stop owanalytics &&
  bash ensure-board-rules.sh &&
  docker compose start owanalytics &&
  docker compose ps -a
```

If the table is missing, wait for initialization or check OWAnalytics logs. If migration fails, keep writers stopped and follow [board migration recovery](release-notes/v1.0.1.md#board-migration). No existing board rows are changed by the migration.

### Test certificate deployment after startup (remote only)

With the stack running and no configuration changes pending, test Certbot and the hook during a maintenance window:

```bash
sudo certbot renew --cert-name "$PUBLIC_HOSTNAME" --dry-run --run-deploy-hooks &&
  bash verify-public-tls.sh "$PUBLIC_HOSTNAME"
```

Check the hook output for errors and the expected recreated services. `Recreated: none` tests file installation only. The dry run uses the active certificate; repeat TLS checks after real renewal. The verification script assumes the standard ports and all endpoints running.

### Check the deployment

PostgreSQL must be healthy, `init-kafka` must exit successfully, and application services must stay running.

| Interface | Local | Remote example |
| --- | --- | --- |
| Controller | https://openwifi.wlan.local | https://cloud.example.com |
| Provisioning | https://openwifi.wlan.local:8443 | https://cloud.example.com:8443 |

Default login: `tip@ucentral.com` / `openwifi`. Change the password immediately. Verify both UIs, authenticated APIs, firmware/device types, AP connectivity (if available), monitoring and board operations before allowing users.

## Service management and troubleshooting

Acquire the [maintenance lock](release-notes/v1.0.1.md#maintenance-lock) before changing live configuration, pulling images or rolling back on a remote deployment. Release it after changes are verified. Use one container per service.

| Task | Command or action |
| --- | --- |
| Service logs | `docker compose logs --tail=100 owgw` (replace service as needed) |
| Apply configuration | `docker compose config -q && docker compose up -d` |
| Stop services | `docker compose stop` |
| UI unavailable | Check DNS, firewall, certificate mounts and OWSEC URL in UI env files |
| Renewal logs | `sudo journalctl -u certbot.service` or `/var/log/letsencrypt/letsencrypt.log` |

### Retry a blocked certificate deployment

The hook refuses renewal deployment if maintenance is running or Compose configuration/image changes are pending. It restores the previous files and services on handled failures. If recovery fails or is interrupted, acquire the maintenance lock after the hook exits, stop the affected services, preserve and inspect the protected backup in `certs/.renew.*/old`, restore the three certificate files together and recover only previously running services. Check TLS before restoring access.

If Certbot has renewed but deployment was blocked, correct the problem (finish or roll back pending deployment changes), release the lock, then retry the existing lineage without forcing another issuance.

```bash
sudo env RENEWED_LINEAGE="/etc/letsencrypt/live/${PUBLIC_HOSTNAME:?}" \
  /etc/letsencrypt/renewal-hooks/deploy/mango-cloud &&
  bash verify-public-tls.sh "$PUBLIC_HOSTNAME"
```
