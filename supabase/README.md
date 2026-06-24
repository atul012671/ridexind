# RidexInd — Admin Panel Fix

## What was wrong

Your admin panel could not show driver registrations or bookings, and the
**Approve / Reject / Suspend** buttons did nothing. People also saw what looked
like "demo" behaviour.

The cause was **not** your website code. It was a broken security rule in your
Supabase database. Querying your live backend returned:

```
drivers   ->  infinite recursion detected in policy for relation "drivers"
bookings  ->  infinite recursion detected in policy for relation "bookings"
contact   ->  permission denied for table users
```

A Row Level Security (RLS) policy referenced itself, so **every read and update
on the drivers and bookings tables failed**. That is why nothing loaded and the
status buttons had no effect.

## The fix

Run the SQL in [`fix_rls_policies.sql`](./fix_rls_policies.sql) once. It replaces
the broken rules with clean, non-recursive ones. Admin access is decided from the
email in your login token, which never touches a table, so it can never recurse.

> The script only changes security rules. It does **not** add, edit, or delete
> any of your real data. No demo data is added anywhere.

### Steps (about 2 minutes)

1. Go to <https://supabase.com/dashboard> and open your **RidexInd** project.
2. In the left sidebar, click **SQL Editor** → **New query**.
3. Open `supabase/fix_rls_policies.sql`, copy **everything**, paste it in, and
   click **Run**.
4. You should see **"Success. No rows returned"**.
5. Reload your website and open the admin panel. Drivers and bookings now load,
   and Approve / Reject / Suspend work on real data.

## How driver statuses work (all real, no demo)

| Status      | Meaning                              | Set by                          |
|-------------|--------------------------------------|---------------------------------|
| `Pending`   | New driver signed up, awaiting review| Automatically on driver signup  |
| `Active`    | Approved — can receive ride requests | Admin clicks **Approve**        |
| `Suspended` | Temporarily blocked                  | Admin clicks **Suspend**        |
| `Rejected`  | Application declined                 | Admin clicks **Reject**         |

Only `Active` drivers are matched to rides. Pending, Suspended, and Rejected
drivers are not offered any trips.

## Enhanced admin panel (optional bonus)

`dist/admin.html` is a self-contained, upgraded admin panel that connects to the
same live Supabase backend. After applying the SQL fix above, you can deploy
`admin.html` next to your `index.html` and open it at `https://your-site/admin.html`.

It gives you:

- A stats dashboard (total / pending / active / suspended / rejected drivers)
- Real driver management: **Approve, Reject, Suspend, Re-activate, Delete**
- Search and status filters
- A bookings tab and a contact-messages tab
- Sign in with your admin email — everything reads/writes live data, no demo data

You can keep using the built-in admin panel inside the app as well; both work
once the database fix is applied.
