// Generates golden fixtures by running the REAL StrawMoneyBook (SMB v1.7.8) pure modules.
// Usage: SMB_FRONTEND=/path/to/StrawMoneyBook/frontend TZ=Asia/Taipei node tools/export-golden.mjs
// Reads only; writes to Tests/StrawCoreTests/Fixtures/.
import { writeFileSync, mkdirSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const smb = process.argv[2] ?? process.env.SMB_FRONTEND
if (!smb) {
  console.error('Usage: SMB_FRONTEND=/path/to/StrawMoneyBook/frontend TZ=Asia/Taipei node tools/export-golden.mjs')
  process.exit(1)
}
const outDir = join(here, '..', 'Tests', 'StrawCoreTests', 'Fixtures')
mkdirSync(outDir, { recursive: true })
const load = (rel) => import(pathToFileURL(join(smb, 'src/core', rel)).href)

const money = await load('domain/money.js')
const posting = await load('domain/posting/income-expense-policy.js')
const transfer = await load('domain/posting/transfer-posting-policy.js')
const expr = await load('utils/amount-expression.js')
const budget = await load('services/budget-period.js')

// Run fn, capture result or thrown message (SMB error contract).
const run = (fn) => {
  try { return { ok: fn() } } catch (e) { return { error: e.message } }
}
const write = (name, data) => {
  writeFileSync(join(outDir, name), JSON.stringify(data, null, 1) + '\n')
  console.log(name, Array.isArray(data) ? data.length : Object.keys(data).length, 'cases')
}

// 1) money primitives
const amounts = [0, 1, -1, 2, -2, 100, -100, 1.4, 1.5, 2.5, -1.5, -2.5, 0.5, -0.5, 12345.678, -12345.678, 1e9]
const money_cases = []
for (const a of amounts) {
  money_cases.push({ fn: 'normalizeMinor', input: a, expected: run(() => money.normalizeMinor(a)) })
  money_cases.push({ fn: 'absoluteMinor', input: a, expected: run(() => money.absoluteMinor(a)) })
  money_cases.push({ fn: 'negateMinor', input: a, expected: run(() => money.negateMinor(a)) })
  money_cases.push({ fn: 'assertNonNegativeMinor', input: a, expected: run(() => money.assertNonNegativeMinor(a)) })
  money_cases.push({ fn: 'assertPositiveMinor', input: a, expected: run(() => money.assertPositiveMinor(a)) })
  money_cases.push({ fn: 'assertNonZeroMinor', input: a, expected: run(() => money.assertNonZeroMinor(a)) })
}
money_cases.push({ fn: 'normalizeMinor', input: 'abc', expected: run(() => money.normalizeMinor('abc')) })
write('golden-money.json', money_cases)

// 2) amount expression evaluator (calculator input)
const exprInputs = [
  '1+2', '10-3*2', '2*3+4', '8/2/2', '1+2*3-4/2', '100', '0', '0.1+0.2', '1.5*3', '5/0', '5-3/0',
  '5-6', '5-5', '3+', '+3', '3..2', '1.2.3', '.5+.5', '5.', '.', '', '  12 + 3  ', '2*', '2**3',
  '7/3', '1/3', '10/4*3', '99.99*3', '1000000*1000000', 'abc', '3x4', '1+2+3+4+5', '9-1-1-1',
]
const expr_cases = exprInputs.map((input) => ({ input, expected: expr.evaluateAmountExpression(input) }))
for (const input of ['3x4', '3×4', '8÷2', '2 X 5', '  7 ×  6 ']) {
  expr_cases.push({ normalizeInput: input, expectedNormalized: expr.normalizeAmountExpressionSource(input) })
}
write('golden-expression.json', expr_cases)

// 3) posting signs and transfer legs
const posting_cases = []
for (const type of ['expense', 'income', 'adjustment', 'EXPENSE', ' income ', 'transfer', '']) {
  for (const a of [0, 1, 100, -100, 1.5, -2.5]) {
    posting_cases.push({ fn: 'toSignedIncomeExpenseMinor', type, amountMinor: a,
      expected: run(() => posting.toSignedIncomeExpenseMinor(type, a)) })
  }
}
for (const type of ['expense', 'income', 'adjustment', 'transfer']) {
  for (const a of [0, 5, -5]) {
    posting_cases.push({ fn: 'toSignedManualUpdateMinor', type, amountMinor: a,
      expected: run(() => posting.toSignedManualUpdateMinor(type, a)) })
  }
}
const legInputs = [
  { amountMinor: 100 }, { amountMinor: -100 }, { amountMinor: 100, sourceExtraMinor: 5 },
  { amountMinor: 100, toAmountMinor: 3100 }, { amountMinor: 100, toAmountMinor: 0 },
  { amountMinor: 0 }, { amountMinor: 0, sourceExtraMinor: 10 }, { amountMinor: 100, sourceExtraMinor: -100 },
  { amountMinor: 1.5, sourceExtraMinor: 2.4 }, {},
]
for (const input of legInputs) {
  posting_cases.push({ fn: 'toTransferLegAmounts', input, expected: run(() => transfer.toTransferLegAmounts(input)) })
}
write('golden-posting.json', posting_cases)

// 4) pay-cycle budget period: every day 2027-01-01..2028-12-31 × several pay days
const days = []
for (let d = new Date(Date.UTC(2027, 0, 1)); d <= new Date(Date.UTC(2028, 11, 31)); d.setUTCDate(d.getUTCDate() + 1)) {
  days.push(d.toISOString().slice(0, 10))
}
const payDays = [1, 2, 5, 15, 28, 29, 30, 31]
const cycle_cases = []
for (const payDay of payDays) {
  for (const dateKey of days) {
    const p = budget.resolvePayCycleBudgetPeriod(dateKey, payDay)
    cycle_cases.push({ dateKey, payDay, startDate: p.startDate, endDate: p.endDate, nextPayDate: p.nextPayDate, key: p.key, label: p.label })
  }
}
write('golden-paycycle.json', cycle_cases)

// 5) calendar month period
const cal_cases = []
for (let y = 2027; y <= 2028; y++) for (let m = 1; m <= 12; m++) {
  const key = `${y}-${String(m).padStart(2, '0')}`
  const p = budget.resolveCalendarBudgetPeriod(key)
  cal_cases.push({ monthKey: key, startDate: p.startDate, endDate: p.endDate, key: p.key })
}
write('golden-calendar.json', cal_cases)

// ---------------------------------------------------------------------------
// Batch 2: credit-card statement period, due dates, and standalone daily-average budget.
// (Shared daily pool / budget-pool-daily.js is NOT covered yet — see docs/PLAN.md.)
// ---------------------------------------------------------------------------
const credit = await load('utils/credit-period.js')
const dailyStats = await load('services/budget-daily-stats.js')
const spentRule = await load('services/budget-spent.js')

const dayOf = (iso) => iso.slice(0, 10)
const allDays = []
for (let d = new Date(Date.UTC(2027, 0, 1)); d <= new Date(Date.UTC(2028, 11, 31)); d.setUTCDate(d.getUTCDate() + 1)) {
  allDays.push(d.toISOString().slice(0, 10))
}

// 6) credit statement period: posted day × close day (posted at noon: time-of-day must not matter)
const closeDays = [1, 5, 15, 25, 28, 29, 30, 31]
const credit_period_cases = []
for (const closeDay of closeDays) {
  for (const postedDay of allDays) {
    const r = credit.resolvePeriodBoundsForPostedAt(`${postedDay}T12:00:00`, closeDay, { timeZone: 'Asia/Taipei' })
    credit_period_cases.push({
      postedDay, closeDay,
      start: dayOf(r.periodStartInclusive),
      endExclusive: dayOf(r.periodEndExclusive),
      closeDayDate: r.closeDayDate,
    })
  }
}
write('golden-credit-period.json', credit_period_cases)

// 7) due date from close date, plus remaining/paid helpers
const due_cases = []
for (const dueDay of [1, 10, 15, 28, 29, 30, 31]) {
  for (const closeDate of allDays) {
    due_cases.push({ fn: 'computeDueOn', closeDate, dueDay, expected: credit.computeDueOn(closeDate, dueDay) })
  }
}
for (const [closingBalanceMinor, paidMinor, openLiabilityMinor, status] of [
  [1000, 400, 0, 'closed'], [1000, 1500, 0, 'closed'], [0, 0, 0, 'closed'],
  [500, 200, 900, 'open'], [500, 900, 900, 'open'], [-100, 0, 0, 'closed'],
]) {
  due_cases.push({ fn: 'computeRemainingMinor',
    input: { closingBalanceMinor, paidMinor, openLiabilityMinor, status },
    expected: credit.computeRemainingMinor({ closingBalanceMinor, paidMinor, openLiabilityMinor, status }) })
}
for (const allocations of [[], [{ amount_minor: 100 }, { amountMinor: 250 }], [{ amount_minor: -50 }, { amount_minor: 30.6 }]]) {
  due_cases.push({ fn: 'derivePaidMinorFromAllocations', input: allocations,
    expected: credit.derivePaidMinorFromAllocations(allocations) })
}
for (const v of [1, 25, 31, 0, 32, 12.4, 12.6, null]) {
  due_cases.push({ fn: 'normalizeCloseDay', input: v, expected: credit.normalizeCloseDay(v) })
  due_cases.push({ fn: 'normalizeDueDay', input: v, expected: credit.normalizeDueDay(v) })
}
write('golden-credit-due.json', due_cases)

// 8) standalone daily-average budget rules (no pool containers)
const ruleCases = [
  { unit: 'weekday', values: [1, 3, 7] },
  { unit: 'weekday', values: [7, 'x', 0, 3, 3] },   // normalized to [3,7]
  { unit: 'monthday', values: [1, 15, 31] },
  { unit: 'monthday', values: [31, 0, 32, '2'] },    // normalized to [2,31]
  { unit: 'none', values: [1, 2] },
]
const rule_cases = []
for (const { unit, values } of ruleCases) {
  const item = { amount_mode: 'daily_average', day_rule_unit: unit, day_rule_values_json: JSON.stringify(values) }
  const activeByDay = {}
  for (const day of allDays.filter((d) => d.startsWith('2027'))) {
    const [y, m, dd] = day.split('-').map(Number)
    activeByDay[day] = dailyStats.isBudgetItemActiveOnDate(item, new Date(y, m - 1, dd))
  }
  rule_cases.push({ unit, values, normalizedValues: spentRule.normalizeDayRuleValues(JSON.stringify(values), unit), activeByDay })
}
write('golden-daily-rules.json', rule_cases)

// 9) home daily metrics for standalone daily items (no pool containers)
const standaloneItems = [
  { category_id: 'food', amount_mode: 'daily_average', amount_minor: 300, day_rule_unit: 'weekday', day_rule_values_json: '[1,2,3,4,5]' },
  { category_id: 'fun', amount_mode: 'daily_average', amount_minor: 150, day_rule_unit: 'monthday', day_rule_values_json: '[1,15]' },
  { category_id: 'rent', amount_mode: 'fixed', amount_minor: 9000, day_rule_unit: 'none', day_rule_values_json: '[]' },
]
const period = { startDate: '2027-03-01', endDate: '2027-03-31' }
const spentRows = [
  { category_id: 'food', occurred_day: '2027-03-01', spent_minor: 120 },
  { category_id: 'food', occurred_day: '2027-03-01', spent_minor: 30 },
  { category_id: 'fun', occurred_day: '2027-03-15', spent_minor: 200 },
  { category_id: 'fun', occurred_day: '2027-03-02', spent_minor: 999 },  // not active on that day
  { category_id: 'rent', occurred_day: '2027-03-01', spent_minor: 9000 }, // fixed item: not in daily totals
]
const daily_metric_cases = []
for (const dayKey of ['2027-03-01', '2027-03-02', '2027-03-06', '2027-03-15', '2027-03-31']) {
  const r = dailyStats.resolveHomeDailyBudgetMetricsForDay({
    dayKey, period, items: standaloneItems, containers: [], spentByCategoryDayRows: spentRows,
  })
  daily_metric_cases.push({ dayKey, plannedMinor: r.plannedMinor, spentOnDayMinor: r.spentOnDayMinor,
    remainMinor: r.remainMinor, standaloneDailyBudgetMinor: r.standaloneDailyBudgetMinor })
}
write('golden-daily-metrics.json', daily_metric_cases)

// ---------------------------------------------------------------------------
// Batch 3: shared daily pool (monthly / daily containers) and loan posting signs.
// ---------------------------------------------------------------------------
const pool = await load('services/budget-pool-daily.js')
const loanPolicy = await load('domain/posting/loan-posting-policy.js')
const budgetPeriod = await load('services/budget-period.js')

const periods = [
  { label: 'cal-2027-02', period: budgetPeriod.resolveCalendarBudgetPeriod('2027-02') },
  { label: 'cal-2028-02', period: budgetPeriod.resolveCalendarBudgetPeriod('2028-02') },
  { label: 'pay-2027-02', period: budgetPeriod.resolvePayCycleBudgetPeriod('2027-03-01', 25) },
  { label: 'pay-2027-12', period: budgetPeriod.resolvePayCycleBudgetPeriod('2027-12-31', 25) },
]
const containersForPool = [
  { label: 'monthly-roll', container: { amount_minor: 10000, period_mode: 'monthly', surplus_mode: 'roll' } },
  { label: 'monthly-save', container: { amount_minor: 10000, period_mode: 'monthly', surplus_mode: 'save' } },
  { label: 'daily-roll', container: { amount_minor: 1000, period_mode: 'daily', surplus_mode: 'roll' } },
  { label: 'daily-save', container: { amount_minor: 1000, period_mode: 'daily', surplus_mode: 'save' } },
  { label: 'legacy-save-flag', container: { amount_minor: 10000, period_mode: 'monthly', budget_save_enabled: 1 } },
]
const pool_stats_cases = []
const pool_reserved_cases = []
for (const { label: plabel, period } of periods) {
  const days = listDays(period.startDate, period.endDate)
  const sampleDays = [days[0], days[1], days[Math.floor(days.length / 2)], days[days.length - 1]]
  for (const { label: clabel, container } of containersForPool) {
    for (const dayKey of sampleDays) {
      for (const [spentPeriodMinor, spentOnDayMinor] of [[0, 0], [1500, 0], [1500, 300], [90000, 50], [500, 900]]) {
        const s = pool.resolvePoolStatsForDate({ container, period, spentPeriodMinor, spentOnDayMinor, dayKey })
        pool_stats_cases.push({ plabel, clabel, dayKey, spentPeriodMinor, spentOnDayMinor,
          periodBudgetMinor: s.periodBudgetMinor, spentBeforeMinor: s.spentBeforeMinor,
          remainingDays: s.remainingDays, todayAllowanceMinor: s.todayAllowanceMinor,
          todayRemainMinor: s.todayRemainMinor, periodRemainMinor: s.periodRemainMinor,
          isOver: s.isOver, isPeriodOver: s.isPeriodOver, surplusMode: s.surplusMode })
      }
    }
    for (const dayKey of sampleDays) {
      const remainingDaysInclusive = pool.resolvePoolRemainingDays(period, dayKey)
      for (const includeReferenceDay of [true, false]) {
        pool_reserved_cases.push({ plabel, clabel, dayKey, includeReferenceDay, remainingDaysInclusive,
          spentPeriodMinor: 1500, spentOnDayMinor: 300,
          reservedMinor: pool.resolvePoolReservedMinor({ container, period, spentPeriodMinor: 1500,
            spentOnDayMinor: 300, remainingDaysInclusive, includeReferenceDay }) })
      }
    }
  }
}
write('golden-pool-stats.json', pool_stats_cases)
write('golden-pool-reserved.json', pool_reserved_cases)

const loan_cases = []
for (const direction of ['lend', 'borrow']) {
  for (const p of [1, 100, 99999]) {
    loan_cases.push({ fn: 'toLoanOpenPrincipalMinor', direction, amountMinor: p,
      expected: run(() => loanPolicy.toLoanOpenPrincipalMinor(direction, p)) })
  }
  for (const p of [0, -5, 1.5]) {
    loan_cases.push({ fn: 'toLoanOpenPrincipalMinor', direction, amountMinor: p,
      expected: run(() => loanPolicy.toLoanOpenPrincipalMinor(direction, p)) })
  }
  for (const v of [30, -30, 2.5, -2.5]) {
    loan_cases.push({ fn: 'toLoanRepaymentPrincipalMinor', direction, amountMinor: v,
      expected: run(() => loanPolicy.toLoanRepaymentPrincipalMinor(direction, v)) })
    loan_cases.push({ fn: 'toLoanRepaymentInterestMinor', direction, amountMinor: v,
      expected: run(() => loanPolicy.toLoanRepaymentInterestMinor(direction, v)) })
  }
}
for (const [presetInterestMinor, nextPaidMinor, targetTotalMinor] of [[0, 500, 400], [100, 500, 400], [100, 400, 400], [100, 401, 400]]) {
  loan_cases.push({ fn: 'shouldBlockLoanOverpayment', input: { presetInterestMinor, nextPaidMinor, targetTotalMinor },
    expected: loanPolicy.shouldBlockLoanOverpayment({ presetInterestMinor, nextPaidMinor, targetTotalMinor }) })
}
write('golden-loan.json', loan_cases)

function listDays(start, end) {
  const out = []
  const s = new Date(start + 'T00:00:00Z')
  const e = new Date(end + 'T00:00:00Z')
  for (let d = s; d <= e; d = new Date(d.getTime() + 86400000)) out.push(d.toISOString().slice(0, 10))
  return out
}

// ---------------------------------------------------------------------------
// Batch 3b: subscription schedule (chained interval steps, next/list charge dates).
// ---------------------------------------------------------------------------
const sub = await load('utils/subscription-schedule.js')

const chain_cases = []
for (const base of ['2027-01-31', '2027-02-28', '2028-02-29', '2027-03-15', '2027-08-31']) {
  for (const unit of ['month', 'year', 'day']) {
    for (const value of [1, 2]) {
      for (const chargeDay of [undefined, 31, 15]) {
        const steps = []
        let cur = base
        for (let i = 0; i < 8; i++) {
          cur = sub.addSubscriptionInterval(cur, value, unit, { chargeDay })
          steps.push(cur)
        }
        chain_cases.push({ base, unit, value, chargeDay: chargeDay ?? null, steps })
      }
    }
  }
}
write('golden-subscription-chain.json', chain_cases)

const schedule_cases = []
for (const startDate of ['2027-01-31', '2027-03-15']) {
  for (const chargeDay of [undefined, 31]) {
    for (const now of ['2027-02-27', '2027-02-28', '2027-06-30', '2028-03-01']) {
      const item = { startDate, intervalValue: 1, intervalUnit: 'month', chargeDay, paused: false }
      schedule_cases.push({
        startDate, chargeDay: chargeDay ?? null, now,
        next: sub.resolveSubscriptionNextChargeDate(item, now, { timeZone: 'Asia/Taipei' }),
        list: sub.listSubscriptionChargeDatesThrough(item, now, { timeZone: 'Asia/Taipei' }),
      })
    }
  }
}
schedule_cases.push({ startDate: '2027-01-01', chargeDay: null, now: '2027-12-01', paused: true,
  list: sub.listSubscriptionChargeDatesThrough({ startDate: '2027-01-01', intervalValue: 1, intervalUnit: 'month', paused: true }, '2027-12-01', { timeZone: 'Asia/Taipei' }) })
write('golden-subscription-schedule.json', schedule_cases)

const chargeDayCases = []
for (const v of [undefined, null, 0, 1, 15, 31, 32, -3, 'abc', 7.9]) {
  chargeDayCases.push({ input: v ?? null, fallback: '2027-02-10', expected: sub.normalizeSubscriptionChargeDay(v, '2027-02-10') })
}
write('golden-subscription-chargeday.json', chargeDayCases)
