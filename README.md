# MTMASTER — Clean Dual M5/M15 Reversal Bot

This repository contains one self-contained MT5 Expert Advisor:

**`MTMASTER_DualReversal.mq5`**

It runs both engines together, regardless of the chart timeframe:

| Engine | Reversal candles | Trend and forecast candles |
|---|---|---|
| M5 | M5 | M15 |
| M15 | M15 | H1 |

The EA uses closed candles only. It does not use martingale, grid, averaging down, or stop widening.

> No algorithm can guarantee a "true" reversal or remove every false signal. This EA requires a liquidity sweep, a strong rejection candle, and a separate confirmation candle. It is a testable baseline, not a profit guarantee.

## What the panel shows

One panel displays both engines at the same time:

- M5 and M15 status.
- Separate M5/M15 on/off buttons.
- Latest valid forecast: direction, entry, SL, and TP.
- Volume, estimated loss, estimated profit, and reward/risk.
- Whether the account is using independent hedging positions or a shared netting position.

A forecast remains visible while that engine has a position. If no valid setup exists, the panel says so instead of inventing a forecast.

## Reversal rules

### Bullish

1. The trend timeframe has EMA 50 above EMA 200 and price above EMA 50.
2. A closed M5 or M15 candle trades below the lowest low of the previous 10 candles.
3. That candle closes back above the broken low, closes bullish, and finishes in its top 35%.
4. Its body is at least 45% of its range.
5. Its range is between 0.8 and 3.0 times ATR(14).
6. The next candle closes bullish **above the sweep candle high**.
7. Spread, stop-distance, volume, and reward/risk checks must pass.

### Bearish

The exact inverse: sweep the previous high, close back below it, reject from the bottom of the candle, then close bearish below the sweep candle low in a bearish trend.

These conditions are intentionally selective. They can reduce noise, but cannot eliminate false reversals.

## Entry, SL, TP, and forecast

- **Entry:** Market order when the confirmation candle has closed and a new entry candle begins.
- **Stop-loss:** Beyond the sweep candle by `0.10 × entry-timeframe ATR`.
- **Forecast distance:** `0.80 × trend-timeframe ATR`.
- **Minimum forecast:** 1.5R.
- **Maximum target:** 3R.
- If the forecast is below 1.5R, the setup is shown but no order is sent.
- Position size is estimated from the quoted entry-to-SL loss and configured equity risk. Slippage, gaps, commissions, and execution differences can make realized loss larger or smaller.

The forecast is a volatility projection, not knowledge of future prices.

## Trading both timeframes

- M5 and M15 evaluate independently.
- Each has its own magic number: `MagicNumber` for M5 and `MagicNumber + 1` for M15.
- **Hedging account:** M5 and M15 can each hold one position on the symbol. Total open risk can therefore be the sum of both positions.
- **Netting account:** MT5 combines positions on a symbol. The EA therefore allows only one shared position at a time; the other engine continues to display forecasts.
- Any manual or other-EA position on a netting symbol also blocks new entries.

## Installation

1. Open MT5 and select **File → Open Data Folder**.
2. Copy `MTMASTER_DualReversal.mq5` to `MQL5/Experts/MTMASTER/`.
3. Open the file in MetaEditor and compile it.
4. Attach it once to any chart for the desired symbol.
5. Enable **Algo Trading** and algorithmic trading in the EA properties.
6. Use the panel buttons to enable or disable M5 and M15 independently.

Changing the chart timeframe does not change the engines. Do not attach multiple copies to the same symbol.

## Main inputs

| Input | Default | Meaning |
|---|---:|---|
| `RiskPercent` | 0.50 | Equity risked per trade |
| `MaxSpreadPoints` | 30 | Maximum permitted spread |
| `SweepLookback` | 10 | Previous candles used for sweep levels |
| `MinBodyPercent` | 45 | Minimum sweep-candle body percentage |
| `MinCandleATR` | 0.80 | Reject unusually small candles |
| `MaxCandleATR` | 3.00 | Reject unusually large candles |
| `ForecastATRMultiplier` | 0.80 | ATR projection multiplier |
| `MinRewardRisk` | 1.50 | Minimum acceptable forecast |
| `MaxRewardRisk` | 3.00 | Maximum target distance |
| `AllowLongs` / `AllowShorts` | true | Direction switches |

## Testing

1. Compile in MetaEditor.
2. Backtest with **Every tick based on real ticks**, including commission and realistic spread.
3. Test M5-only, M15-only, and both together so you can identify each engine's contribution.
4. Check trade count, false-signal clusters, average R, profit factor, and maximum drawdown.
5. Run out-of-sample and demo tests before considering live use.

The EA has not been compiled or backtested in this Linux workspace because MT5/MetaEditor is unavailable here. A profitable backtest alone would not establish future profitability.
