// Flat config consumed by super-linter in CI. No imports: the config must
// resolve inside super-linter's image, so globals and rules are spelled out by
// hand rather than pulled from @eslint/js or the globals package.

const globals = Object.fromEntries(
  [
    "AbortSignal",
    "Buffer",
    "Request",
    "Response",
    "URL",
    "console",
    "crypto",
    "globalThis",
    "setImmediate",
  ].map((name) => [name, "readonly"]),
);

const rules = {
  "no-undef": "error",
  "no-unused-vars": ["error", { args: "after-used", caughtErrors: "none" }],
  "no-unreachable": "error",
  "no-dupe-keys": "error",
  "no-duplicate-case": "error",
  "no-self-assign": "error",
  "no-unsafe-negation": "error",
  "no-constant-condition": "error",
  "no-empty": ["error", { allowEmptyCatch: true }],
  "no-fallthrough": "error",
  "use-isnan": "error",
  "valid-typeof": "error",
  // "smart" permits `== null`, used deliberately for null-or-undefined.
  eqeqeq: ["error", "smart"],
  "no-var": "error",
  "prefer-const": "error",
  "no-implicit-globals": "error",
  "no-eval": "error",
  "no-implied-eval": "error",
  "no-new-func": "error",
};

export default [
  {
    files: ["**/*.js", "**/*.mjs"],
    languageOptions: { ecmaVersion: "latest", sourceType: "module", globals },
    rules,
  },
];
