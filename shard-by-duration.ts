// Splits a sharded run by recorded test durations instead of test count.
// Reads timings.json (test -> milliseconds) when it exists; without it,
// Playwright shards as usual. Either way, writes this run's durations to
// timings-<shard>.json for the next run.
import fs from 'node:fs'
import type {
  FullConfig,
  Reporter,
  Suite,
  TestCase,
  TestResult,
  TestRun,
} from '@playwright/test/reporter'

const key = (test: TestCase) => test.titlePath().filter(Boolean).join(' › ')

export default class ShardByDuration implements Reporter {
  private timings: Record<string, number> = {}
  private output = 'timings-1.json'

  async preprocess({ config, suite, testRun }: { config: FullConfig; suite: Suite; testRun: TestRun }) {
    if (config.shard) this.output = `timings-${config.shard.current}.json`
    if (!config.shard || !fs.existsSync('timings.json')) return
    const recorded: Record<string, number> = JSON.parse(fs.readFileSync('timings.json', 'utf8'))
    const known = Object.values(recorded)
    const unknown = known.length ? known.reduce((a, b) => a + b, 0) / known.length : 1

    // Tests in a parallel suite can go to any shard; the rest stay with their file.
    const groups = new Map<string, { tests: TestCase[]; ms: number }>()
    for (const test of suite.allTests()) {
      const id = testRun.mode(test.parent) === 'parallel' ? key(test) : test.titlePath().slice(1, 3).join(' › ')
      const group = groups.get(id) ?? { tests: [], ms: 0 }
      group.tests.push(test)
      group.ms += recorded[key(test)] ?? unknown
      groups.set(id, group)
    }

    // Longest first, each to the shard with the least time so far.
    const loads = Array(config.shard.total).fill(0)
    const sorted = [...groups].sort(([a, x], [b, y]) => y.ms - x.ms || a.localeCompare(b))
    testRun.skipSharding()
    for (const [, group] of sorted) {
      const shard = loads.indexOf(Math.min(...loads))
      loads[shard] += group.ms
      if (shard !== config.shard.current - 1) group.tests.forEach((test) => testRun.exclude(test))
    }
  }

  onTestEnd(test: TestCase, result: TestResult) {
    this.timings[key(test)] = result.duration
  }

  onEnd() {
    fs.writeFileSync(this.output, JSON.stringify(this.timings, null, 2))
  }

  printsToStdio() {
    return false
  }
}
