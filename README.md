# heroku (shell edition)

A single-file Heroku CLI with no dependencies on macOS. It only uses what macOS
15 (Sequoia) and later ship: `/bin/bash` 3.2, `curl`, `jq`, `openssl`,
`security` and `open`. It also runs on Linux with bash, curl and jq.

## Install

```bash
brew install dentarg/tap/heroku-sh
```

It installs `heroku`, so uninstall `dentarg/tap/heroku` or `heroku/brew/heroku`
first. Without Homebrew, copy the script onto your `PATH`:

```bash
curl -fsSL -o /usr/local/bin/heroku https://raw.githubusercontent.com/dentarg/heroku-cli/shell-port/heroku
```

```bash
chmod +x /usr/local/bin/heroku
```

## Usage

```bash
heroku login
```

```bash
heroku help
```

Commands, flags and output follow the official CLI. Implemented topics:
`access`, `addons`, `apps`, `auth`, `buildpacks`, `config`, `domains`,
`drains`, `features`, `git`, `logs`, `maintenance`, `ps`, `regions`,
`releases` and `run`, plus the common aliases (`create`, `info`, `login`,
`scale`, `restart`, `rollback`, …).

The app is taken from `--app`, then `$HEROKU_APP`, then the `heroku` git
remote (or the one named by `--remote`).

## Credentials

Compatible with the official CLI, so either can log in for the other:

1. `HEROKU_API_KEY`
2. macOS Keychain, service `heroku-cli`, account from
   `~/.local/share/heroku/login.json` (skipped when `HEROKU_NETRC_WRITE=true`)
3. `~/.netrc`, machine `api.heroku.com`

`heroku login` uses the browser flow. For `git push` over HTTPS with Keychain
credentials, register the credential helper:

```bash
git config --global credential.https://git.heroku.com.helper '!heroku git:credentials'
```

## Environment

| Variable            | Purpose                                     |
| ------------------- | ------------------------------------------- |
| `HEROKU_API_KEY`    | API token, overrides stored credentials     |
| `HEROKU_APP`        | default app                                 |
| `HEROKU_API_URL`    | API base URL, default `https://api.heroku.com` |
| `HEROKU_NETRC_WRITE`| `true` stores credentials in `~/.netrc`     |
| `HEROKU_DEBUG`      | print each API request to stderr            |
| `NO_COLOR`          | disable colors                              |

## Limitations

- `heroku run` attaches through `openssl s_client`; stdin is streamed but
  `--exit-code` is not supported, and the command's exit status is not
  propagated.
- Plugins, autocomplete, `pg`, `redis`, `pipelines`, `spaces`, `certs`,
  `ci`, `container` and other less common topics are not ported.

## Development

```bash
shellcheck heroku test/test.sh
```

```bash
test/test.sh
```

The tests run the script against a mock Platform API (`test/mock_api.py`,
needs `python3`).
