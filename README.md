# Astra lab: infrastructure repo for the lean target

This repo is a working model of how Astra would run hosting, small enough for a Forge Hobby plan:

| Repo | Owns | Changes by |
|---|---|---|
| **This one (infrastructure)** | *Where* apps run: each app's GitHub repo settings, Forge server and site, private DB droplet, firewalls, Cloudflare tunnel, DNS and Access | PR → plan posted to the PR → merge → approved apply |
| **One repo per app** (created by this one) | *What* runs: the Laravel code | PR → tests, Pint, Semgrep, composer/npm audit, Gitleaks → merge → Forge deploy |

**A new project starts here.** Add a `module` block to `terraform/apps.tf` and merge. Terraform
then creates the app's repo from a template, with the standard CI pipeline, a protected `main`,
a `production` environment and the Forge deploy URL already set, plus the Forge server and
site (Forge still builds the droplet), a private DB droplet reachable only from that app, and the
Cloudflare edge. Developers clone a repo that is secure and deployable from day one.

Forge still creates every app droplet and keeps its deployment log. Terraform drives Forge
through the community provider
[`madewithlove/laravelforge`](https://github.com/madewithlove/terraform-provider-laravelforge).

```
.github/workflows/terraform.yml   plan on PR, apply on merge, nightly drift check
terraform/
  apps.tf                one module block per app  <- new projects start here
  platform.tf            shared VPC, baseline recipe, settings passed to every app
  variables.tf           platform-wide settings
  backend.hcl            remote state in Spaces
  secrets.env            1Password references for local runs (no secrets)
  modules/app/           everything one app needs: github.tf, forge.tf, main.tf (DB, firewalls), cloudflare.tf
forge/recipe-baseline.sh baseline hardening, run by Forge when it provisions a server
app-ci/ci.yml            standard pipeline written into every new app repo
scripts/restore-test.sh  proves a backup restores
```

## What you need

| | Notes |
|---|---|
| Forge Hobby, GitHub, DigitalOcean | You have these. Hobby allows one server, so the lab runs one app |
| **Spare domain on Cloudflare (Free plan)** | Don't use a production domain |
| **Sample Laravel app repo, marked as a template** | New app repos are created from it (step 1) |
| **GitHub fine-grained token** for Terraform | Resource owner: you. All repositories. Read and write: Administration, Contents, Environments, Secrets, Variables, Workflows |
| **Two private Spaces buckets** | One for Terraform state, one for backups (optional). A Spaces key per bucket |
| Terraform ≥ 1.10 | `brew install hashicorp/tap/terraform` |
| 1Password CLI | `brew install 1password-cli`; keeps tokens out of files |
| `cloudflared`; for backups `age`, `rclone`, Docker | `brew install cloudflared age rclone` |

Cost: app droplet + DB droplet at about US$6 each per month, billed hourly, plus Spaces at
about US$5/month. Tear down between sessions.

## Tokens never touch the repo

Locally, tokens live in 1Password and `op run` injects them for one command. `secrets.env` holds
only `op://` references. In CI, the same names come from GitHub secrets. `terraform.tfvars` holds
non-secret settings only, and is gitignored here because this lab repo is public.

```bash
cd terraform
op run --env-file=secrets.env -- terraform plan
```

## Step 0: preflight

1. Forge: create an **organisation API token** and check Hobby allows API access:
   `curl -s -H "Authorization: Bearer $TOKEN" https://forge.laravel.com/api/orgs`.
   **If not, set `manage_forge = false`** and create the server and site in Forge by hand, with the
   server named `astra-lab`; everything else still works.
2. Note your Forge organisation slug and the ID of the DigitalOcean credential in Forge. Make sure
   no other server exists in Forge (Hobby allows one).
3. Create the 1Password item `astra-lab` with the fields named in `secrets.env`.
4. Create the state bucket and put its name in `backend.hcl`.
5. `cp terraform.tfvars.example terraform.tfvars` and fill it in, including Forge's published IPs.
6. Init, then check state locking: start `plan` in two terminals at once. The second should report
   the state is locked.

```bash
op run --env-file=secrets.env -- terraform init -backend-config=backend.hcl
op run --env-file=secrets.env -- terraform plan
```

**Record:** API access on Hobby; whether Spaces supports `use_lockfile` (if not: HCP Terraform's
free tier as the state backend, or rely on CI's concurrency group and never apply locally).

## Step 1: the template app

1. `laravel new astra-lab-app`, add a seeder that creates a few rows, push to a **public** repo.
2. In its settings, tick **Template repository**. Set `lab_template_repository` to it.
3. Forge's GitHub connection must be able to see repos you create (check in Forge → Source Control).

## Step 2: first apply (bootstrap, from your laptop)

```bash
op run --env-file=secrets.env -- terraform apply
```

This creates the VPC and baseline recipe, then the `astra-lab` app:
- a new **`astra-lab` repo** from the template, with `ci.yml`, the `protect-main` ruleset, the
  `production` environment (main only), the `FORGE_DEPLOY_URL` secret and `APP_HOSTNAME`;
- the **Forge server** (Forge creates the droplet in the VPC and runs the baseline recipe) and
  **site** (push-to-deploy off, isolated user, zero-downtime);
- the **DB droplet**, the **firewalls**, and the **Cloudflare** tunnel, DNS and Access apps.

Forge provisioning takes 10 to 15 minutes. If the droplet lookup or site fails because the server
is still provisioning, run apply again. If Forge rejects the size or PHP version, the error shows
the IDs it expects.

**Record:** repo created with all settings (check Settings → Rules, Environments); server in the
VPC; recipe ran (Forge's recipe log); site settings as coded; any provider errors (servers and
sites are the provider's least-tested resources).

## Step 3: app talks to the private DB, and only checked code deploys

1. Paste the DB settings into the site's environment in Forge:
   `terraform output -json env_snippets | jq -r .lab`, passwords from
   `terraform output -json app_secrets | jq -r .lab.db_password` (and `.redis_password`).
   **`.env` stays manual**: the provider has no resource for it.
2. In the new app repo, open a PR adding Cloudflare as a trusted proxy in `bootstrap/app.php`:
   `->withMiddleware(fn ($m) => $m->trustProxies(at: '*'))`. Checks run; merge it. CI deploys
   through Forge and the smoke check passes. Migrations and seed run on the DB droplet.
3. Open PRs that must be blocked: a failing test; bad formatting; `eval($_GET['x']);` in a
   controller; `composer require guzzlehttp/guzzle:7.4.0`; a fake `AKIA...` key; one that removes
   the `if:` on the deploy job (must not deploy: `production` only allows `main`).
4. Try `git push origin main` and a force push: both rejected.
5. From your Mac: `nc -vz <db public IP> 3306` times out.

**Record:** each bad PR blocked by the right check; the clean merge deployed; how Forge's history
shows CI deploys (trigger URL, not a named user).

## Step 4: switch this repo to GitOps

From here, infrastructure changes go through PRs to this repo; nobody applies from a laptop.

1. **Repository secrets** (Settings → Secrets and variables → Actions), used by plan and drift:
   `TF_VAR_DO_TOKEN`, `TF_VAR_CLOUDFLARE_API_TOKEN`, `TF_VAR_FORGE_API_TOKEN`,
   `INFRA_GITHUB_TOKEN`, `STATE_ACCESS_KEY_ID`, `STATE_SECRET_ACCESS_KEY` (and
   `TF_VAR_SPACES_ACCESS_KEY` / `TF_VAR_SPACES_SECRET_KEY` for backups). Use read-only tokens where
   the service offers them (DigitalOcean and Cloudflare do; check Forge).
2. **Environment `infrastructure`**: deployment branches `main` only, required reviewer: you. Add the
   same secret names with **write** tokens; environment secrets override repository secrets in
   the apply job.
3. **Repository variable `TFVARS`**: the contents of your `terraform.tfvars`.
4. **Ruleset on `main`**: require a pull request, block force pushes.
5. Test it with a harmless change, e.g. add `"queues"` to the lab's `protected_paths` in
   `apps.tf`:
   - the PR gets a comment with the plan;
   - merge, approve the `infrastructure` deployment, and the apply job runs.
6. Test the guard: a PR that changes the lab's `name` plans a server replacement and fails until
   you add the `allow-destroy` label. Close it unmerged.

**Record:** plan visible on the PR; apply only after approval; destructive change blocked.

## Step 5: no inbound web, admin through Cloudflare (each a PR)

1. PR: `install_tunnel = true` in `apps.tf`. After the apply, the tunnel shows Healthy in
   Cloudflare Zero Trust and `https://app.<zone>` is served through it.
2. PR: `public_web = false`. `curl -m 5 http://<app public IP>` and
   `curl -m 5 -H "Host: app.<zone>" http://<app public IP>` time out while the site works. Run a
   Forge deploy and confirm it still works. Don't issue Let's Encrypt certificates in Forge from
   now on: they need inbound port 80. Cloudflare terminates TLS.
3. SSH through Access: add your key in Forge (server → SSH Keys, user `forge`), then in
   `~/.ssh/config`:
   ```
   Host ssh.<zone>
     User forge
     ProxyCommand cloudflared access ssh --hostname %h
   ```
4. Set `admin_ssh_cidrs = []` (update the `TFVARS` variable, then merge a PR touching `terraform/` or apply
   locally; in a private repo it is simply a PR to `terraform.tfvars`). Direct SSH fails; Access SSH works; Forge still connects. `/horizon` asks for a
   Cloudflare login.

**Record:** origin closed with the site up; Forge deploys, SSH and management unaffected.

## Step 6: backups restore

Set up before step 2 if you can: the DB droplet's first-boot setup only runs once.

1. `age-keygen -o ~/lab-backup.key`; put the `age1...` public key in `backup_age_recipient` and the
   bucket in `backup_bucket`; add the backup bucket's Spaces key to 1Password and the secrets.
2. If the DB droplet already exists: PR with `-replace` isn't possible, so run
   `op run --env-file=secrets.env -- terraform apply -replace=module.lab.digitalocean_droplet.db`
   (lab data is disposable), then redeploy so migrations run again.
3. Run a backup now (needs your IP in `admin_ssh_cidrs`):
   `ssh root@<db public IP> /usr/local/sbin/db-backup.sh`
4. Configure an rclone remote called `spaces`, then:
   `BUCKET=<bucket> AGE_KEY=~/lab-backup.key ./scripts/restore-test.sh`

**Record:** only the public key is on the server; restore succeeds with row counts matching.

## Step 7: drift, rebuild, new project

1. **Drift:** in Forge, turn on push-to-deploy for the site. Run the drift check (Actions →
   Infrastructure → Run workflow): it fails and shows the change. Re-apply `main` (merge any PR touching
   `terraform/`, or apply locally) and push-to-deploy is off again.
2. **Rebuild:** `terraform apply -replace=module.lab.laravelforge_servers.app` (locally, as a
   deliberate break-glass action). Forge recreates the server and site from code. Check for an
   orphaned old droplet, re-paste `.env`, deploy from CI. **Time it.**
3. **New project:** read the commented `module "billing"` block in `apps.tf`. On Hobby you can't
   add a second server; to see the full flow, take a one-month paid Forge plan, uncomment it and
   open a PR.

**Record:** drift detected and corrected; rebuild time end to end; every manual step (expect `.env`).

## Teardown

```bash
op run --env-file=secrets.env -- terraform destroy
```

The app repo is **archived, not deleted** (`archive_on_destroy`); delete it by hand if you want to
re-run the lab with the same name. Then check: no servers in Forge, no droplets in DigitalOcean,
the Cloudflare tunnel and DNS records gone. Empty and delete the Spaces buckets, and revoke the
tokens created for the lab.

## Known gaps and assumptions

- **Provider maturity:** `madewithlove/laravelforge` is a small community provider. The registry
  serves 1.0.0; 1.0.1 to 1.1.0 (site import fixes) are on GitHub only. Servers and sites are its
  least-tested resources. `manage_forge = false` is the fallback.
- **`.env` is not managed** by the provider; it stays a manual step in Forge.
- **The standard `ci.yml` is written once** when an app repo is created. Later changes to it reach
  existing apps as normal PRs; enforcing one workflow centrally needs GitHub Enterprise.
- **Existing apps** come in with `terraform import` (repo, Forge server and site), then get
  tightened in later PRs, so nothing changes on the day of the move.
- **Deploy attribution:** the trigger URL shows a trigger-URL deployment in Forge, not a person.
  The PR, approver and CI run are in GitHub.
- **Secrets in state:** DB passwords, tunnel tokens and deploy URLs are in the state file (private
  bucket) and the tunnel token also sits in a Forge recipe. Production needs a scoped, encrypted
  state bucket and ideally a secret store for the tunnel token.
- **Public lab repo:** plans posted to PRs are public. Astra's real infrastructure repo must be
  private (GitHub Team for rulesets and environment reviewers on private repos), and can then
  commit `terraform.tfvars` instead of using the `TFVARS` variable.
- **Redis stands in for Valkey** on DB droplets (Ubuntu 24.04 ships Redis); Valkey is a drop-in.
- **Forge IDs** (size, PHP) and Forge's published IPs come from your account and Forge's docs.
