local credentials = require("remarks.credentials")

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local T = new_set()

-- Joined here so that no scanner takes this file for a leak.
T["refuses"] = new_set({
  parametrize = {
    { "a private key", "-----BEGIN RSA " .. "PRIVATE KEY-----" },
    { "an AWS access key", "AKIA" .. "ABCDEFGHIJKLMNOP" },
    { "a GitHub token", "ghp_" .. ("a1"):rep(18) },
    { "a Slack token", "xoxb-" .. "123456789012-abcdef" },
    { "a Stripe key", "sk_live_" .. ("a1"):rep(12) },
    { "a bearer token", "Authorization: Bearer " .. ("a1"):rep(12) },
    { "a JSON web token", "access_token=" .. "eyJhbGciOi" .. ".eyJzdWIi.sflKxw" },
    { "a password or secret being set", 'password: "pa$$w0rd9"' },
    { "a password or secret being set", "DB_PASSWORD=correcthorse" },
    { "a password or secret being set", 'secret: "s3cr3tvalue"' },
    { "a password or secret being set", "api_key = 'a1b2c3d4'" },
  },
})

T["refuses"]["text shaped like a credential"] = function(kind, text)
  eq(credentials.kind(text), kind)
end

T["allows"] = new_set({
  parametrize = {
    { "user.password = params[:password]" },
    { "validates :password, length: { minimum: 12 }" },
    { "login(password=password)" },
    { 'password: ENV["DATABASE_PASSWORD_2"]' },
    { 'password: "#{password_for(user1)}"' },
    { "password_min_length = 128000" },
    { "API_KEY=$SERVICE_API_KEY_1" },
    { "if password == confirmation" },
    { "The bearer authentication middleware is skipped" },
    { "Why is the secret read twice?" },
  },
})

T["allows"]["code and prose that only mention one"] = function(text)
  eq(credentials.kind(text), nil)
end

return T
