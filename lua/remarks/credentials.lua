-- Whether some text looks like a credential, so that `remarks add` can refuse it before it reaches a
-- file nobody thinks to scrub. Tuned to miss rather than to nag: source that merely mentions a
-- password is ordinary, and a refusal nobody believes gets worked around.
local M = {}

local PRIVATE_KEY = "%-%-%-%-%-BEGIN [%u%d ]*PRIVATE KEY"

-- `body` is what may follow the prefix, and `length` how much of it makes a token rather than prose
-- about one.
local TOKENS = {
  { kind = "an AWS access key", prefix = "%f[%w]A[KS]IA", body = "[%u%d]", length = 16 },
  { kind = "a GitHub token", prefix = "%f[%w]gh[opsur]_", body = "%w", length = 20 },
  { kind = "a GitHub token", prefix = "%f[%w]github_pat_", body = "[%w_]", length = 20 },
  { kind = "a GitLab token", prefix = "%f[%w]glpat%-", body = "[%w_-]", length = 16 },
  { kind = "a Slack token", prefix = "%f[%w]xox[abeoprs]%-", body = "[%w-]", length = 10 },
  { kind = "a Stripe key", prefix = "%f[%w][rs]k_live_", body = "%w", length = 10 },
  { kind = "a Stripe key", prefix = "%f[%w][rs]k_test_", body = "%w", length = 10 },
  { kind = "a Google API key", prefix = "%f[%w]AIza", body = "[%w_-]", length = 30 },
  { kind = "a JSON web token", prefix = "%f[%w]eyJ[%w_-]+%.[%w_-]+%.", body = "[%w_-]", length = 4 },
  { kind = "an API key", prefix = "%f[%w]sk%-", body = "[%w_-]", length = 20, digit = true },
  { kind = "a bearer token", prefix = "%f[%w][Bb]earer%s+", body = "[%w%-._~+/=]", length = 16, digit = true },
}

-- Matched at the end of an identifier, so `DB_PASSWORD` counts and `password_min_length` does not.
local SECRET_NAMES = {
  "password",
  "passwd",
  "secret",
  "secret[_-]?key",
  "secret_key_base",
  "secret_access_key",
  "api[_-]?key",
  "access[_-]?token",
  "auth[_-]?token",
}

local MINIMUM_SECRET_LENGTH = 6

local function token_kind(text)
  for _, token in ipairs(TOKENS) do
    for body in text:gmatch(token.prefix .. "(" .. token.body .. "+)") do
      if #body >= token.length and (not token.digit or body:find("%d")) then
        return token.kind
      end
    end
  end
end

-- `password = params[:password]` and `login(password=password)` are code; `password=hunter2` and
-- `password: "s3cr3t"` are secrets. Punctuation makes an unquoted value an expression, where a quoted one
-- is only code if it interpolates. Without a digit, only the unspaced shell form is believed.
local function looks_secret(name, spacing, operator, value)
  local quoted = value:match('^"([^"]*)"') or value:match("^'([^']*)'")
  local literal = quoted or value:match("^[^%s,;)]+") or ""

  if #literal < MINIMUM_SECRET_LENGTH or literal:find(quoted and "%s" or "[%[%]{}()<>*$.]") then
    return false
  end
  if quoted and literal:find("[#$]{") then
    return false
  end
  if literal:find("%d") then
    return true
  end
  return operator == "=" and spacing == "" and not literal:find(name)
end

local function assigns_secret(text)
  local lowered = text:lower()
  for _, name in ipairs(SECRET_NAMES) do
    for before, operator, after, value in lowered:gmatch(name .. "[\"']?(%s*)([:=]+>?)([ \t]*)([^\n]*)") do
      if operator ~= "::" and looks_secret(name, before .. after, operator, value) then
        return true
      end
    end
  end
  return false
end

-- What the text looks like, or nil. The answer never quotes the text.
function M.kind(text)
  if text:find(PRIVATE_KEY) then
    return "a private key"
  end
  return token_kind(text) or (assigns_secret(text) and "a password or secret being set") or nil
end

return M
