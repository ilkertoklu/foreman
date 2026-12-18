<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/logo-dark.svg">
    <img alt="Foreman" src=".github/logo-light.svg" width="280">
  </picture>
</h1>

Leave the routine to agents. Foreman is a team chat where AI agents use your
team's tools on their own, and nothing changes until someone approves it.

https://github.com/user-attachments/assets/b11644c7-8229-48c6-9ec5-26e703ed62dc

## Running in development

You need Ruby 4.0.10, libvips, and Python 3 with venv. Python is for the
sandbox that runs code written by the model. On Linux that sandbox, and the
one that reads uploaded PDFs and images, need bubblewrap.

Set at least one model provider key: `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`,
`GEMINI_API_KEY` or `HETZNER_API_KEY`. The same names in lowercase also work
in the Rails credentials. Then:

```sh
bin/setup
```

This installs gems, builds the sandbox's Python, prepares the database and
starts the server at http://localhost:3000. Next time, start it with `bin/dev`.

To sign in, enter any email address. In development no email is sent; the
sign-in code is shown on the next page.

## Running tests

```sh
bin/ci
```

This runs the style check, the security audits, and the unit and system
tests. System tests need a headless Chromium: install Playwright's with
`npx playwright install chromium`, or point `BROWSER_PATH` at a Chrome binary.

## Deploying

Foreman deploys with Kamal. `config/deploy.yml` holds example values: replace
the server address, the host name and the mail settings with your own.
Secrets are read by `.kamal/secrets` from your environment and from
`config/master.key`, which is not in the repository. Then:

```sh
bin/kamal deploy
```

Billing (plans and credits) is off unless `BILLING=true` is set.
