# What would the hosting need to cost?

Cumulus is free to use on-device and with your own server. The proposed managed price is **€2.99 per month including applicable tax**. There is no active sale. The iPhone purchase flow accepts a monthly EUR product up to €5. Optional AI tools and commercial bank connections aren't included.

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

## Inputs to refresh

- [Supabase pricing and quotas](https://supabase.com/pricing) · [Database backups](https://supabase.com/docs/guides/platform/backups)
- [Apple subscriptions](https://developer.apple.com/app-store/subscriptions/) · [Small Business Program](https://developer.apple.com/app-store/small-business-program/) · [Developer enrollment](https://developer.apple.com/programs/enroll/)
- [Stripe Germany](https://stripe.com/de/pricing) · [Billing](https://stripe.com/de/billing/pricing)

No reduced commission, free commercial bank feed, sponsor credit or eligibility is presumed.
