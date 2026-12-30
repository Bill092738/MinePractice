# Microsoft accounts: what is ready, and what to apply for

Status: the code is there since 0.7.1 and switched off, because MinePractice
has no approved app at Microsoft yet. Players see nothing of it. Once
there is one, a release with its id in one line turns it on.

## What works without applying

`backend/lib/minepractice/microsoft.rb` has the whole way, tested against
made-up servers only:

1. **Microsoft**: the player gets a code, opens Microsoft's page and enters it
   (OAuth 2.0 device authorization, personal accounts, scope
   `XboxLive.signin offline_access`). No browser is embedded, and MinePractice
   never sees the password.
2. **Xbox Live**, then **XSTS**: the token is exchanged twice. XSTS says no to
   accounts without an Xbox profile, children's accounts and a few others; the
   launcher explains each.
3. **Minecraft services**: the last exchange gives the token that plays, for a
   day. Then the player's name and UUID are fetched; an account that doesn't own
   the game has none.

The next days' tokens come from Microsoft's refresh token, without asking the
player. Tokens are kept in `accounts.json`, like those of skin servers. The game
starts without authlib-injector.

On 2026-12-29 the addresses were checked with invalid requests: each server
is there and refuses in the way the code expects, where it could be told. **A
real sign-in has never been tried.** It can't be without an app.

## Applying

Only the project's owner can do this.

1. **Register an app** at <https://entra.microsoft.com> (App registrations, New
   registration). Microsoft may ask for a directory (tenant) first.
   - Supported account types: **personal Microsoft accounts only**.
   - No redirect URI.
   - Under Authentication, turn on **Allow public client flows**. The device
     code needs it.
   - Don't make a client secret. The launcher couldn't keep one.
2. **Ask Mojang to allow it** with the form at
   <https://aka.ms/mce-reviewappid>, giving the app's **Application (client)
   ID**. Until they have, step 3 above answers 403, and the launcher says that
   Mojang hasn't allowed MinePractice yet.

## Turning it on

1. Try it before any release:

   ```sh
   MINEPRACTICE_MICROSOFT_CLIENT_ID=<the id> backend/bin/mp accounts add microsoft
   ```

   The same variable makes the choice appear in the window.
2. Check by hand: signing in; playing on an online server; playing after a day,
   when the token has to be renewed; an account without the game; the
   picture of the face.
3. Put the id in `CLIENT_ID` in `microsoft.rb`. It isn't a secret.
4. Mention Microsoft accounts in the README, the website, and the help of
   `mp accounts add`, and tick M7 in the [roadmap](ROADMAP.md).
