globalThis.fetch = () => {
  throw new Error('Harness unit tests must keep external network access disabled');
};
