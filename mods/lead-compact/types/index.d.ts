export type LeadCompactBook = {
  turn: number
  compactedAt: number | null
  pending: { keep: string } | null
  floor: number | null
}

declare module 'claude-code' {
  interface PluginState {
    'lead-compact': { book: LeadCompactBook }
  }
}
