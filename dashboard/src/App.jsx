import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom'
import AuthProvider from './core/auth/AuthProvider'
import LoginPage from './features/auth/LoginPage'
import AppLayout from './features/layout/AppLayout'
import OverviewPage from './features/overview/OverviewPage'
import ServerPill from './features/server/ServerPill'
import ServerWakeProvider from './features/server/ServerWakeProvider'

export default function App() {
  return (
    <ServerWakeProvider>
      <AuthProvider>
        <BrowserRouter>
          <Routes>
            <Route path="/login" element={<LoginPage serverStatus={<ServerPill />} />} />
            <Route element={<AppLayout />}>
              <Route index element={<OverviewPage />} />
            </Route>
            <Route path="*" element={<Navigate to="/" replace />} />
          </Routes>
        </BrowserRouter>
      </AuthProvider>
    </ServerWakeProvider>
  )
}
