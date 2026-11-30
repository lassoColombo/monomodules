# gmail-filters

Keep Gmail filters and labels as a [gmailctl](https://github.com/mbrt/gmailctl) config in git,
and push it with access to the mailbox that lasts only for the push.

```nu
gmail-filters push gmailctl/me                # test, show the diff, ask, apply, revoke the token
gmail-filters push gmailctl/me --yes          # without asking
gmail-filters diff gmailctl/me                # what a push would change, nothing applied
gmail-filters diff gmailctl/me --keep-token   # keep the token for the push that follows
gmail-filters revoke-token gmailctl/me        # revoke a token kept with --keep-token
```

A config directory is what gmailctl calls one: `config.jsonnet`, the rules and labels, and
`credentials.json`, the OAuth client gmailctl signs in with. A push runs the config's tests first,
and a failing test stops it before anything reaches Gmail. It then signs in, prints the diff
between Gmail and the config, asks, applies, checks that Gmail now matches, and revokes the token
at Google before deleting it. Between pushes nothing can read or change the mailbox.

```nu
gmail-filters push gmailctl/me
# Filters:
# --- Current
# +++ TO BE APPLIED
# +* Criteria:
# +    from: satispay.com
# +  Actions:
# +    archive
# +    apply label: Notifiche
# Apply these changes to Gmail? [y/N] y
# => {applied: true, diff: "Filters: ...", token: revoked}
```

Signing in happens only when the directory has no `token.json`: gmailctl prints a link, the
browser asks which account and which permissions (labels, and basic settings for the filters),
and Google sends the token back to gmailctl on localhost. With the default, every push signs in
again; `--keep-token` skips the revoke, for a `diff` followed by a `push`, and `token` in the
result says what happened to it: `revoked`, `kept`, `already invalid` when Google no longer
knew it, or `none`.

The config is the source of truth. A filter changed in Gmail's settings shows up in the next diff
and goes back to what the config says on the next push, so change filters in the file only.

## Labels

When the config lists `labels`, gmailctl manages them all: one that exists in Gmail but not in
the list would be deleted, and with it the label on every message that has it. gmailctl refuses
that unless it is called with `--remove-labels`, which this module never passes, so a push that
would delete a label fails and changes nothing. List every label you want to keep, those created
by hand included. To delete one, delete it in Gmail and then from the list.

## Tests

gmailctl runs the `tests` of the config against its rules, without Gmail:

```jsonnet
tests: [
  {
    name: 'replies from applicant tracking systems stay in the inbox',
    messages: [{ from: 'no-reply@ashbyhq.com', to: ['me@gmail.com'] }],
    actions: { labels: ['Jobs/Applications'], markImportant: true },
  },
],
```

It cannot evaluate a raw `query`, such as `category:promotions`: rules made of one are left out
of the tests with a warning, and their messages are expected to get no actions from them.

## Configure

The OAuth client belongs to a Google Cloud project of yours:

1. Create a project in the Google Cloud console and enable the Gmail API.
2. Configure the OAuth consent screen as External, in Testing, with your address as a test user.
   An app in Testing needs no verification by Google; its consent page warns that Google has not
   verified it.
3. Create an OAuth client of type Desktop app, download its JSON as `credentials.json` into the
   config directory, and keep it out of git together with `token.json`:

```gitignore
**/credentials.json
**/token.json
```

The client alone gives no access to anything: access starts when you allow it in the browser
and ends when the token is revoked.

## Installation

```nu
# with this directory in one of your NU_LIB_DIRS
use gmail-filters
```

Needs `gmailctl` on the `PATH` (`brew install gmailctl`).
