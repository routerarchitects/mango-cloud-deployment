# Mango Cloud - Open-Source TIP OpenLAN/OpenWiFi Cloud Controller

**Mango Cloud is an open-source OpenLAN/OpenWiFi cloud platform and cloud controller for managed Wi-Fi and connectivity operations.**

[Mango Cloud](https://www.mangowifi.cloud/) is developed by [Router Architects](https://www.routerarchitects.com/) to help ISPs, MSPs, OEMs, and system integrators build and operate open, extensible managed-connectivity platforms.

Mango Cloud provides a common cloud operations layer across OpenWiFi access points and OpenLAN connectivity infrastructure, with services for device provisioning, monitoring, firmware management, subscriber operations, topology, analytics, security, and operational workflows.

> **Own the platform. Avoid closed vendor lock-in. Extend it for your own services and workflows.**

## Why Mango Cloud?

Mango Cloud is designed for providers that want the flexibility of open networking without having to assemble and operate disconnected components themselves.

Key capabilities include:

* **Device lifecycle management** — provisioning, onboarding, configuration, monitoring, firmware management, and diagnostics
* **OpenWiFi management** — cloud management for compatible OpenWiFi access points and CPE
* **OpenLAN connectivity** — a common cloud operations layer across OpenWiFi access points(OWF), OpenLAN switches(OLS), and OpenLAN gateways(OLG).
* **Subscriber operations** — subscriber onboarding, device assignment, service lifecycle, and self-service workflows
* **Multi-tenant operations** — operators, tenants, locations, venues, hierarchies, and role-based workflows
* **Topology and analytics** — network topology, telemetry, operational analytics, and troubleshooting visibility
* **Open APIs** — API-driven integrations with OSS/BSS, billing, captive portals, CRM, support systems, and provider-specific workflows
* **Self-hosted deployment** — deploy and operate Mango Cloud using your own infrastructure and Docker Compose
  
## Who Is Mango Cloud For?

Mango Cloud is designed for:

- ISPs building residential and MDU Wi-Fi services
- MSPs delivering managed enterprise Wi-Fi
- OEMs and system integrators building OpenLAN/OpenWiFi solutions
- Connectivity providers that want an open alternative to closed cloud-managed networking platforms


## Managed Connectivity Use Cases

Mango Cloud can be used as the cloud operations layer for:

* Residential Wi-Fi
* MDU Wi-Fi
* Hospitality Wi-Fi
* Public Wi-Fi and hotspots
* MSP-managed enterprise Wi-Fi
* Edge IoT connectivity deployments
## Mango Cloud Architecture

![Mango Cloud component architecture](./mango-cloud-components.drawio.png)

The Mango Cloud deployment combines OpenWiFi cloud services with Router Architects-developed platform components and operational workflows.

The current Docker Compose stack includes:

| Component          | Role                                                              |
| ------------------ | ----------------------------------------------------------------- |
| `owgw`             | uCentral gateway and access-point communication                   |
| `owgw-ui`          | Wi-Fi controller user interface                                   |
| `owprov`           | Provisioning, inventory, subscriber, entity, and venue management |
| `owprov-ui`        | Provisioning and operations user interface                        |
| `owsec`            | Security and authentication services                              |
| `owfms`            | Firmware lifecycle management                                     |
| `owanalytics`      | Wi-Fi and network analytics                                       |
| `owsub`            | Subscriber self-service workflows                                 |
| `network-topology` | Network topology and connectivity visibility                      |
| `kafka`            | Inter-service messaging                                           |
| `postgresql`       | Persistent platform data                                          |

## Open-Source Components

Mango Cloud is built from public component repositories maintained under the Router Architects GitHub organization.

* [uCentral Gateway — OWGW](https://github.com/routerarchitects/ra-wlan-cloud-ucentralgw)
* [Wi-Fi Controller UI — OWGW UI](https://github.com/routerarchitects/ra-wlan-cloud-ucentralgw-ui)
* [Provisioning Service — OWPROV](https://github.com/routerarchitects/ra-wlan-cloud-owprov)
* [Provisioning UI — OWPROV UI](https://github.com/routerarchitects/ra-wlan-cloud-owprov-ui)
* [Analytics Service](https://github.com/routerarchitects/ra-wlan-cloud-analytics)
* [Security Service — OWSEC](https://github.com/routerarchitects/ra-wlan-cloud-ucentralsec)
* [Firmware Management Service — OWFMS](https://github.com/routerarchitects/ra-wlan-cloud-ucentralfms)
* [Subscriber Portal](https://github.com/routerarchitects/ra-wlan-cloud-userportal)
* [Network Topology Service](https://github.com/routerarchitects/ra-openlan-nw-topology)

Each component can be cloned and built independently, or the complete platform can be deployed using this repository.

## Deployment

See the [Mango Cloud v1.0.1 release notes](release-notes/v1.0.1.md) for service versions, changes and upgrade instructions. Docker Compose reads the image tags from `docker-compose/.env`.

This repository provides the Docker Compose configuration required to deploy the Mango Cloud stack.

It includes support for:

* Local development deployments
* Remote/cloud deployments
* Self-signed certificates for development
* Public certificates using Let's Encrypt
* Custom certificates
* Building and using your own Mango Cloud component images

For production deployments, review all certificate, credential, networking, and infrastructure settings before exposing the platform publicly.

## Learn More

* **Mango Cloud:** https://www.mangowifi.cloud/
* **Router Architects:** https://www.routerarchitects.com/
* **GitHub Organization:** https://github.com/routerarchitects

---

## Prerequisites

For an existing installation, see [upgrade and rollback](release-notes/v1.0.1.md#upgrade-an-existing-deployment) before changing files. These instructions assume a fresh Ubuntu server, Bash, a regular deployment account with sudo access and the Docker Compose plugin. For a remote installation, start with at least 8 GB of RAM.

Run the commands on the machine hosting the containers. For example, connect to a remote server using your actual account, key and address:

```bash
ssh -i ~/.ssh/cloud.pem deployer@cloud.example.com
```

### Install Docker Engine and Compose

Use the `docker compose` plugin (Compose V2 or later). The legacy `docker-compose` command alone cannot run this guide. Choose one package source.

**Fresh Ubuntu 22.04 with Ubuntu packages** — Enable the Universe repository and Ubuntu updates if needed. Install [docker-compose-v2](https://packages.ubuntu.com/jammy-updates/docker-compose-v2) alongside Docker Engine.

```bash
sudo apt update &&
  sudo apt install -y git openssl docker.io docker-compose-v2 &&
  sudo systemctl enable --now docker
```

If Ubuntu's `docker.io` is already installed and only Compose is missing, run `sudo apt update && sudo apt install -y docker-compose-v2`.

**Docker's official APT repository** — If you use Docker CE, follow the [Docker Engine installation guide](https://docs.docker.com/engine/install/ubuntu/) and install [docker-compose-plugin](https://docs.docker.com/compose/install/linux/). Keep this package source separate from Ubuntu's `docker.io` packages. Install Git and OpenSSL with `sudo apt install -y git openssl`.

### Verify Docker access

Docker group membership gives root-level access. For a trusted deployment account that needs access, run the following command, then log out and back in.

```bash
sudo usermod -aG docker "$(id -un)"
```

Run both checks without sudo before continuing.

```bash
docker info >/dev/null &&
  docker compose version
```

If Docker reports `unknown command: docker compose` or `unknown shorthand flag: 'q'` during configuration validation, check `docker compose version` first. If it fails, install the plugin matching your Docker package source above.

## Clone the release

Choose any directory owned by your deployment account. Run the remaining commands from the repository's `docker-compose` directory. If you reconnect, return to that directory and set the hostname again for remote setup.

```bash
mkdir -p "$HOME/openwifi-sdk"
cd "$HOME/openwifi-sdk"
git clone --branch release-mango/v1.0.1 https://github.com/routerarchitects/mango-cloud-deployment.git
cd mango-cloud-deployment/docker-compose
pwd -P
```

## Common configuration

Keep credentials, private keys and backups out of Git. Review the default database and service credentials before exposing the deployment.

### Firmware storage

In `owfms.env`, uncomment and set the bucket details. Store the firmware images and metadata in this bucket. Verify that device groups and types appear in both web interfaces.

```dotenv
S3_BUCKETNAME=<firmware-bucket-name>
S3_REGION=<aws-region>
S3_SECRET=<s3-secret-key>
S3_KEY=<s3-access-key>
S3_BUCKET_URI=s3.<aws-region>.amazonaws.com/<firmware-bucket-name>
FIRMWAREDB_MAXAGE=365
```

### Subscriber verification email

To enable verification emails, uncomment and configure these settings in `owsec.env`. This example uses a [Google app password](https://myaccount.google.com/apppasswords).

```dotenv
MAILER_ENABLED=true
MAILER_HOSTNAME=smtp.gmail.com
MAILER_USERNAME=sender@example.com
MAILER_PASSWORD=<app-password>
MAILER_SENDER=Mango Cloud <sender@example.com>
MAILER_PORT=587
MAILER_TEMPLATES=$OWSEC_ROOT/templates
```

### Device certificates

Follow the [certificate generation guide](https://github.com/routerarchitects/mango_cloud_cert_generation) for both local and remote installations. The device and controller must trust the appropriate issuing authority. Install these files in `certs/`:

- `clientcas.pem`, `issuer.pem` and `root.pem`
- `websocket-cert.pem` and `websocket-key.pem`

Keep the internal REST certificates in place. Choose **one** of the following setup paths.

## Local setup

On the computer running the browser, map `openwifi.wlan.local` to the Docker host. Use loopback only if both run on the same machine. Check any existing entry before changing it.

```bash
grep -Eq '^[[:space:]]*[^#[:space:]]+[[:space:]]+([^#]*[[:space:]])?openwifi\.wlan\.local([[:space:]]|$)' /etc/hosts ||
  echo '127.0.0.1 openwifi.wlan.local' | sudo tee -a /etc/hosts
getent hosts openwifi.wlan.local
```

Use the trusted local CA for HTTPS. Continue to [start and verify](#start-and-verify).

## Remote setup

### DNS and network access

Point the public hostname's A record to the server. If an AAAA record exists, ensure IPv6 reaches the same deployment. Replace both example values before continuing.

```bash
PUBLIC_HOSTNAME=cloud.example.com
EMAIL=admin@example.com
getent ahosts "$PUBLIC_HOSTNAME"
sudo apt install -y certbot python3
```

Review the host firewall and cloud security group. Allow only traffic needed for your deployment. Published Docker ports may also be reachable directly.

| Purpose | Ports | Intended sources |
| --- | --- | --- |
| SSH | TCP 22 | Administrators |
| Certbot standalone HTTP validation | TCP 80 | Public during issuance and renewal. Keep the port free for Certbot. |
| Controller and provisioning UIs | TCP 443, 8443 | Authorized users |
| Device connections | TCP 15002 | Managed devices |
| Service APIs and uploads | TCP 16001–16007, 16009 | Required clients and devices only |
| Optional remote terminal | TCP 5912, 5913 | Authorized operators and devices |
| Optional RADIUS | UDP 1812, 1813, 3799 | Trusted RADIUS peers only |

### Configure the public hostname

Back up the deployment configuration outside the checkout first. Run this once on a fresh deployment. The helper configures the six public REST services. The hostname replacement leaves internal service names intact.

```bash
bash ./update_openwifi_public_certs.sh &&
  sed -i "s|openwifi\.wlan\.local|$PUBLIC_HOSTNAME|g" ./*.env
```

In `docker-compose.yml`, replace the two Nginx certificate mounts in **both** `owgw-ui` and `owprov-ui` with the following lines. Preserve the other mounts and indentation.

```yaml
      - "./certs/restapi-public-cert.pem:/etc/nginx/restapi-cert.pem:ro"
      - "./certs/restapi-public-key.pem:/etc/nginx/restapi-key.pem:ro"
```

### Obtain and deploy the public certificate

Use the existing certificate if already issued. Otherwise run:

```bash
sudo certbot certonly --standalone --key-type rsa \
  --cert-name "$PUBLIC_HOSTNAME" -d "$PUBLIC_HOSTNAME" \
  -m "$EMAIL" --agree-tos --non-interactive
```

Check `sudo certbot certificates`. The certificate name must match the hostname used below. The example supports one deployment per host. Run the installation as the regular deployment account. It saves the username, absolute directory, hostname and Compose project name in a root-owned file, so renewal does not depend on root's home directory. Reinstall **both** the hook and its configuration when upgrading from a three-line configuration or changing the account, directory, project or domain. Export the original `COMPOSE_PROJECT_NAME` first if you used `-p`. Use the same project and environment files for interactive and unattended commands. This procedure requires Python 3 and a Compose V2 plugin supporting `--dry-run --progress plain`.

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

The hook verifies the hostname, server purpose, host trust chain using the intermediates in `fullchain.pem`, and matching private key before installing files in `certs/`. It sets the private key to mode 0600. Confirm that the container processes can read it. For a non-root service with a different UID, arrange a dedicated group and mode 0640 in the hook before use. Never make the key world-readable.

For initial installation, leave the target services stopped until the files are installed. After startup verify the TLS endpoints below. For renewal the hook locks the certificate directory and keeps a protected backup during replacement. It restores the previous files on handled failures and retries recreation of the original running services if necessary. Individual renames are atomic, but a power loss can interrupt the set. After an interruption inspect `certs/.renew.*/old` before retrying. Keep these private backups out of Git.

The hook verifies trust and hostname and checks the served SHA-256 certificate fingerprint on localhost for each recreated service using the published ports (443, 8443, 16001–16006 including the uploader, and 16009). Adjust the port map for custom bindings. Allow two minutes for TLS startup per deployment or recovery attempt. A successful handshake checks access to the matching key. Check application functionality separately. If recovery fails, preserve the logged backup, correct the underlying problem, restore the three files together with services stopped and restart only the previously running services. Reinstall the hook after updating this script.

### Automatic renewal

Check the existing Certbot scheduler with `systemctl list-timers --all | grep certbot`. For an apt installation using systemd, enable `sudo systemctl enable --now certbot.timer` if needed. Existing installations should follow the [upgrade procedure](release-notes/v1.0.1.md#upgrade-an-existing-deployment).

```bash
sudo certbot renew --cert-name "$PUBLIC_HOSTNAME" --dry-run
```

### Retry a blocked certificate deployment

Before replacing files, the hook checks the running targets against a Compose dry run and compares their local and running image IDs. Unsupported dry-run output, multiple replicas, pending changes or a busy maintenance lock block deployment. Use one container per service. Keep configuration and tags stable during renewal. Acquire the [maintenance lock](release-notes/v1.0.1.md#maintenance-lock) before editing live configuration, pulling replacement images or rolling back. The lock is advisory and all operators must use it.

If Certbot renewed the certificate but deployment failed, the live services may still serve the old certificate. Inspect the hook log, check the expiry and compare `docker compose ps -a` and `docker compose images` with the intended deployment. Revert pending changes or complete the controlled upgrade including migration. After releasing the lock, retry the **existing renewed lineage** promptly and verify the endpoints. Set `PUBLIC_HOSTNAME` to the configured certificate name first.

```bash
sudo env RENEWED_LINEAGE="/etc/letsencrypt/live/${PUBLIC_HOSTNAME:?}" \
  /etc/letsencrypt/renewal-hooks/deploy/mango-cloud &&
  bash verify-public-tls.sh "$PUBLIC_HOSTNAME"
```

## Start and verify

Keep users and external writers disconnected until the required PostgreSQL checks below pass. Run the following commands from the repository's `docker-compose` directory as the deployment account. The final command shows the last 50 log lines per service.

```bash
docker compose config -q &&
  docker compose pull &&
  docker compose up -d &&
  docker compose ps -a &&
  docker compose logs --tail=50
```

If the pull fails with `ghcr.io` and `denied: denied`, the remaining commands will not run. Other pulls may show `Interrupted`. For restricted images, use a GitHub account with package read access and a [personal access token (classic)](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) with `read:packages`. Authorize the token for organization SSO if required.

Run login separately. Enter your GitHub username, then paste the token at the password prompt. Configure a [Docker credential helper](https://docs.docker.com/reference/cli/docker/login/#credential-stores) to avoid unencrypted credential storage.

```bash
read -rp "GitHub username: " github_user
docker login ghcr.io -u "$github_user"
```

After login succeeds, retry the affected image (for example, `docker compose pull owsec`). If access is still denied, verify package permissions and the configured image tag. Once the pull succeeds, rerun the full startup block above.

For live logs use `docker compose logs -f`. Press Ctrl+C to stop following logs while the services continue running.

Check that the database is healthy, the Kafka initialization job exits successfully and the application services stay running. Confirm that a device connects and monitoring shows recent data.

| Interface | Local | Remote example |
| --- | --- | --- |
| Controller | https://openwifi.wlan.local | https://cloud.example.com |
| Provisioning | https://openwifi.wlan.local:8443 | https://cloud.example.com:8443 |

For a fresh installation using the default account, sign in with `tip@ucentral.com` and `openwifi`. **Change the password immediately** before allowing other users to reach the deployment.

### Required PostgreSQL checks for fresh installations

Keep client access blocked until verification completes. OWAnalytics creates the boards table on startup. Wait for that table before stopping the writer. Run these commands from the Compose directory using the bundled PostgreSQL service. Pause any other board writers. Use the same Compose project name used at startup. If you used `-p`, export that name as `COMPOSE_PROJECT_NAME` for all commands including the helper. The helper checks the running PostgreSQL container's Compose working directory before applying SQL.

```bash
docker compose exec -T postgresql sh -ec 'psql -X -v ON_ERROR_STOP=1 -U "$OWANALYTICS_DB_USER" -d "$OWANALYTICS_DB" -c "SELECT 1 FROM public.boards LIMIT 0"' &&
  docker compose stop owanalytics &&
  bash ensure-board-rules.sh &&
  docker compose start owanalytics &&
  docker compose ps -a
```

If the table is missing, inspect OWAnalytics logs and wait for initialization. On migration failure keep writes paused and follow the [recovery procedure](release-notes/v1.0.1.md#board-migration). The script checks both definitions in a transaction and leaves existing rows untouched. Confirm monitoring and board operations after restart before admitting users.

### Test certificate deployment after startup (remote only)

After successful renewal, Certbot invokes the hook for the matching certificate. It recreates running REST services and UIs, briefly interrupting access. It leaves stopped services, Kafka, PostgreSQL and Network Topology alone. Resolve pending Compose changes before testing. The hook rejects a dry run that would change containers. On Certbot versions supporting it, test the hook during a maintenance window with the stack running:

```bash
sudo certbot renew --cert-name "$PUBLIC_HOSTNAME" --dry-run --run-deploy-hooks
```

Check the hook output for the expected running services. A result of `Recreated: none` only tests file installation. Verify the active certificate, hostname and trust chain on the standard public ports.

```bash
bash verify-public-tls.sh "$PUBLIC_HOSTNAME"
```

A simulated renewal uses the active certificate. Repeat the checks after actual rotation.

## Service management and troubleshooting

- To inspect a service, use `docker compose logs --tail=100 owgw`. Replace `owgw` with the affected service.
- To apply configuration changes, run `docker compose config -q && docker compose up -d`. To stop the stack without removing containers, run `docker compose stop`.
- If the UI fails, check DNS, firewall rules, the Nginx mounts and the OWSEC URL in both UI environment files.
- If renewal fails, inspect `sudo journalctl -u certbot.service` and `/var/log/letsencrypt/letsencrypt.log`. After fixing a failed deployment, rerun the manual hook command above. Compare the served certificate with the installed certificate on both UI ports:

```bash
openssl x509 -in certs/restapi-public-cert.pem -noout -serial -enddate
for port in 443 8443; do
  openssl s_client -connect "$PUBLIC_HOSTNAME:$port" -servername "$PUBLIC_HOSTNAME" </dev/null |
    openssl x509 -noout -serial -enddate
done
```
