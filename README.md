# Astra lab: validating the lean target on a Forge Hobby plan

A small, disposable environment to prove the proposal's claims before promising them:

- **Forge still builds the droplets**, but Terraform drives Forge (server, site, recipes) through the
  community provider [`madewithlove/laravelforge`](https://github.com/madewithlove/terraform-provider-laravelforge),
  so Forge gets plan, diff and drift detection like the rest of the infrastructure.
- **Terraform owns everything around the droplet**: VPC, database droplet, cloud firewalls,
  Cloudflare Tunnel, DNS and Zero Trust Access.
- **Only checked code deploys**: PR checks (tests, Pint, Semgrep, composer/npm audit, Gitleaks) gate
  a Forge deploy from GitHub Actions.
- **No inbound web traffic** on the app droplet (Cloudflare Tunnel), **admin access through
  Cloudflare Access**, and the **database on a private droplet** reachable only from the app.
- **Backups restore**: encrypted nightly dumps to Spaces, proven with a real restore.

It fits the **Forge Hobby plan (one server)**: Forge manages only the app droplet; the database
droplet is created by Terraform and does not count toward Forge's server limit.

```
terraform/      VPC, DB droplet, firewalls, Cloudflare, and Forge (forge.tf)
  cloud-init/   first-boot setup for the DB droplet (private binding, hardening, backups)
forge/          baseline hardening recipe, run by Forge when it provisions the server
app-ci/         GitHub Actions workflow to copy into the sample app repo
scripts/        restore-test.sh
```

## What you need

| | Notes |
|---|---|
| Forge Hobby, GitHub, DigitalOcean | You have these |
| **Spare domain on Cloudflare (Free plan)** | WAF, Tunnel and Access need a zone you control. Don't use a production domain |
| **Public** GitHub repo for a sample Laravel app | GitHub Free only enforces rulesets on public repos (or use GitHub Pro) |
| Terraform ≥ 1.6 | `brew install hashicorp/tap/terraform` |
| `cloudflared` on your Mac | For SSH through Access (step 4): `brew install cloudflared` |
| Step 5 only: Spaces bucket, `age`, `rclone`, Docker | `brew install age rclone`; Docker Desktop for the restore test |

Cost: app droplet + DB droplet at about US$6 each per month, billed hourly, plus Spaces at
about US$5/month if used. Tear down between sessions (see the end).

## Step 0: preflight

1. In Forge, create an **organisation API token**. Confirm the Hobby plan allows API access:
   `curl -s -H "Authorization: Bearer $TOKEN" https://forge.laravel.com/api/orgs` (or check the API
   page in Forge). **If Hobby has no API access, set `manage_forge = false`** and do the Forge parts
   by hand; everything else still works.
2. Note your Forge organisation slug and the ID of the DigitalOcean credential connected in Forge.
3. Copy Forge's published IP addresses from the Forge docs into `forge_ssh_cidrs`.
4. `cp terraform/terraform.tfvars.example terraform/terraform.tfvars` and fill it in.
5. Make sure no other server exists in your Forge account (Hobby allows one).

```bash
cd terraform
terraform init
terraform plan
```

**Record:** API access on Hobby (yes/no), and whether `plan` accepted the Forge settings.

## Step 1: Forge builds the app server from Terraform

```bash
terraform apply
```

This creates the VPC, the baseline recipe, the **Forge server** (Forge creates the droplet inside
the VPC and runs the recipe), the site (push-to-deploy off, isolated user, zero-downtime), the
database droplet, the cloud firewalls and the Cloudflare tunnel, DNS and Access apps.

Notes:
- Forge provisioning takes 10 to 15 minutes. If the droplet lookup or the site fails because the
  server is still provisioning, run `terraform apply` again.
- If Forge rejects `forge_server_size` or `forge_php_version`, the error shows the IDs it expects.
- The provider's server and site resources are the least-tested parts (per its author). Note any
  errors or odd plans; that's a result in itself.

**Record:** server created in the VPC (yes/no), recipe ran at provisioning (check Forge's recipe
log), site settings as configured, any provider errors.

## Step 2: app talks to the private database

1. `terraform output env_snippet`, plus `terraform output -raw db_password` and `redis_password`.
2. Paste those into the site's environment in Forge. **The provider has no `.env` resource**, so
   this stays manual; note it as a gap.
3. Laravel 11+: trust Cloudflare as a proxy in `bootstrap/app.php`:
   `->withMiddleware(fn ($m) => $m->trustProxies(at: '*'))`.
4. Deploy once from Forge; migrations run against the DB droplet.
5. From your Mac, `nc -vz <db public IP> 3306` must **time out**: the DB is not reachable publicly.

**Record:** migrations ran over the private network; DB unreachable from outside.

## Step 3: only checked code deploys

1. In the sample app repo, add `app-ci/ci.yml` as `.github/workflows/ci.yml`.
2. Create a `production` environment (Settings → Environments), limited to `main`, with:
   - secret `FORGE_DEPLOY_URL` = `terraform output -raw forge_deploy_url`
   - variable `APP_HOSTNAME` = your app hostname
3. Add a ruleset on `main` (Settings → Rules → Rulesets): require a pull request, block force
   pushes, and require the status checks `tests`, `lint`, `sast`, `sca`, `secrets`.
4. Open PRs that should fail: one adding an old vulnerable package (`composer require
   guzzlehttp/guzzle:7.4.0` or similar), one committing a fake AWS key. Then a clean PR, and merge it.

**Record:** failing PRs blocked from merging; the clean merge deployed; how Forge's deployment
history shows it. The trigger URL shows a trigger-URL deployment, not a named user. If named
attribution matters for Astra's audit log, test deploying through the organisation API with a
service-account token instead.

## Step 4: no inbound web, admin access through Cloudflare

1. Set `install_tunnel = true`, run `terraform apply`. A one-off Forge recipe installs the tunnel
   token; the tunnel shows as Healthy in Cloudflare Zero Trust.
2. Open `https://<app_hostname>`: served through the tunnel, WAF in front.
3. Set `public_web = false`, apply. `curl -m 5 http://<droplet public IP>` must now time out, while
   the site still works. **Run a Forge deploy** and confirm it still works.
4. TLS: Cloudflare terminates TLS; the tunnel talks HTTP to nginx on the server. Don't issue
   Let's Encrypt certificates in Forge: they need inbound port 80, which is now closed.
5. SSH through Access. Add your public key in Forge (server → SSH Keys, user `forge`), then in
   `~/.ssh/config`:
   ```
   Host <ssh_hostname>
     User forge
     ProxyCommand cloudflared access ssh --hostname %h
   ```
   `ssh <ssh_hostname>` opens a browser login (your Access email), then connects.
6. Set `admin_ssh_cidrs = []`, apply. Direct SSH from your IP now fails, Access SSH still works, and
   **Forge can still connect** (its IPs stay allowed). Visit `/horizon` (or any listed path):
   Cloudflare asks you to log in first.

**Record:** origin closed with the site up; Forge deploys and management unaffected; Access SSH
works; Forge SSH fallback works.

## Step 5: backups restore

Set this up **before** step 1 if you can: the DB droplet's first-boot setup only runs once.

1. `age-keygen -o ~/lab-backup.key`; put the `age1...` public key in `backup_age_recipient`.
2. Create a Spaces bucket and access keys; fill in `backup_bucket`, `spaces_access_key`,
   `spaces_secret_key`.
3. If the DB droplet already exists: `terraform apply -replace=digitalocean_droplet.db`, then
   redeploy so migrations run again (lab data is disposable).
4. Run a backup now instead of waiting for 02:15 UTC (needs your IP in `admin_ssh_cidrs`):
   `ssh root@<db public IP> /usr/local/sbin/db-backup.sh`
5. On your Mac, configure an rclone remote called `spaces` (`rclone config`, provider DigitalOcean
   Spaces), then:
   ```bash
   BUCKET=<bucket> AGE_KEY=~/lab-backup.key ./scripts/restore-test.sh
   ```

**Record:** the backup is encrypted (only the public key is on the server) and restores with
row counts matching.

## Step 6: infrastructure as code, for real

1. **Drift:** in Forge, turn on push-to-deploy for the site. `terraform plan` should show the drift;
   `terraform apply` turns it back off.
2. **Rebuild:** `terraform apply -replace=laravelforge_servers.app`. Forge deletes and recreates the
   server and site from code. Afterwards check the DigitalOcean console for an orphaned old droplet,
   re-paste the `.env`, and deploy from CI.
3. **New service as code:** to try a second site on the same server, copy the
   `laravelforge_sites.app` block with another hostname and repo and apply. A second server needs a
   paid Forge plan.

**Record:** drift detected and corrected; rebuild time end to end; anything that needed a manual
step (expect: `.env`).

## Teardown

```bash
terraform destroy
```

Then check: no servers left in Forge and no droplets left in DigitalOcean (delete strays by hand),
the Cloudflare tunnel and DNS records are gone, and delete the Spaces bucket if you made one. Revoke
the API tokens you created for the lab.

## Known gaps and assumptions

- **Provider maturity:** `madewithlove/laravelforge` is a small community provider. The registry
  serves 1.0.0; 1.0.1 to 1.1.0 (site import fixes) are on GitHub releases only. Servers and sites
  are its least-tested resources. `manage_forge = false` is the fallback.
- **`.env` is not managed** by the provider; it stays a manual step or a separate script.
- **Deploy attribution:** the trigger URL shows a trigger-URL deployment in Forge, not a person.
  The PR, approver and CI run live in GitHub.
- **Redis stands in for Valkey** on the DB droplet (Ubuntu 24.04 ships Redis); Valkey is a drop-in.
- **Secrets in lab state:** local Terraform state holds the DB passwords and tunnel token, and the
  tunnel token also sits in a Forge recipe. Fine for a disposable lab; production needs a locked
  remote backend and a secret store.
- **Forge IDs:** size and PHP identifiers, and Forge's published IP list, are taken from your
  account and Forge's docs. Check them rather than trusting the defaults.
