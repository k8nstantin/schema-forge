// The few Node features the canvas's tests use, typed here instead of a package of Node's types (the task file allows
// no package beyond its list): the unit tests' runner and assertions (src/*.test.ts, run by node --test), and the
// browser proofs' environment (tests/*.spec.ts, run by Playwright under Node).

declare module "node:test" {
  export function test(name: string, fn: () => void | Promise<void>): void;
}

declare module "node:assert/strict" {
  interface Assert {
    equal(actual: unknown, expected: unknown, message?: string): void;
    deepEqual(actual: unknown, expected: unknown, message?: string): void;
    ok(value: unknown, message?: string): void;
  }
  const assert: Assert;
  export default assert;
}

declare const process: { env: Record<string, string | undefined> };
