# delete-account Edge Function

Deletes the calling user's Supabase account completely, including the
underlying `auth.users` row that a client JWT cannot remove on its own.

## Why this exists

Client-side deletion alone was insufficient:

1. `public.profiles` did not have a DELETE RLS policy, so profile rows
   silently persisted after the client's "successful" delete.
2. The `auth.users` row cannot be deleted without the service role key,
   which must never be embedded in the iOS app.

Deleting the `auth.users` row cascades through every table whose FK is
declared `REFERENCES auth.users(id) ON DELETE CASCADE` (profiles, posts,
likes, comments, follows).

## Security

- Requires a Bearer access token from the caller.
- The user id used for deletion is the one resolved by
  `supabase.auth.getUser()` against that token — never a body parameter.
- Service role key is read from the `SUPABASE_SERVICE_ROLE_KEY` secret and
  never returned to the client.

## Deploy

```bash
supabase functions deploy delete-account --project-ref kkznkqshpdzlhtuawasm
supabase secrets set SUPABASE_SERVICE_ROLE_KEY=<service_role_key> \
    --project-ref kkznkqshpdzlhtuawasm
```

`SUPABASE_URL` and `SUPABASE_ANON_KEY` are provided automatically by the
Supabase runtime.

## Invocation (iOS)

```swift
try await supabase.functions.invoke("delete-account")
```

The SDK attaches the current session's Bearer token automatically.
