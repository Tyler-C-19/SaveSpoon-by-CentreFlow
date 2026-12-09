import { ServerWakeContext } from './serverWakeContext'
import useServerWake from './useServerWake'

export default function ServerWakeProvider({ children }) {
  const wake = useServerWake()
  return <ServerWakeContext.Provider value={wake}>{children}</ServerWakeContext.Provider>
}
