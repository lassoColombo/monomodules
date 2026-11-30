# Keep Gmail filters and labels as a gmailctl config, and push it with access that lasts only for
# the push: authorize, test, show the diff, apply, then revoke the token.

const revoke_endpoint = "https://oauth2.googleapis.com/revoke"

# The config directory, checked for what gmailctl needs before it talks to Gmail.
def config-dir [dir: path]: nothing -> path {
  let dir = $dir | path expand
  if not ($dir | path join config.jsonnet | path exists) {
    error make --unspanned {msg: $"($dir) has no config.jsonnet"}
  }
  if not ($dir | path join credentials.json | path exists) {
    error make --unspanned {msg: $"($dir) has no credentials.json: put the OAuth client of your Google Cloud project there, see the readme"}
  }
  $dir
}

def run-gmailctl [dir: path, ...args: string]: nothing -> record {
  ^gmailctl --color=never --config $dir ...$args | complete
}

def fail [what: string, result: record] {
  let output = [$result.stdout $result.stderr] | str join "\n" | str trim
  error make --unspanned {msg: $"($what) failed:\n($output)"}
}

# Run the config's tests: a broken rule stops the push before anything reaches Gmail.
def run-tests [dir: path]: nothing -> nothing {
  let result = run-gmailctl $dir test
  if $result.exit_code != 0 {
    # the warning about rules on category:* that gmailctl cannot evaluate comes before every result
    let report = [$result.stdout $result.stderr] | str join "\n" | lines
    | where {|line| $line !~ '^(WARNING: \d+ filters are excluded|multiple errors|- cannot evaluate criteria)' }
    | str join "\n" | str trim
    error make --unspanned {msg: $"the config's tests failed, nothing was sent to Gmail:\n($report)"}
  }
}

# Ask Google for a token when there is none. gmailctl prints a link and waits for the browser to
# come back to it on localhost, so this runs attached to the terminal.
def authorize [dir: path]: nothing -> nothing {
  if ($dir | path join token.json | path exists) { return }
  print -e "No token: open the link below and allow access to labels and settings."
  ^gmailctl --config $dir init
  if not ($dir | path join token.json | path exists) {
    error make --unspanned {msg: "authorization did not complete: no token was saved"}
  }
}

# Revoke the token at Google, which ends the grant, then delete it.
def revoke [dir: path]: nothing -> string {
  let file = $dir | path join token.json
  if not ($file | path exists) { return "none" }
  let token = open --raw $file | from json
  let response = http post --full --allow-errors --content-type application/x-www-form-urlencoded $revoke_endpoint {
    token: ($token.refresh_token? | default $token.access_token?)
  }
  rm $file
  # 400 is Google's answer for a token that is already revoked or expired
  match $response.status {
    200 => "revoked"
    400 => "already invalid"
    _ => (error make --unspanned {msg: $"token deleted, but Google answered HTTP ($response.status) to the revoke: revoke the grant at https://myaccount.google.com/permissions"})
  }
}

# Run `task` with a token, and revoke it afterwards, whatever happens, unless `keep`.
def with-access [dir: path, keep: bool, task: closure]: nothing -> record {
  authorize $dir
  let outcome = try { {result: (do $task)} } catch {|err| {error: $err.msg} }
  let token = if $keep { "kept" } else { revoke $dir }
  if "error" in $outcome { error make --unspanned {msg: $"($outcome.error)\n\(token: ($token)\)"} }
  $outcome.result | insert token $token
}

def diff-text [dir: path]: nothing -> string {
  let result = run-gmailctl $dir diff
  if $result.exit_code != 0 { fail "gmailctl diff" $result }
  $result.stdout | str trim
}

# Show what a push would change in Gmail: empty when Gmail already matches the config.
export def diff [
  dir: path      # the gmailctl config directory: config.jsonnet and credentials.json
  --keep-token  # keep the token for the next command instead of revoking it
]: nothing -> record<diff: string, token: string> {
  let dir = config-dir $dir
  with-access $dir $keep_token { {diff: (diff-text $dir)} }
}

# Test the config, show the diff, ask, and apply it to Gmail; then revoke the token.
export def push [
  dir: path      # the gmailctl config directory: config.jsonnet and credentials.json
  --yes (-y)    # apply without asking
  --keep-token  # keep the token for the next command instead of revoking it
]: nothing -> record<applied: bool, diff: string, token: string> {
  let dir = config-dir $dir
  run-tests $dir
  with-access $dir $keep_token {
    let changes = diff-text $dir
    if ($changes | is-empty) { return {applied: false, diff: ""} }

    print $changes
    if not $yes and (input "Apply these changes to Gmail? [y/N] " | str lowercase) not-in [y yes] {
      return {applied: false, diff: $changes}
    }
    let result = run-gmailctl $dir apply "--yes"
    if $result.exit_code != 0 { fail "gmailctl apply" $result }
    let left = diff-text $dir
    if ($left | is-not-empty) { error make --unspanned {msg: $"applied, but Gmail still differs from the config:\n($left)"} }
    {applied: true, diff: $changes}
  }
}

# Revoke and delete a token left behind by --keep-token.
export def revoke-token [
  dir: path  # the gmailctl config directory
]: nothing -> record<token: string> {
  {token: (revoke ($dir | path expand))}
}
