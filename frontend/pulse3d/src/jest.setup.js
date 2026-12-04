import "@testing-library/jest-dom/extend-expect";

// Next 13+ needs a page-level tests a stub router.
jest.mock("next/router", () => ({
  useRouter: () => ({
    push: jest.fn(),
    replace: jest.fn(),
    prefetch: jest.fn(() => Promise.resolve()),
    pathname: "/",
    route: "/",
    asPath: "/",
    query: {},
    events: { on: jest.fn(), off: jest.fn(), emit: jest.fn() },
  }),
}));

class Worker {
  constructor(stringUrl) {
    this.url = stringUrl;
  }

  postMessage(msg) {
    this.onmessage({
      data: { status: 200, type: msg.type, data: [], jobs: [] },
    });
  }

  terminate() {}
}

class URL {
  constructor(stringUrl, base) {
    this.url = stringUrl;
    this.base = base;
  }
}

window.Worker = Worker;
window.URL = URL;

export default {
  Worker,
};
