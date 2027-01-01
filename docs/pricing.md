# What would the hosting need to cost?

Cumulus is free to use on-device and with your own server. The proposed managed price is **€2.99 per month including applicable tax**. There is no active sale. The iPhone purchase flow accepts a monthly EUR product up to €5. Optional AI tools and commercial bank connections aren't included.

## Compare Cumulus Cloud options offline

The [worksheet](../operator/planner/) uses the same assumptions and formulas as `npm run hosting`. Open the generated file locally and switch between English and German. Try different subscriber counts, backup sizes and support costs. No installation, account, API key or connection to a billing provider is required to use the file.

```sh
node operator/planner/build.mjs --write ../Cumulus-Cloud.html
node operator/planner/build.mjs --check ../Cumulus-Cloud.html
```

The builder needs Node 22.15 or later and refuses to overwrite an existing file. Changes stay in the current page. The estimate pauses if bank connections lack a price, backups are disabled or the modeled tier is out of capacity.

## A checkable estimate

```sh
npm run pricing
npm run pricing -- --users 50 --bank 0.50
npm run pricing -- --users 100 --ops 120 --pro 35
```

The [calculator](../scripts/cost.mjs) uses EUR. By default it reserves €99/year for membership, €10/month for basic operations and mail, €0.15 per paying user for variable usage and 5% of receipts after channel costs for risk. The German example uses 19% VAT. Free hosting is modeled at zero, Pro at €25/month. These are working assumptions. The vendors quote some services in USD, at local prices, and by usage. Obtain a current quote, applicable tax treatment and an operations budget before committing.

| Channel at €2.99 gross | Per user left toward fixed costs | Break-even on Free | Break-even on Pro | Pro price floor at 30 subscribers |
| --- | ---: | ---: | ---: | ---: |
| Apple at 30% | €1.52 | 12 | 29 | €2.85 |
| Apple at 15% when eligible | €1.88 | 10 | 24 | €2.35 |
| Illustrative web card + billing | €1.94 | 10 | 23 | €2.36 |

The calculation divides by 1.19 to remove VAT before an Apple commission. For the separate web comparison it deducts 1.5% of gross plus €0.25 and a modeled 0.7% billing fee. Apple and web fees are alternatives. The reporting code rounds the price floor up to whole cents and reports no feasible price when the minimum exceeds €5. The web comparison does not imply an in-app link or available checkout.

At 30 subscribers on Pro under the standard Apple assumption, the margin is **€2.38 per month in total** before labor. An extra €0.50 per subscriber would turn that into a loss. Commercial bank access is modeled at zero only because no such connection is included. A per-link charge, minimum contract, regulatory obligations, support labor, tax advice, payouts, refunds, uptime commitments or dedicated compute can dominate this estimate. A Free project can pause and has limited backups. Don't promise reliable paid hosting on that basis.

**Recommendation.** Keep local and self-hosted use free. Price only the managed operation and keep a free export and removal path. Validate real costs against active devices, document sizes, sync volume, email, support, backup space and fees first. If sustainable costs exceed the cap, defer the service or change the cost structure.

## Size an independent service

The above baseline is deliberately small. The [operating model](../scripts/hosting-model.mjs) adds a separate running test project, support time, whole-workspace backups, retained accounts and usage thresholds. All inputs are hypothetical. It reads no account or billing data and can never change a provider setting.

```sh
npm run hosting
npm run hosting -- --projects 1 --minutes 0
npm run hosting -- --users 30 --bytes 6000000 --retained 6 --plan free
npm run hosting -- --channel reduced --price 3.99 --users 50 --fx 0.95
node scripts/hosting.mjs --users 30 --links 1.5 --minimum 20 --included 40 --perLink 0.40 --json
```

The last example prices an imaginary bank contract. It does not reflect an offer from any provider. A positive number of links without pricing leaves the result on hold. The model charges a monthly minimum plus a per-account fee above the included allowance. Confirm the provider's actual formula, licenses, consent management and compliance costs first. [Enable Banking](https://enablebanking.com/docs/faq/) describes restricted access to linked accounts and volume-based commercial pricing. Unrestricted distribution needs a contract.

### A more conservative example

Assume one Pro organization, a production project plus a separate continuously running Apple test project, €1 per USD for sensitivity, one minute of support per stored account at €30/hour, and the same €10 operations provision and other assumptions as above. That provision has to cover the gateway, TLS, monitoring and independent backup storage. Obtain quotes for them. No bank feed is included. This is a monthly contribution after the modeled costs and reserve, before unmodeled work and tax on profits.

| Paying subscribers | Standard Apple balance at €2.99 | Minimum gross at this scale |
| ---: | ---: | ---: |
| 5 | −€48.15 | Above €5 |
| 30 | −€22.62 | €4.34 |
| 50 | −€2.21 | €3.07 |
| 75 | +€23.32 | €2.44 |
| 100 | +€48.84 | €2.12 |

At 30 accounts, €4.49 leaves just €2.52 for the entire month. At €5, about €11.07 remains. An extra €20 bank minimum would exceed the ceiling even at €5. At €2.99 the first group with a nonnegative estimate has 53 subscribers at the standard Apple rate, 39 with a confirmed reduced rate or 38 in the separate web model. Recalculate for the actual group. Email tiers can make a larger group less profitable. Local use and the full self-hosted feature set do not depend on these thresholds.

### Model inputs and caveats

- `price` is gross EUR per month up to €5. `users` pay. `retained` accounts are modeled as read-only, with their own space, mail, support and two full reads per month but no revenue. `channel` can be `apple`, `reduced` or `web`. `annual`, `ops`, `variable`, `reserve` and `vat` follow the baseline. Specify `minutes` per stored account and `hourly` in EUR.
- `plan` is `pro` or `free`. `projects` includes the production host. Pro is modeled at $25 including the first project and $10 per additional small project. `fx` is EUR per USD. Check actual billing, applicable taxes, region, compute, provider rates and project availability. A Free scenario checks the two-project ceiling without reading any actual organization. Projects may be unavailable, may pause after inactivity and are unsuitable for an uptime commitment.
- `bytes` is the assumed serialized document size for every account. Per person per day across all devices, `checks` counts sync attempts, `pulls` those with a remote change and `writes` those sending an edit. Their sum cannot exceed checks. `legacy` is the percentage still downloading a full row at every check. The model includes every full acknowledgement. See the [local byte measurements](testing.md#measure-the-sync-responses).
- Monthly uncached egress uses 30 days, a 320-byte allowance on each full row, 256 bytes per status, 200 bytes per cursor, 128 kB per owner for account traffic and `copies` complete snapshots crossing the network. The `overhead` percentage adds transfer margin. `otherGB` reserves shared usage. `storedCopies` estimates retained volume. Retention and deletion are operational decisions. No edge-invocation fee is assumed for the separate Deno server. Revisit this if the architecture or service changes.
- The Free check uses 500 MB database size, 5 GB uncached traffic and 50,000 active users. `baseMB` is space for the system and unrelated tables, with a separate 35% allowance on workspace bytes. Pro estimates a provisioned disk in whole GB with 20% headroom, $0.125 per GB beyond 8, $0.09 per uncached GB over 250 and $0.00325 per active user over 100,000. These are decimal estimates, not measured disk allocations, invoices or authorization to exceed a spend cap. Review indexes, WAL, foreign workloads and other projects separately.
- `emails` per stored account and `peak` percent on the busiest UTC day are combined with `otherMail` and `otherPeak` for the shared provider. The daily estimate is at least the monthly average rounded up. Passing 100/day or 3,000/month includes a hypothetical $20 mail plan with 50,000 messages, then $0.90 per started block of 1,000 as a provision. Actual sending and inbox configuration remain separate. Verify domain and rate limits before launch.
- The first positive group is searched individually from 1 through 1,000. It is not a forecast of adoption. The price floor rounds upward to a cent and can differ from available local App Store tiers. A hold or an infeasible floor never recommends raising the €5 ceiling. Review account isolation, restore evidence and legal obligations independently of the cash estimate.

## Inputs to refresh

- [Supabase pricing and quotas](https://supabase.com/pricing) · [Database backups](https://supabase.com/docs/guides/platform/backups)
- [Apple subscriptions](https://developer.apple.com/app-store/subscriptions/) · [Small Business Program](https://developer.apple.com/app-store/small-business-program/) · [Developer enrollment](https://developer.apple.com/programs/enroll/)
- [Stripe Germany](https://stripe.com/de/pricing) · [Billing](https://stripe.com/de/billing/pricing)
- [Supabase disk usage](https://supabase.com/docs/guides/platform/manage-your-usage/disk-size) · [Uncached egress](https://supabase.com/docs/guides/platform/manage-your-usage/egress)
- [Resend pricing](https://resend.com/pricing) · [Account quotas](https://resend.com/docs/knowledge-base/account-quotas-and-limits)
- [Apple annual fee](https://developer.apple.com/help/account/membership/program-enrollment)

No reduced commission, free commercial bank feed, sponsor credit or eligibility is presumed.
