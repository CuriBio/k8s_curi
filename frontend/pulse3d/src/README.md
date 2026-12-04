This is a [Next.js](https://nextjs.org/) project bootstrapped with [`create-next-app`](https://github.com/vercel/next.js/tree/canary/packages/create-next-app).

## Getting Started

To run the development server:

```bash
npm i
npm run dev
```

Node version: 26 (LTS), enforced by `engines` in package.json via `check-engines.js`.

```bash
nvm install 26 && nvm use 26
```

E2E testing: (two terminals)

```bash
npm run dev
```

The following command opens intractive testing window

```bash
npm run cy:open-only
```

Unit testing:

```bash
npm run test:unit
```

Generate static files: (/out)

```bash
npm run export:prod
npm run export:modl
```

The static export is configured with `output: "export"` in next.config.js (the `next export` command was removed in Next 14).
