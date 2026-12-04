import nextCoreWebVitals from "eslint-config-next/core-web-vitals";

export default [
  ...nextCoreWebVitals,
  {
    rules: {
      // New in eslint-config-next 16 (React Compiler rules). Existing components trip these in ~95 places;
      // kept as warnings until they're refactored.
      "react-hooks/set-state-in-effect": "warn",
      "react-hooks/immutability": "warn",
    },
  },
  { ignores: [".next/**", "out/**", "public/serviceWorker.js", "cypress/**"] },
];
