# Decisions

Start with market-analysis.md for evidence. Identify the user's mode, stock, consumption rate, budget, available slots and patience. State missing inputs and confidence.

- Gear and meds. Compare P5/P10/P25 and percentage discounts. Recommend enough distinct entry opportunities per covered day to replenish the expected usage, accounting for the user's play schedule. Use more frequent targets for urgent stock. Raw historical P10, rolling residual Bp10 and adaptive Bp10 differ.
- Stash. Compare current versus ordinary net revenue for each available lot. Rank by incremental rubles per occupied slot, show the best N lots, quote age and alternatives. Use liquidity only with independent evidence. Price changes cannot measure volume.
- Flips. Check resale eligibility and whether buy opportunities precede sell opportunities. Compare conservative exits against fees and break-even. Report capital at risk and possible holding time. Reject spreads that fail to cover costs.
- Crafts. Use actual recipe quantities, yield, duration, fuel and opportunity costs. Compare buying inputs low and selling output high with immediate production. Report net per batch and per hour.

From the scripts directory use `./Measure-Deal.ps1 -Costs 180000 -SalePrice 210000 -Fee 14000` or `./Measure-Deal.ps1 -Costs 40000,30000,12000 -Units 2 -SalePrice 55000 -Hours 3 -Fee 8000`. Costs are batch totals by component. Fee is for the whole lot. Omitting it gives gross only. Break-even assumes a constant fee, recalculate at each price when fees vary. ROI uses input capital. Never assume fills, fees or guaranteed proceeds.
