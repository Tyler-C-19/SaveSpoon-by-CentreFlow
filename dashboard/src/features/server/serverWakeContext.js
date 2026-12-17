import { createContext, useContext } from 'react'

export const ServerWakeContext = createContext({ stage: 'checking', seconds: 0, retry: () => {} })

export function useServerWakeState() {
  return useContext(ServerWakeContext)
}
