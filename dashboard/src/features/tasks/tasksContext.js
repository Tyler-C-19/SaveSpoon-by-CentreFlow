import { createContext, useContext } from 'react'

export const TasksContext = createContext({ tasks: null, error: '', refresh: () => {} })

export function useTasks() {
  return useContext(TasksContext)
}
