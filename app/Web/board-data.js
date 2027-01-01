// Public, fictional fixtures. scripts/check-boards.mjs compares these with the Swift process.
globalThis.CumulusSample = {
  "summary": {
    "accounts": 1,
    "coverage": "Selected records only. Completeness is not verified. Missing amounts are unknown.",
    "currency": "EUR",
    "method": "Margin is income less purchases after refunds. Excludes transfers, pending and review rows. Never a bank balance.",
    "months": [
      {
        "closed": true,
        "income_minor": 325000,
        "margin_minor": 112388,
        "month": "2026-06",
        "observed_accounts": 1,
        "pending_or_review_excluded": 0,
        "spending_by_category_minor": {
          "bills": 8939,
          "coffee": 8160,
          "digital": 3697,
          "dining": 16860,
          "groceries": 28566,
          "home": 89500,
          "shopping": 20120,
          "sport": 4790,
          "takeaway": 16960,
          "taxi": 9220,
          "transit": 5800
        },
        "spending_minor": 212612
      },
      {
        "closed": true,
        "income_minor": 325000,
        "margin_minor": 110682,
        "month": "2026-07",
        "observed_accounts": 1,
        "pending_or_review_excluded": 0,
        "spending_by_category_minor": {
          "bills": 8939,
          "coffee": 9280,
          "digital": 3697,
          "dining": 14900,
          "groceries": 30642,
          "home": 89500,
          "shopping": 18630,
          "sport": 4790,
          "takeaway": 20880,
          "taxi": 7260,
          "transit": 5800
        },
        "spending_minor": 214318
      },
      {
        "closed": true,
        "income_minor": 325000,
        "margin_minor": 75643,
        "month": "2026-08",
        "observed_accounts": 1,
        "pending_or_review_excluded": 0,
        "spending_by_category_minor": {
          "bills": 8939,
          "coffee": 7150,
          "digital": 3697,
          "dining": 19060,
          "groceries": 33536,
          "home": 89500,
          "shopping": 17045,
          "sport": 4790,
          "takeaway": 19200,
          "taxi": 8900,
          "transit": 5800,
          "travel": 31740
        },
        "spending_minor": 249357
      },
      {
        "closed": true,
        "income_minor": 325000,
        "margin_minor": 106132,
        "month": "2026-09",
        "observed_accounts": 1,
        "pending_or_review_excluded": 0,
        "spending_by_category_minor": {
          "bills": 8939,
          "coffee": 9250,
          "digital": 3697,
          "dining": 19450,
          "groceries": 29182,
          "home": 89500,
          "shopping": 15500,
          "sport": 4790,
          "takeaway": 24550,
          "taxi": 8210,
          "transit": 5800
        },
        "spending_minor": 218868
      },
      {
        "closed": true,
        "income_minor": 325000,
        "margin_minor": 69895,
        "month": "2026-10",
        "observed_accounts": 1,
        "pending_or_review_excluded": 0,
        "spending_by_category_minor": {
          "bills": 8939,
          "coffee": 5940,
          "digital": 3997,
          "dining": 21500,
          "groceries": 32839,
          "home": 89500,
          "shopping": 10300,
          "sport": 4790,
          "takeaway": 21340,
          "taxi": 7410,
          "transit": 5800,
          "travel": 42750
        },
        "spending_minor": 255105
      },
      {
        "closed": true,
        "income_minor": 325000,
        "margin_minor": 90121,
        "month": "2026-11",
        "observed_accounts": 1,
        "pending_or_review_excluded": 1,
        "spending_by_category_minor": {
          "bills": 8939,
          "coffee": 10440,
          "digital": 3997,
          "dining": 23640,
          "groceries": 31113,
          "home": 89500,
          "shopping": 21150,
          "sport": 4790,
          "takeaway": 25630,
          "taxi": 9880,
          "transit": 5800
        },
        "spending_minor": 234879
      }
    ],
    "protected_categories": [
      "sport",
      "travel"
    ],
    "scale": 100,
    "scope": "memory_only",
    "source": "fictional_demo"
  },
  "en": {
    "id": "weekly-review",
    "if_revision": "new",
    "currency": "EUR",
    "title": "A little more room each month",
    "blocks": [
      {
        "kind": "note",
        "text": "Look at delivery costs alongside groceries. A lower delivery bill only helps if total spending goes down too."
      },
      {
        "kind": "budget",
        "category": "takeaway",
        "amount_minor": 15000,
        "start_month": "2026-09"
      },
      {
        "kind": "trend",
        "measure": "spending",
        "category": "groceries"
      },
      {
        "kind": "metric",
        "measure": "margin"
      },
      {
        "kind": "action",
        "text": "Cook one more dinner at home this week. Keep sports and travel unchanged."
      },
      {
        "kind": "savings",
        "amount_minor": 75000,
        "start_month": "2026-09"
      },
      {
        "kind": "breakdown"
      }
    ]
  },
  "de": {
    "id": "weekly-review",
    "if_revision": "new",
    "currency": "EUR",
    "title": "Mehr Spielraum im Monat",
    "blocks": [
      {
        "kind": "note",
        "text": "Betrachte Lieferdienste und Lebensmittel zusammen. Weniger Bestellungen helfen nur, wenn du insgesamt weniger ausgibst."
      },
      {
        "kind": "budget",
        "category": "takeaway",
        "amount_minor": 15000,
        "start_month": "2026-09"
      },
      {
        "kind": "trend",
        "measure": "spending",
        "category": "groceries"
      },
      {
        "kind": "metric",
        "measure": "margin"
      },
      {
        "kind": "action",
        "text": "Koche diese Woche an einem weiteren Abend selbst. Sport und Reisen bleiben wie gewohnt."
      },
      {
        "kind": "savings",
        "amount_minor": 75000,
        "start_month": "2026-09"
      },
      {
        "kind": "breakdown"
      }
    ]
  }
};
