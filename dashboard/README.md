# SaveSpoon Admin Dashboard

The web dashboard for SaveSpoon administrators, built with React and Vite. It talks to the SaveSpoon API in `backend/`.

## Run it locally

1. Start the backend (`npm run dev` in `backend/`). By default it allows the dashboard at `http://localhost:5173`.
2. In `dashboard/`, copy `.env.example` to `.env` and set `VITE_API_URL` to the API address, for example `http://localhost:5000`.
3. Install and start:

   ```
   npm ci
   npm run dev
   ```

4. Open `http://localhost:5173` and log in with an admin account (created with `npm run create-admin` in `backend/`).

## Scripts

| Command | What it does |
|---|---|
| `npm run dev` | Starts the dashboard with hot reload |
| `npm run build` | Builds the site into `dist/` |
| `npm run preview` | Serves the built site |
| `npm run lint` | Checks the code with ESLint |
| `npm test` | Runs the Vitest tests |

## Layout

- `src/core/`: API client, admin session, theme and shared components
- `src/features/auth/`: login page
- `src/features/layout/`: top bar, sidebar and account menu
- `src/features/overview/`: statistics, range switch, charts and the saved AI summary
- `src/features/vendors/`: stall verification and its history
- `src/features/users/` and `src/features/listings/`: accounts and listings
- `src/features/reports/`: reports, AI report summaries and decisions
- `src/features/moderation/`: shared parts for suspending accounts and removing listings
- `src/features/export/`: CSV and PDF files
- `src/features/tasks/`: waiting tasks and the notification bell
- `src/features/server/`: waking-up status and server details

## Hosting

Hosted on Vercel with `dashboard` as the project's Root Directory. `vercel.json` sends every path to the app and keeps the site out of search engines. Set `VITE_API_URL` in the Vercel project's Environment Variables.
