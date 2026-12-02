#property copyright "MTMASTER"
#property version   "1.00"
#property strict
#property description "Clean dual-timeframe reversal EA: M5/M15 trend and M15/H1 trend."
#property description "Sweep plus confirmation, ATR forecast, shared panel, independent magic numbers."

#include <Trade/Trade.mqh>

CTrade trade;

// Engine switches
input bool   EnableM5              = true;
input bool   EnableM15             = true;

// Risk and execution
input double RiskPercent           = 0.50;
input ulong  MagicNumber           = 5051901; // M5; M15 uses MagicNumber + 1
input double MaxSpreadPoints       = 30.0;
input ulong  DeviationPoints       = 20;
input bool   AllowLongs            = true;
input bool   AllowShorts           = true;

// Reversal and forecast
input int    SweepLookback         = 10;
input int    ATRPeriod             = 14;
input double MinBodyPercent        = 45.0;
input double MinCandleATR          = 0.80;
input double MaxCandleATR          = 3.00;
input double StopBufferATR         = 0.10;
input double ForecastATRMultiplier = 0.80;
input double MinRewardRisk         = 1.50;
input double MaxRewardRisk         = 3.00;

struct Engine
{
   string          name;
   ENUM_TIMEFRAMES entryTF;
   ENUM_TIMEFRAMES trendTF;
   ulong           magic;
   bool            enabled;
   int             atrEntryHandle;
   int             atrTrendHandle;
   int             ema50Handle;
   int             ema200Handle;
   datetime        lastBar;
   string          status;
   string          forecast;
   string          riskLine;
};

Engine g_m5;
Engine g_m15;

string PREFIX      = "MTMASTER_CLEAN_";
string BG_NAME     = "MTMASTER_CLEAN_BG";
string TITLE_NAME  = "MTMASTER_CLEAN_TITLE";
string M5_STATUS   = "MTMASTER_CLEAN_M5_STATUS";
string M5_FORECAST = "MTMASTER_CLEAN_M5_FORECAST";
string M5_RISK     = "MTMASTER_CLEAN_M5_RISK";
string M15_STATUS  = "MTMASTER_CLEAN_M15_STATUS";
string M15_FORECAST= "MTMASTER_CLEAN_M15_FORECAST";
string M15_RISK    = "MTMASTER_CLEAN_M15_RISK";
string FOOTER_NAME = "MTMASTER_CLEAN_FOOTER";
string M5_BUTTON   = "MTMASTER_CLEAN_M5_BUTTON";
string M15_BUTTON  = "MTMASTER_CLEAN_M15_BUTTON";
bool   g_showPanel = false;

//+------------------------------------------------------------------+
int OnInit()
{
   if(RiskPercent <= 0.0 || RiskPercent > 100.0 ||
      MaxSpreadPoints <= 0.0 ||
      SweepLookback < 3 || ATRPeriod < 2 ||
      MinBodyPercent <= 0.0 || MinBodyPercent >= 100.0 ||
      MinCandleATR <= 0.0 || MaxCandleATR < MinCandleATR ||
      StopBufferATR < 0.0 || ForecastATRMultiplier <= 0.0 ||
      MinRewardRisk <= 0.0 || MaxRewardRisk < MinRewardRisk)
   {
      Print("Invalid input parameters.");
      return INIT_PARAMETERS_INCORRECT;
   }

   if(!InitEngine(g_m5, "M5", PERIOD_M5, PERIOD_M15,
                  EnableM5, MagicNumber))
      return INIT_FAILED;

   if(!InitEngine(g_m15, "M15", PERIOD_M15, PERIOD_H1,
                  EnableM15, MagicNumber + 1))
   {
      ReleaseEngine(g_m5);
      return INIT_FAILED;
   }

   trade.SetDeviationInPoints(DeviationPoints);
   trade.SetTypeFillingBySymbol(_Symbol);

   g_showPanel = (!MQLInfoInteger(MQL_TESTER) ||
                  MQLInfoInteger(MQL_VISUAL_MODE));
   if(g_showPanel)
   {
      CreatePanel();
      UpdatePanel();
   }

   Print("MTMASTER started on ", _Symbol,
         ": M5 entries/M15 trend and M15 entries/H1 trend.");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
bool InitEngine(Engine &e, string name,
                ENUM_TIMEFRAMES entryTF, ENUM_TIMEFRAMES trendTF,
                bool enabled, ulong magic)
{
   e.name           = name;
   e.entryTF        = entryTF;
   e.trendTF        = trendTF;
   e.magic          = magic;
   e.enabled        = enabled;
   e.lastBar        = 0;
   e.status         = enabled ? "Waiting for candles" : "Disabled";
   e.forecast       = enabled ? "No forecast yet" : "Engine is off";
   e.riskLine       = "";

   e.atrEntryHandle = INVALID_HANDLE;
   e.atrTrendHandle = INVALID_HANDLE;
   e.ema50Handle    = INVALID_HANDLE;
   e.ema200Handle   = INVALID_HANDLE;

   e.atrEntryHandle = iATR(_Symbol, entryTF, ATRPeriod);
   e.atrTrendHandle = iATR(_Symbol, trendTF, ATRPeriod);
   e.ema50Handle    = iMA(_Symbol, trendTF, 50, 0, MODE_EMA, PRICE_CLOSE);
   e.ema200Handle   = iMA(_Symbol, trendTF, 200, 0, MODE_EMA, PRICE_CLOSE);

   if(e.atrEntryHandle == INVALID_HANDLE ||
      e.atrTrendHandle == INVALID_HANDLE ||
      e.ema50Handle == INVALID_HANDLE ||
      e.ema200Handle == INVALID_HANDLE)
   {
      Print("Could not initialize ", name, " engine. Error ", GetLastError());
      ReleaseEngine(e);
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   ReleaseEngine(g_m5);
   ReleaseEngine(g_m15);
   ObjectsDeleteAll(0, PREFIX);
   ChartRedraw(0);
}

void ReleaseEngine(Engine &e)
{
   if(e.atrEntryHandle != 0 && e.atrEntryHandle != INVALID_HANDLE)
      IndicatorRelease(e.atrEntryHandle);
   if(e.atrTrendHandle != 0 && e.atrTrendHandle != INVALID_HANDLE)
      IndicatorRelease(e.atrTrendHandle);
   if(e.ema50Handle != 0 && e.ema50Handle != INVALID_HANDLE)
      IndicatorRelease(e.ema50Handle);
   if(e.ema200Handle != 0 && e.ema200Handle != INVALID_HANDLE)
      IndicatorRelease(e.ema200Handle);

   e.atrEntryHandle = INVALID_HANDLE;
   e.atrTrendHandle = INVALID_HANDLE;
   e.ema50Handle    = INVALID_HANDLE;
   e.ema200Handle   = INVALID_HANDLE;
}

//+------------------------------------------------------------------+
void OnTick()
{
   bool newM5  = IsNewBar(g_m5);
   bool newM15 = IsNewBar(g_m15);

   if(!newM5 && !newM15)
      return;

   // M15 is processed first when both arrive together.
   bool m15OrderSent = false;
   if(newM15)
   {
      if(g_m15.enabled)
         m15OrderSent = ProcessEngine(g_m15, true);
      else
         SetDisabled(g_m15);
   }

   if(newM5)
   {
      if(g_m5.enabled)
      {
         // On netting, do not let M5 race an M15 order that is still PLACED.
         bool m5MayOpen = !(m15OrderSent && !IsHedgingAccount());
         ProcessEngine(g_m5, m5MayOpen);
      }
      else
         SetDisabled(g_m5);
   }

   UpdatePanel();
}

void SetDisabled(Engine &e)
{
   e.status   = "Disabled";
   e.forecast = "Engine is off";
   e.riskLine = "";
}

//+------------------------------------------------------------------+
bool IsNewBar(Engine &e)
{
   datetime barTime = iTime(_Symbol, e.entryTF, 0);
   if(barTime <= 0 || barTime == e.lastBar)
      return false;

   if(e.lastBar == 0)
   {
      e.lastBar = barTime;
      return false;
   }

   e.lastBar = barTime;
   return true;
}

//+------------------------------------------------------------------+
bool ProcessEngine(Engine &e, bool allowNewOrder)
{
   if(!TradingAllowed())
   {
      e.status   = "Trading not allowed";
      e.forecast = "No new orders";
      e.riskLine = "";
      return false;
   }

   bool positionOpen = HasEnginePosition(e);
   bool orderSent = Evaluate(e, allowNewOrder && !positionOpen);

   if(positionOpen)
      e.status = "Position open | forecast updated";
   else if(!allowNewOrder)
      e.status = "Forecast only | netting slot reserved";

   return orderSent;
}

//+------------------------------------------------------------------+
bool TradingAllowed()
{
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) ||
      !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ||
      !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return false;
   return true;
}

//+------------------------------------------------------------------+
bool IsHedgingAccount()
{
   return ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) ==
           ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
}

bool HasEnginePosition(Engine &e)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;

      // Netting combines all positions on a symbol into one position.
      if(!IsHedgingAccount())
         return true;

      if((ulong)PositionGetInteger(POSITION_MAGIC) == e.magic)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
bool ReadData(Engine &e, MqlRates &sweep, MqlRates &confirmation,
              double &priorHigh, double &priorLow,
              double &atrEntry, double &atrTrend,
              double &ema50, double &ema200, double &trendClose)
{
   MqlRates sweepRates[];
   MqlRates confirmRates[];
   MqlRates history[];
   double atrEntryBuffer[];
   double atrTrendBuffer[];
   double ema50Buffer[];
   double ema200Buffer[];

   // Shift 2 = sweep candle; shift 1 = confirmation candle. Both are closed.
   if(CopyRates(_Symbol, e.entryTF, 2, 1, sweepRates) != 1)
      return false;
   if(CopyRates(_Symbol, e.entryTF, 1, 1, confirmRates) != 1)
      return false;
   if(CopyRates(_Symbol, e.entryTF, 3, SweepLookback, history) != SweepLookback)
      return false;
   if(CopyBuffer(e.atrEntryHandle, 0, 1, 1, atrEntryBuffer) != 1)
      return false;
   if(CopyBuffer(e.atrTrendHandle, 0, 1, 1, atrTrendBuffer) != 1)
      return false;
   if(CopyBuffer(e.ema50Handle, 0, 1, 1, ema50Buffer) != 1)
      return false;
   if(CopyBuffer(e.ema200Handle, 0, 1, 1, ema200Buffer) != 1)
      return false;

   sweep        = sweepRates[0];
   confirmation = confirmRates[0];
   atrEntry     = atrEntryBuffer[0];
   atrTrend     = atrTrendBuffer[0];
   ema50        = ema50Buffer[0];
   ema200       = ema200Buffer[0];
   trendClose   = iClose(_Symbol, e.trendTF, 1);

   priorHigh = history[0].high;
   priorLow  = history[0].low;
   for(int i = 1; i < SweepLookback; i++)
   {
      priorHigh = MathMax(priorHigh, history[i].high);
      priorLow  = MathMin(priorLow, history[i].low);
   }

   return (atrEntry > 0.0 && atrTrend > 0.0 && trendClose > 0.0);
}

//+------------------------------------------------------------------+
bool Evaluate(Engine &e, bool mayOpenTrade)
{
   e.forecast = "Waiting for sweep + confirmation";
   e.riskLine = "";

   MqlRates sweep, confirmation;
   double priorHigh, priorLow, atrEntry, atrTrend;
   double ema50, ema200, trendClose;

   if(!ReadData(e, sweep, confirmation, priorHigh, priorLow,
                atrEntry, atrTrend, ema50, ema200, trendClose))
   {
      e.status = "Waiting for market data";
      return false;
   }

   double sweepRange = sweep.high - sweep.low;
   double confirmRange = confirmation.high - confirmation.low;
   if(sweepRange <= 0.0 || confirmRange <= 0.0)
   {
      e.status = "Scanning closed candles";
      return false;
   }

   double sweepBody = MathAbs(sweep.close - sweep.open);
   double bodyPercent = 100.0 * sweepBody / sweepRange;
   double closeLocation = (sweep.close - sweep.low) / sweepRange;
   double sweepATR = sweepRange / atrEntry;
   double confirmATR = confirmRange / atrEntry;

   bool candleIsClean =
      bodyPercent >= MinBodyPercent &&
      sweepATR >= MinCandleATR && sweepATR <= MaxCandleATR &&
      confirmATR <= MaxCandleATR;

   bool bullishTrend = (ema50 > ema200 && trendClose > ema50);
   bool bearishTrend = (ema50 < ema200 && trendClose < ema50);

   // Sell-side sweep, reclaim, then a bullish close above the sweep candle.
   bool bullishSetup =
      sweep.low < priorLow &&
      sweep.close > priorLow &&
      sweep.close > sweep.open &&
      closeLocation >= 0.65 &&
      confirmation.close > confirmation.open &&
      confirmation.close > sweep.high;

   // Buy-side sweep, rejection, then a bearish close below the sweep candle.
   bool bearishSetup =
      sweep.high > priorHigh &&
      sweep.close < priorHigh &&
      sweep.close < sweep.open &&
      closeLocation <= 0.35 &&
      confirmation.close < confirmation.open &&
      confirmation.close < sweep.low;

   bool buySignal  = AllowLongs && candleIsClean && bullishTrend && bullishSetup;
   bool sellSignal = AllowShorts && candleIsClean && bearishTrend && bearishSetup;

   if(buySignal == sellSignal)
   {
      e.status = "Scanning | no confirmed reversal";
      return false;
   }

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick) ||
      tick.ask <= 0.0 || tick.bid <= 0.0 || tick.ask < tick.bid)
   {
      e.status = "No valid market tick";
      return false;
   }

   double spread = tick.ask - tick.bid;
   if(spread / _Point > MaxSpreadPoints)
   {
      e.status = "Setup found | spread too high";
      e.forecast = "Wait for a lower spread";
      Print(e.name, " skipped: spread too high.");
      return false;
   }

   bool isBuy = buySignal;
   ENUM_ORDER_TYPE orderType = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double entry = isBuy ? tick.ask : tick.bid;
   double buffer = atrEntry * StopBufferATR;
   double sl = isBuy ? sweep.low - buffer : sweep.high + buffer;
   double riskDistance = isBuy ? entry - sl : sl - entry;

   long stopLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double stopQuoteDistance = isBuy ? tick.bid - sl : sl - tick.ask;
   double minimumBrokerDistance = stopLevel * _Point;
   double minimumRiskDistance = spread * 2.0;
   if(riskDistance <= 0.0 ||
      stopQuoteDistance < minimumBrokerDistance ||
      riskDistance < minimumRiskDistance)
   {
      e.status = "Setup found | stop too close";
      e.forecast = "No valid broker-compatible stop";
      return false;
   }

   double projection = atrTrend * ForecastATRMultiplier;
   double projectedRR = projection / riskDistance;
   double rewardDistance = MathMin(projection, riskDistance * MaxRewardRisk);
   double tp = isBuy ? entry + rewardDistance : entry - rewardDistance;

   sl = NormalizeDouble(sl, _Digits);
   tp = NormalizeDouble(tp, _Digits);

   string side = isBuy ? "BUY" : "SELL";
   e.forecast = StringFormat("%s E %s | SL %s | TP %s",
                             side,
                             DoubleToString(entry, _Digits),
                             DoubleToString(sl, _Digits),
                             DoubleToString(tp, _Digits));

   if(projectedRR < MinRewardRisk)
   {
      e.status = "Forecast rejected | reward/risk";
      e.riskLine = StringFormat("Projected %.2fR | minimum %.2fR",
                                projectedRR, MinRewardRisk);
      Print(e.name, " skipped: projected reward/risk ",
            DoubleToString(projectedRR, 2), "R.");
      return false;
   }

   double volume = CalculateVolume(orderType, entry, sl);
   if(volume <= 0.0)
   {
      e.status = "Risk too small for broker volume";
      e.riskLine = "No order";
      return false;
   }

   double lossAtStop = 0.0;
   double profitAtTarget = 0.0;
   if(!OrderCalcProfit(orderType, _Symbol, volume, entry, sl, lossAtStop))
   {
      e.status = "Could not calculate risk";
      return false;
   }

   double actualRR = rewardDistance / riskDistance;
   if(!OrderCalcProfit(orderType, _Symbol, volume,
                       entry, tp, profitAtTarget))
      profitAtTarget = MathAbs(lossAtStop) * actualRR;

   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   int volumeDigits = VolumeDigits(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));

   e.status = side + " confirmed | forecast ready";
   e.riskLine = StringFormat("Vol %s | Risk %s %.2f | Target %s %.2f | %.2fR",
                             DoubleToString(volume, volumeDigits),
                             currency, MathAbs(lossAtStop),
                             currency, profitAtTarget,
                             actualRR);

   Print(e.name, " ", e.forecast);
   Print(e.name, " ", e.riskLine);

   if(!mayOpenTrade)
   {
      e.status = "Forecast only | position already open";
      return false;
   }

   trade.SetExpertMagicNumber(e.magic);
   string comment = "MTMASTER " + e.name;
   bool sent = isBuy
               ? trade.Buy(volume, _Symbol, 0.0, sl, tp, comment)
               : trade.Sell(volume, _Symbol, 0.0, sl, tp, comment);

   uint retcode = trade.ResultRetcode();
   if(!sent || (retcode != TRADE_RETCODE_DONE &&
                retcode != TRADE_RETCODE_DONE_PARTIAL &&
                retcode != TRADE_RETCODE_PLACED))
   {
      e.status = "Order failed";
      e.riskLine = trade.ResultRetcodeDescription();
      Print(e.name, " order failed: ", retcode, " - ",
            trade.ResultRetcodeDescription());
      return false;
   }

   e.status = side + " order sent";
   Print(e.name, " order accepted. Ticket=", trade.ResultOrder(),
         ", retcode=", retcode);
   return true;
}

//+------------------------------------------------------------------+
double CalculateVolume(ENUM_ORDER_TYPE type, double entry, double sl)
{
   double oneLotLoss = 0.0;
   if(!OrderCalcProfit(type, _Symbol, 1.0, entry, sl, oneLotLoss))
      return 0.0;

   oneLotLoss = MathAbs(oneLotLoss);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskCash = equity * RiskPercent / 100.0;
   if(oneLotLoss <= 0.0 || equity <= 0.0 || riskCash <= 0.0)
      return 0.0;

   double minVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(minVolume <= 0.0 || maxVolume <= 0.0 || step <= 0.0)
      return 0.0;

   double requested = riskCash / oneLotLoss;
   if(requested < minVolume)
      return 0.0;

   requested = MathMin(requested, maxVolume);
   double volume = MathFloor(requested / step + 1e-9) * step;
   if(volume < minVolume)
      return 0.0;

   return NormalizeDouble(volume, VolumeDigits(step));
}

int VolumeDigits(double step)
{
   int digits = 0;
   while(digits < 8 && MathAbs(step - MathRound(step)) > 1e-9)
   {
      step *= 10.0;
      digits++;
   }
   return digits;
}

//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam,
                  const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK)
      return;

   if(sparam == M5_BUTTON)
   {
      g_m5.enabled = !g_m5.enabled;
      if(g_m5.enabled)
      {
         g_m5.status = "Waiting for next M5 candle";
         g_m5.forecast = "No forecast yet";
         g_m5.riskLine = "";
      }
      else
         SetDisabled(g_m5);
      ObjectSetInteger(0, M5_BUTTON, OBJPROP_STATE, false);
      UpdatePanel();
   }
   else if(sparam == M15_BUTTON)
   {
      g_m15.enabled = !g_m15.enabled;
      if(g_m15.enabled)
      {
         g_m15.status = "Waiting for next M15 candle";
         g_m15.forecast = "No forecast yet";
         g_m15.riskLine = "";
      }
      else
         SetDisabled(g_m15);
      ObjectSetInteger(0, M15_BUTTON, OBJPROP_STATE, false);
      UpdatePanel();
   }
}

//+------------------------------------------------------------------+
void CreatePanel()
{
   ObjectCreate(0, BG_NAME, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, BG_NAME, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, BG_NAME, OBJPROP_XDISTANCE, 10);
   ObjectSetInteger(0, BG_NAME, OBJPROP_YDISTANCE, 20);
   ObjectSetInteger(0, BG_NAME, OBJPROP_XSIZE, 590);
   ObjectSetInteger(0, BG_NAME, OBJPROP_YSIZE, 224);
   ObjectSetInteger(0, BG_NAME, OBJPROP_BGCOLOR, C'17,23,31');
   ObjectSetInteger(0, BG_NAME, OBJPROP_COLOR, clrDimGray);
   ObjectSetInteger(0, BG_NAME, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, BG_NAME, OBJPROP_HIDDEN, true);

   CreateLabel(TITLE_NAME, 22, 30,
               "MTMASTER | " + _Symbol + " | M5 + M15", clrWhite, 11);

   CreateLabel(M5_STATUS, 22, 60, "M5: Waiting", clrWhite, 9);
   CreateLabel(M5_FORECAST, 38, 83, "No forecast yet", clrAqua, 8);
   CreateLabel(M5_RISK, 38, 105, "", clrLightGray, 8);
   CreateButton(M5_BUTTON, 480, 54, "M5: ON");

   CreateLabel(M15_STATUS, 22, 135, "M15: Waiting", clrWhite, 9);
   CreateLabel(M15_FORECAST, 38, 158, "No forecast yet", clrAqua, 8);
   CreateLabel(M15_RISK, 38, 180, "", clrLightGray, 8);
   CreateButton(M15_BUTTON, 480, 129, "M15: ON");

   CreateLabel(FOOTER_NAME, 22, 207,
               "Closed candles only", clrSilver, 8);
}

void CreateLabel(string name, int x, int y, string text,
                 color clr, int fontSize)
{
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void CreateButton(string name, int x, int y, string text)
{
   ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, 90);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, 23);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clrWhite);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void UpdatePanel()
{
   if(!g_showPanel)
      return;

   ObjectSetString(0, M5_STATUS, OBJPROP_TEXT, "M5: " + g_m5.status);
   ObjectSetString(0, M5_FORECAST, OBJPROP_TEXT, g_m5.forecast);
   ObjectSetString(0, M5_RISK, OBJPROP_TEXT, g_m5.riskLine);

   ObjectSetString(0, M15_STATUS, OBJPROP_TEXT, "M15: " + g_m15.status);
   ObjectSetString(0, M15_FORECAST, OBJPROP_TEXT, g_m15.forecast);
   ObjectSetString(0, M15_RISK, OBJPROP_TEXT, g_m15.riskLine);

   ObjectSetString(0, M5_BUTTON, OBJPROP_TEXT,
                   g_m5.enabled ? "M5: ON" : "M5: OFF");
   ObjectSetInteger(0, M5_BUTTON, OBJPROP_BGCOLOR,
                    g_m5.enabled ? clrSeaGreen : clrDimGray);

   ObjectSetString(0, M15_BUTTON, OBJPROP_TEXT,
                   g_m15.enabled ? "M15: ON" : "M15: OFF");
   ObjectSetInteger(0, M15_BUTTON, OBJPROP_BGCOLOR,
                    g_m15.enabled ? clrSeaGreen : clrDimGray);

   string mode = IsHedgingAccount()
                 ? "Hedging: independent engine positions"
                 : "Netting: one shared position slot";
   ObjectSetString(0, FOOTER_NAME, OBJPROP_TEXT,
                   "Closed candles | Risk " +
                   DoubleToString(RiskPercent, 2) + "% | " + mode);

   ChartRedraw(0);
}