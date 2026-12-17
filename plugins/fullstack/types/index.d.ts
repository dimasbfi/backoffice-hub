// What the ship-story stepper keeps in $.state while a run is shown.
export type StepperState = 'running' | 'waiting' | 'failed' | 'done'

// `stage` indexes Task, Plan, Review, Approval, Branch, Implement, Check, Report.
export type StepperRun = { key: string; stage: number; state: StepperState }

declare module 'claude-code' {
  interface PluginState {
    fullstack: { run: StepperRun | null; frame: number }
  }
}
