// An init script, given the text of programs_worker.js: the app's drawing thread starts with
// it. The engine starts that thread from a text of its own (a blob).
(watch) => {
  const Real = window.Worker;
  window.Worker = class extends Real {
    constructor(url, options) {
      const own = String(url).startsWith('blob:');
      super(own ? URL.createObjectURL(new Blob([watch, `\nimportScripts(${JSON.stringify(String(url))});`])) : url, options);
    }
  };
}
